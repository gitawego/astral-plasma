#!/usr/bin/env bash
# End-to-end app-platform lifecycle on a throwaway data dir:
#   pack -> install -> list -> launch plan -> remove -> list
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="${ASTRAL_PLASMA_BIN:-$ROOT/daemon/target/debug/astral-plasma}"
if [[ ! -x "$BIN" ]]; then
    cargo build --manifest-path "$ROOT/daemon/Cargo.toml"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export XDG_DATA_HOME="$TMP/data"
export XDG_RUNTIME_DIR="$TMP/run"
export WAYLAND_DISPLAY="wayland-1"
mkdir -p "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR"
: > "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"

APP_ID="io.github.astral.hello"
APP_DIR="$ROOT/sdk/examples/hello"
ARTIFACT_DIR="$TMP/artifacts"

echo "=== 1. pack ==="
"$BIN" app pack "$APP_DIR" --out "$ARTIFACT_DIR"
ARTIFACT="$(find "$ARTIFACT_DIR" -name '*.astralapp' -print -quit)"
[[ -n "$ARTIFACT" ]] || { echo "pack produced no artifact" >&2; exit 1; }
echo "artifact: $ARTIFACT"

echo "=== 2. install ==="
"$BIN" app install "$ARTIFACT"

echo "=== 3. list ==="
"$BIN" app list --json > "$TMP/installed.json"
python3 - "$TMP/installed.json" "$APP_ID" <<'PY'
import json, sys
rows = json.load(open(sys.argv[1]))
row = next((row for row in rows if row["id"] == sys.argv[2]), None)
assert row is not None, f"{sys.argv[2]} missing from app list"
assert row["version"] == "0.1.0", row["version"]
print("listed", row["id"], row["version"], "trust=" + row["trust"])
PY

echo "=== 4. launch plan ==="
"$BIN" app launch "$APP_ID" --print-command > "$TMP/launch.txt"
grep -q '^bwrap ' "$TMP/launch.txt"
grep -q '/sdk/Astral/AppKit' "$TMP/launch.txt"
grep -q '/app' "$TMP/launch.txt"
echo "sandbox command: $(wc -c < "$TMP/launch.txt") bytes"

echo "=== 5. remove ==="
"$BIN" app remove "$APP_ID"
"$BIN" app list --json > "$TMP/after.json"
python3 - "$TMP/after.json" "$APP_ID" <<'PY'
import json, sys
rows = json.load(open(sys.argv[1]))
assert not any(row["id"] == sys.argv[2] for row in rows), "app remained after remove"
print("removed", sys.argv[2])
PY

echo "PLATFORM E2E PASSED"
