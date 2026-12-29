#!/bin/bash
# Helper script to bind Astral Plasma keyboard shortcuts in KDE Plasma 6
set -euo pipefail

# Two callers claim the shortcuts at startup: the shell the moment it loads, and
# the daemon's watcher when it comes up. Both rewrite the same KDE configs and
# reload the same KWin script, and running them concurrently has left KWin's
# scripting service and the daemon's D-Bus service wedged - after which every
# shortcut silently did nothing. Serialise the whole bind on one lock; the
# restore path takes the same one.
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/astral-plasma-shortcuts.lock"
exec 9>"$LOCK_FILE"
flock 9

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# The desktop entries launch through the Quickshell config symlink, so they
# survive moving the checkout instead of hardcoding this machine's path.
QS_CONFIG="$HOME/.config/quickshell"
if [ ! -e "$QS_CONFIG" ]; then
    mkdir -p "$HOME/.config"
    ln -s "$DIR" "$QS_CONFIG"
fi

# Ensure desktop entries are installed in ~/.local/share/applications
mkdir -p "$HOME/.local/share/applications"
cp -f "$DIR/shortcuts/"*.desktop "$HOME/.local/share/applications/"
update-desktop-database "$HOME/.local/share/applications/" 2>/dev/null || true

MODE="${1:-meta-space}"

# 0. Atomically snapshot original shortcuts before applying overrides (idempotent)
if [ -x "$DIR/bin/astral-plasma" ]; then
    "$DIR/bin/astral-plasma" shortcuts snapshot "$MODE" 2>/dev/null || true
fi

case "$MODE" in
    "meta-space"|"space")
        echo "[*] Setting Astral Plasma Launcher shortcut to: Meta+Space (Super+Space)"
        LAUNCHER_KEY="Meta+Space"
        OVERVIEW_KEY="Meta\tMeta+W"
        ;;
    "meta"|"super")
        echo "[*] Setting Astral Plasma Launcher shortcut to: Meta key (Super key alone)"
        LAUNCHER_KEY="Meta"
        OVERVIEW_KEY="Meta+W"
        # The launcher claims Meta, so plasmashell releases its active binding
        # while preserving the Plasma default slot (Meta<TAB>Alt+F1).
        PLASMA_LAUNCHER_BIND=$'none,Meta\tAlt+F1,Activate Application Launcher'
        ;;
    "alt-space")
        echo "[*] Setting Astral Plasma Launcher shortcut to: Alt+Space"
        LAUNCHER_KEY="Alt+Space"
        OVERVIEW_KEY="Meta\tMeta+W"
        ;;
    "hyprland")
        mkdir -p "$HOME/.config/hypr"
        HYPR_BINDS_FILE="$HOME/.config/hypr/astral-binds.conf"
        cat << 'HYPREOF' > "$HYPR_BINDS_FILE"
# Astral Plasma Hyprland Keybindings
# Add the following line to your ~/.config/hypr/hyprland.conf:
# source = ~/.config/hypr/astral-binds.conf

$mainMod = SUPER

bind = $mainMod, SPACE, exec, quickshell ipc call launcher open apps
bind = $mainMod, TAB, exec, quickshell ipc call overview toggle
bind = $mainMod, D, exec, quickshell ipc call dashboard toggle
bind = $mainMod, COMMA, exec, quickshell ipc call settings toggle
bind = $mainMod, C, exec, quickshell ipc call assistant toggle
bind = $mainMod SHIFT, W, exec, quickshell ipc call wallpaper open
HYPREOF
        echo "[✓] Generated Hyprland keybindings file: $HYPR_BINDS_FILE"
        echo "[*] Include it in your ~/.config/hypr/hyprland.conf with:"
        echo "    source = ~/.config/hypr/astral-binds.conf"
        exit 0
        ;;
    *)
        echo "Usage: $0 [meta-space | meta | alt-space | hyprland]"
        exit 1
        ;;
esac

# The KWin actions own the shortcuts. Their handler forwards to the daemon,
# which runs the shell's IPC (a KWin script cannot launch processes, and
# kglobalaccel's invokeShortcut on a .desktop service only emits a signal nobody
# launches). The `services` entries must stay unbound: two owners of one key
# means neither reliably fires.
#
# Two callers claim the shortcuts on every start: the shell the moment it loads,
# and the daemon's watcher when it comes up. When they are already bound in the
# requested mode there is nothing to do - re-running the whole bind would reload
# KWin's scripting service underneath the daemon and leave its D-Bus service
# wedged, after which every shortcut silently did nothing.
EXPECTED_LAUNCHER="$LAUNCHER_KEY,none,Astral Plasma: Toggle Launcher"
CURRENT_LAUNCHER="$(kreadconfig6 --file kglobalshortcutsrc --group kwin --key AstralLauncher 2>/dev/null || true)"
PLUGIN_ENABLED="$(kreadconfig6 --file kwinrc --group Plugins --key astral-plasma-shortcutsEnabled 2>/dev/null || true)"
SCRIPT_LOADED="$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded astral-plasma-shortcuts 2>/dev/null || true)"
if [ -f "$HOME/.local/share/astral-plasma/shortcuts-backup/shortcuts_backup.json" ] \
    && [ "$PLUGIN_ENABLED" = "true" ] \
    && [ "$CURRENT_LAUNCHER" = "$EXPECTED_LAUNCHER" ] \
    && [ "$SCRIPT_LOADED" = "true" ]; then
    echo "[*] Shortcuts already bound for mode '$MODE'; nothing to do."
    exit 0
fi

kwriteconfig6 --file kglobalshortcutsrc --group "kwin" --key "AstralLauncher" "$LAUNCHER_KEY,none,Astral Plasma: Toggle Launcher"
kwriteconfig6 --file kglobalshortcutsrc --group "kwin" --key "AstralWallpaper" "Meta+Shift+W,none,Astral Plasma: Open Wallpaper Picker"
kwriteconfig6 --file kglobalshortcutsrc --group "kwin" --key "AstralAssistant" "Meta+C,none,Astral Plasma: Toggle AI Copilot"
kwriteconfig6 --file kglobalshortcutsrc --group "kwin" --key "AstralOverview" "$OVERVIEW_KEY,none,Astral Plasma: Active Apps Overview"
kwriteconfig6 --file kglobalshortcutsrc --group "kwin" --key "AstralDashboard" "Meta+D,none,Astral Plasma: Toggle Dashboard"
kwriteconfig6 --file kglobalshortcutsrc --group "kwin" --key "AstralSettings" "Meta+\\,,none,Astral Plasma: Toggle Settings"

# Ensure plasmashell does not claim or steal bare Meta while active,
# preserving its Plasma default slot (Meta<TAB>Alt+F1) for restore.
if [ -z "${PLASMA_LAUNCHER_BIND:-}" ]; then
    PLASMA_LAUNCHER_BIND=$'Alt+F1,Meta\tAlt+F1,Activate Application Launcher'
fi
kwriteconfig6 --file kglobalshortcutsrc --group "plasmashell" --key "activate application launcher" "$PLASMA_LAUNCHER_BIND"

# Clear .desktop services so KWin action has single conflict-free ownership
for entry in astral-launcher.desktop astral-wallpaper.desktop astral-assistant.desktop astral-dashboard.desktop astral-settings.desktop; do
    kwriteconfig6 --file kglobalshortcutsrc --group "services" --group "$entry" --key "_launch" --delete 2>/dev/null || true
done

# Clear displaced actions recorded in session backup from kglobalshortcutsrc
BACKUP_FILE="$HOME/.local/share/astral-plasma/shortcuts-backup/shortcuts_backup.json"
if [ -f "$BACKUP_FILE" ]; then
    python3 - << 'PYEOF'
import json, os, subprocess
backup_file = os.path.expanduser("~/.local/share/astral-plasma/shortcuts-backup/shortcuts_backup.json")
try:
    with open(backup_file, "r") as f:
        data = json.load(f)
    for disp in data.get("displaced_actions", []):
        grp = disp.get("group")
        key = disp.get("key")
        if grp and key:
            subprocess.run(["kwriteconfig6", "--file", "kglobalshortcutsrc", "--group", grp, "--key", key, "none,none"], check=False)
    single_disp = data.get("displaced_action")
    if single_disp:
        grp = single_disp.get("group")
        key = single_disp.get("key")
        if grp and key:
            subprocess.run(["kwriteconfig6", "--file", "kglobalshortcutsrc", "--group", grp, "--key", key, "none,none"], check=False)
except Exception:
    pass
PYEOF
fi

# 1. Install / update KWin script package
KWIN_SCRIPT_SRC="$DIR/kwin/astral-plasma-shortcuts"
KWIN_SCRIPT_DEST="$HOME/.local/share/kwin/scripts/astral-plasma-shortcuts"
mkdir -p "$KWIN_SCRIPT_DEST/contents/code"
cp -f "$KWIN_SCRIPT_SRC/metadata.json" "$KWIN_SCRIPT_DEST/"
cp -f "$KWIN_SCRIPT_SRC/contents/code/main.js" "$KWIN_SCRIPT_DEST/contents/code/"

# Enable in kwinrc
kwriteconfig6 --file kwinrc --group "Plugins" --key "astral-plasma-shortcutsEnabled" "true"

# 2. Dynamically reload KWin script in running session
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "astral-plasma-shortcuts" 2>/dev/null || true
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$KWIN_SCRIPT_DEST/contents/code/main.js" "astral-plasma-shortcuts" 2>/dev/null || true
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start 2>/dev/null || true

# 3. Ensure kglobalaccel registration and conflict-free single ownership
python3 - <<EOF
import dbus, json, os

KEY_CODES = {
    "meta-space": 268435488,   # Meta+Space
    "space": 268435488,
    "meta": 16777250,          # Bare Meta (Qt::Key_Meta = 16777250)
    "super": 16777250,
    "alt-space": 134217760,     # Alt+Space
}

mode = "$MODE"
if mode in ("meta", "super"):
    launcher_keys = [dbus.Int32(16777250)]
    overview_keys = [dbus.Int32(268435543)]
else:
    launcher_keys = [dbus.Int32(KEY_CODES.get(mode, 268435488))]
    # Bare Meta (16777250) as primary, Meta+W (268435543) as alternate
    overview_keys = [dbus.Int32(16777250), dbus.Int32(268435543)]

wallpaper_key = 301989975       # Meta+Shift+W
assistant_key = 268435523       # Meta+C
dashboard_key = 268435524       # Meta+D
settings_key = 268435500        # Meta+,

try:
    bus = dbus.SessionBus()
    accel = dbus.Interface(bus.get_object('org.kde.kglobalaccel', '/kglobalaccel'), 'org.kde.KGlobalAccel')

    # Register desktop targets for launch invocation
    for desktop, label in [
        ('astral-launcher.desktop', 'Astral Plasma Launcher'),
        ('astral-wallpaper.desktop', 'Astral Plasma Wallpaper Picker'),
        ('astral-assistant.desktop', 'Astral Plasma AI Copilot'),
        ('astral-dashboard.desktop', 'Astral Dashboard'),
        ('astral-settings.desktop', 'Astral Settings')
    ]:
        accel.doRegister([desktop, '_launch', desktop, label])

    # Explicitly clear .desktop services so KWin action has single ownership
    accel.setForeignShortcut(['astral-launcher.desktop', '_launch', 'default', 'Astral Plasma Launcher'], [dbus.Int32(0)])
    accel.setForeignShortcut(['astral-wallpaper.desktop', '_launch', 'default', 'Astral Plasma Wallpaper Picker'], [dbus.Int32(0)])
    accel.setForeignShortcut(['astral-assistant.desktop', '_launch', 'default', 'Astral Plasma AI Copilot'], [dbus.Int32(0)])
    accel.setForeignShortcut(['astral-dashboard.desktop', '_launch', 'default', 'Astral Dashboard'], [dbus.Int32(0)])
    accel.setForeignShortcut(['astral-settings.desktop', '_launch', 'default', 'Astral Settings'], [dbus.Int32(0)])

    # Clear displaced shortcuts in KGlobalAccel so KWin does not drop new registrations
    backup_file = os.path.expanduser("~/.local/share/astral-plasma/shortcuts-backup/shortcuts_backup.json")
    if os.path.exists(backup_file):
        try:
            with open(backup_file, "r") as f:
                bdata = json.load(f)
            for disp in bdata.get("displaced_actions", []):
                grp = disp.get("group")
                key = disp.get("key")
                if grp and key:
                    accel.setForeignShortcut([grp, key, 'default', ''], [dbus.Int32(0)])
            single_disp = bdata.get("displaced_action")
            if single_disp:
                grp = single_disp.get("group")
                key = single_disp.get("key")
                if grp and key:
                    accel.setForeignShortcut([grp, key, 'default', ''], [dbus.Int32(0)])
        except Exception as e:
            print(f"[!] DBus displaced clearing notice: {e}")

    # Free plasmashell's launcher from claiming Meta
    accel.setForeignShortcut(['plasmashell', 'activate application launcher', 'default', 'Activate Application Launcher'], [dbus.Int32(150994992)])

    # The KWin actions own the shortcuts; their script forwards to the daemon,
    # which runs the shell IPC.
    accel.setForeignShortcut(['kwin', 'AstralLauncher', 'default', 'Astral Plasma: Toggle Launcher'], launcher_keys)
    accel.setForeignShortcut(['kwin', 'AstralWallpaper', 'default', 'Astral Plasma: Open Wallpaper Picker'], [dbus.Int32(wallpaper_key)])
    accel.setForeignShortcut(['kwin', 'AstralAssistant', 'default', 'Astral Plasma: Toggle AI Copilot'], [dbus.Int32(assistant_key)])
    accel.setForeignShortcut(['kwin', 'AstralOverview', 'default', 'Astral Plasma: Active Apps Overview'], overview_keys)
    accel.setForeignShortcut(['kwin', 'AstralDashboard', 'default', 'Astral Plasma: Toggle Dashboard'], [dbus.Int32(dashboard_key)])
    accel.setForeignShortcut(['kwin', 'AstralSettings', 'default', 'Astral Plasma: Toggle Settings'], [dbus.Int32(settings_key)])

    print("[✓] Dynamically registered in KWin compositor & KGlobalAccel")
except Exception as e:
    print(f"[!] DBus registration notice: {e}")
EOF

# Reload KWin
qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure 2>/dev/null || true
echo "[✓] Global shortcut configured and active!"
