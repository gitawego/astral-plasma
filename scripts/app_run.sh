#!/usr/bin/env bash
# Run one embedded app in a minimal Quickshell host window.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:-${APP:-}}"
if [[ -z "$APP" ]]; then
    echo "usage: $0 <app-name|app-dir>" >&2
    exit 2
fi
if ! command -v quickshell >/dev/null 2>&1; then
    echo "quickshell is not installed" >&2
    exit 1
fi

APP_DIR="$(python3 - "$ROOT" "$APP" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1]); name = sys.argv[2]; candidate = pathlib.Path(name)
apps = root / "modules" / "Astral" / "Apps"
examples = root / "sdk" / "examples"
if candidate.is_dir() and (candidate / "manifest.json").is_file(): print(candidate.resolve()); raise SystemExit
for base in (apps, examples):
    if not base.is_dir(): continue
    for entry in base.iterdir():
        if entry.name.lower() == name.lower():
            print(entry.resolve()); raise SystemExit
raise SystemExit(f"unknown app '{name}'")
PY
)"
MANIFEST="$APP_DIR/manifest.json"
[[ -f "$MANIFEST" ]] || { echo "no manifest in $APP_DIR" >&2; exit 1; }
read -r APP_ID TITLE <<<"$(python3 - "$MANIFEST" <<'PY'
import json, sys
m=json.load(open(sys.argv[1]))
print(m["id"], m["name"].replace(" ", "\\ "))
PY
)"
TITLE="${TITLE//\\ / }"
ENTRY_JSON="$(python3 - "$MANIFEST" "$APP_DIR" <<'PY'
import json, sys
m=json.load(open(sys.argv[1]))
m["payloadDir"] = sys.argv[2]
m["enabled"] = True
m["blocked"] = []
print(json.dumps(m, separators=(",", ":")))
PY
)"
HOST_DIR="$(mktemp -d)"
trap 'rm -rf "$HOST_DIR"' EXIT
cat > "$HOST_DIR/shell.qml" <<QML
import QtQuick
import Quickshell
import Quickshell.Wayland
import Astral.Kernel.Host as Host

ShellRoot {
    FloatingWindow {
        width: 1100
        height: 700
        visible: true
        color: "#0b0d12"
        title: "$TITLE"
        screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

        Host.AppHost {
            id: host
            entries: [$ENTRY_JSON]
            host: ({ level: 1, floor: 1 })
        }

        Item {
            id: pane
            anchors.fill: parent

            function mountApp() {
                const item = host.activate("$APP_ID");
                if (item) {
                    item.parent = pane;
                    item.anchors.fill = pane;
                    retry.stop();
                }
            }

            Component.onCompleted: mountApp()

            Connections {
                target: host
                function onLoaderCountChanged() { pane.mountApp(); }
            }

            Timer {
                id: retry
                interval: 150
                repeat: true
                running: true
                onTriggered: pane.mountApp()
            }
        }
    }
}
QML
echo "Running $TITLE ($APP_ID) in $HOST_DIR"
QML_IMPORT_PATH="$ROOT/modules" QT_ASSUME_STDERR_HAS_CONSOLE=1 quickshell -p "$HOST_DIR"
