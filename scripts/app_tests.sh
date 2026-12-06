#!/usr/bin/env bash
# Run the QML suites declared by one app manifest, or the suites in an SDK example.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:-${APP:-}}"
if [[ -z "$APP" ]]; then
    echo "usage: $0 <app-name|app-dir>" >&2
    exit 2
fi

mapfile -t SUITES < <(python3 - "$ROOT" "$APP" <<'PY'
import json, pathlib, sys

root = pathlib.Path(sys.argv[1])
name = sys.argv[2]
candidate = pathlib.Path(name)
apps = root / "modules" / "Astral" / "Apps"
examples = root / "sdk" / "examples"

app_dir = None
if candidate.is_dir() and (candidate / "manifest.json").is_file():
    app_dir = candidate.resolve()
elif (apps / name).is_dir():
    app_dir = apps / name
else:
    for entry in apps.iterdir() if apps.is_dir() else []:
        if entry.name.lower() == name.lower():
            app_dir = entry
            break
if app_dir is None:
    for entry in examples.iterdir() if examples.is_dir() else []:
        if entry.name.lower() == name.lower():
            app_dir = entry
            break

if app_dir is None:
    print(f"unknown app '{name}'", file=sys.stderr)
    sys.exit(1)

manifest_path = app_dir / "manifest.json"
declared = []
if manifest_path.is_file():
    manifest = json.loads(manifest_path.read_text())
    declared = manifest.get("testSuites") or []

found = set()
for suite in declared:
    for base in (app_dir / "tests", root / "tests"):
        path = base / suite
        if path.is_file():
            found.add(path.resolve())
            break
    else:
        print(f"missing test suite {suite} for {app_dir.name}", file=sys.stderr)
        sys.exit(1)

for tests in (app_dir / "tests",):
    if tests.is_dir():
        found.update(path.resolve() for path in tests.glob("tst_*.qml"))

if not found:
    print(f"no QML suites for {app_dir.name}", file=sys.stderr)
    sys.exit(1)

for path in sorted(found):
    print(path)
PY
)

if [[ ${#SUITES[@]} -eq 0 ]]; then
    echo "no QML suites for '$APP'" >&2
    exit 1
fi

echo "=== App $APP: ${#SUITES[@]} suite(s) ==="
bash "$ROOT/tests/run_qml_tests.sh" "${SUITES[@]}"
