#!/bin/bash
# Safe live testing script - runs without modifying KDE Plasma system config
set -euo pipefail

# Resolve symlinks: the installed desktop entries run this script through
# ~/.config/quickshell, and Quickshell matches instances by the path it was
# started with - the launched shell must agree with the IPC scripts.
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

# AppKit and the app host are QML modules under modules/. `Astral.AppKit` must be
# importable by a hosted app, and `Astral.Kernel.Host` by this shell.
export QML_IMPORT_PATH="$DIR/modules${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"

# Check if an instance is already running and handle IPC commands
MODE="${1:-}"
if [ "$MODE" = "wallpaper" ] || [ "$MODE" = "--wallpaper" ] || [ "$MODE" = "-w" ]; then
    if quickshell ipc -p "$DIR" call launcher open wallpaper 2>/dev/null; then
        echo "[*] Quickshell is already running. Wallpaper picker opened via IPC."
        exit 0
    fi
    export ASTRAL_PLASMA_LAUNCHER_OPEN=1
    export ASTRAL_PLASMA_LAUNCHER_MODE=wallpaper
elif [ "$MODE" = "launcher" ] || [ "$MODE" = "--launcher" ]; then
    if quickshell ipc -p "$DIR" call launcher toggle 2>/dev/null; then
        echo "[*] Quickshell is already running. Launcher toggled via IPC."
        exit 0
    fi
    export ASTRAL_PLASMA_LAUNCHER_OPEN=1
    export ASTRAL_PLASMA_LAUNCHER_MODE=apps
fi

echo "=========================================================="
echo " Starting Astral Plasma Shell (Dev Preview)"
echo " Safe mode: does NOT modify your existing desktop settings."
echo " Press Ctrl+C at any time to exit safely."
echo "=========================================================="

# Refuse to start a second shell: two instances of the same config fight over
# the screen, and `quickshell ipc` - which the desktop actions (launcher, exit,
# dashboard) use - can only address one of them. `show` is scoped to this config
# path, so another install's shell does not count.
if quickshell ipc -p "$DIR" show >/dev/null 2>&1; then
    echo "[!] Astral Plasma is already running for this config; nothing to do."
    exit 0
fi

# Generate initial dynamic palette if needed
bash "$DIR/scripts/generate_palette.sh" || true

# Ensure astral-plasma daemon binary is built, and that bin/ is this build.
#
# A stale bin/ is a silent trap: the shell runs bin/astral-plasma for every daemon
# command (app list, downloads, workspaces), so a copy from an older checkout makes new
# subcommands look unimplemented. Refresh whenever the built binary is newer.
if [ ! -f "$DIR/bin/astral-plasma" ]; then
    echo "[*] Building astral-plasma daemon binary..."
    cargo build --release --manifest-path "$DIR/daemon/Cargo.toml"
fi
# Prefer the stripped release build. A debug build is only used when explicitly
# requested (or when no release exists yet); silently picking whichever binary
# has the newer mtime shipped a 168 MB debug daemon into the live session.
BUILT="$DIR/daemon/target/release/astral-plasma"
DEBUG_BIN="$DIR/daemon/target/debug/astral-plasma"
if [ "${ASTRAL_PLASMA_USE_DEBUG:-0}" = "1" ] && [ -f "$DEBUG_BIN" ]; then
    BUILT="$DEBUG_BIN"
elif [ ! -f "$BUILT" ] && [ -f "$DEBUG_BIN" ]; then
    BUILT="$DEBUG_BIN"
fi
if [ -f "$BUILT" ]; then
    if [ ! -f "$DIR/bin/astral-plasma" ] || [ "$BUILT" -nt "$DIR/bin/astral-plasma" ]; then
        mkdir -p "$DIR/bin"
        cp -f "$BUILT" "$DIR/bin/astral-plasma"
        echo "[*] bin/astral-plasma refreshed from $(basename "$(dirname "$BUILT")") build"
    fi
fi

# Detect compositor environment (Hyprland vs KWin/Plasma)
IS_HYPRLAND=0
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] || [ "${XDG_CURRENT_DESKTOP:-}" = "Hyprland" ]; then
    IS_HYPRLAND=1
fi

# Hand back a claim a previous boot left behind *before* taking a new one.
#
# The shell's desktop state lives in files (the KDE shortcut journal, the panel
# marker, KWin's blur snapshot), so a machine that is switched off - or crashes -
# while the shell runs never runs the exit trap below. The next login then starts
# Plasma with the shell's keys still displaced and no shell serving them, which is
# why bare Meta, Meta+W and Meta+D stay dead until something restores them. This
# is a no-op when the claim on disk is this boot's.
if [ "$IS_HYPRLAND" -eq 0 ] && [ -x "$DIR/bin/astral-plasma" ]; then
    "$DIR/bin/astral-plasma" plasma release-stale || true
fi

# Ensure shortcuts are bound and original state is snapshotted (KWin only)
if [ "$IS_HYPRLAND" -eq 0 ]; then
    bash "$DIR/scripts/bind_shortcuts.sh" meta-space || true
fi

# Tune KWin compositor blur for the shell's liquid glass. KWin executes the
# BackgroundEffect blur regions behind the panel, and an excessive radius
# homogenises the backdrop into flat grey - which makes even a genuinely
# translucent panel read as an opaque slab. This applies the configured glass
# fidelity to kwinrc; without it that setting is dead config.
if [ "$IS_HYPRLAND" -eq 0 ] && [ -x "$DIR/bin/astral-plasma" ]; then
    BLUR_PREF=$(python3 -c "
import json,sys
try:
    import os
    user = os.path.join(os.environ.get('XDG_CONFIG_HOME', os.path.expanduser('~/.config')), 'astral-plasma', 'settings.json')
    path = user if os.path.exists(user) else '$DIR/config/settings.json'
    print(json.load(open(path)).get('theme',{}).get('blurStrength', 0.85))
except Exception:
    print(0.85)
" 2>/dev/null || echo 0.85)
    "$DIR/bin/astral-plasma" blur fidelity "$BLUR_PREF" >/dev/null 2>&1 || true
fi

# Cleanup trap to restore original shortcuts and Plasma panels when Astral shell exits
cleanup() {
    trap - EXIT INT TERM
    echo ""
    echo "[*] Astral closed - cleanly restoring original shortcuts and Plasma panels..."
    if [ -n "${QS_PID:-}" ] && kill -0 "$QS_PID" 2>/dev/null; then
        kill -TERM "$QS_PID" 2>/dev/null || true
        sleep 0.3
        if kill -0 "$QS_PID" 2>/dev/null; then
            kill -9 "$QS_PID" 2>/dev/null || true
        fi
    fi
    if [ "$IS_HYPRLAND" -eq 0 ]; then
        bash "$DIR/scripts/restore_shortcuts.sh" || true
    fi
    if [ -x "$DIR/bin/astral-plasma" ]; then
        if [ "$IS_HYPRLAND" -eq 0 ]; then
            "$DIR/bin/astral-plasma" plasma restore || true
            # Blur is tuned for the shell's glass; the desktop must not keep it.
            "$DIR/bin/astral-plasma" blur restore || true
        fi
    fi
}
trap cleanup EXIT INT TERM

# Run quickshell and monitor process.
#
# The display mode is the session's: the shell never changes the refresh rate,
# at startup or on exit.
quickshell -n -p "$DIR" &
QS_PID=$!

# Disable Plasma panels and launch watchdog monitoring Quickshell (KDE only)
#
# Panels are hidden through the plasmashell *service lifecycle*: `plasma disable`
# stops `plasma-plasmashell` through systemd (and sets `hiding = windowscover`
# for a targeted panel). The user's applet configuration is never rewritten and no
# containment is ever removed, so a crash cannot cost pinned tasks, custom
# widgets or the panel layout itself.
if [ "$IS_HYPRLAND" -eq 0 ] && [ -x "$DIR/bin/astral-plasma" ]; then
    "$DIR/bin/astral-plasma" plasma disable all "$QS_PID" >/dev/null 2>&1 || true
fi

# Wait for quickshell to exit
wait "$QS_PID" || true
