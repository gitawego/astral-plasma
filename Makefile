CARGO ?= cargo
BIN_DIR = bin
TARGET = $(BIN_DIR)/astral-plasma
DAEMON_DIR = daemon

.PHONY: all build release debug test verify test-rust test-qml test-app test-apps test-boundaries doctor run stop restore clean install changelog release-tag gpu-pmu-perms appimage app-run platform-e2e help

all: build

help:
	@echo "Astral Plasma Management Makefile"
	@echo "  make build       - Build single self-contained binary to $(TARGET)"
	@echo "  make debug       - Build debug single binary"
	@echo "  make doctor      - Check dependencies and system compatibility"
	@echo "  make test        - Run all tests (Rust unit tests + QML integration tests)"
	@echo "  make verify      - Full release gate: test + every app suite + platform E2E"
	@echo "  make test-rust   - Run only Rust unit tests"
	@echo "  make test-qml    - Run only QML test suites"
	@echo "  make test-app APP=media   - Run one app's declared QML suites"
	@echo "  make test-apps   - Run every app's declared QML suites"
	@echo "  make app-run APP=media    - Run one embedded app in a minimal host window"
	@echo "  make platform-e2e - pack/install/list/launch/remove a fixture app"
	@echo "  make changelog   - Generate changelog preview from git history"
	@echo "  make release-tag - Trigger automated release (e.g. make release-tag VERSION=0.2.0)"
	@echo "  make run         - Run theme (auto-restores original top panel on exit)"
	@echo "  make appimage    - Build the portable AppImage into dist/"
	@echo "  make gpu-pmu-perms - Let GPU usage count every client (one sudo, needs CAP_PERFMON)"
	@echo "  make stop        - Stop theme and restore original top panel"
	@echo "  make restore     - Restore original KDE Plasma top panel"
	@echo "  make clean       - Clean build artifacts"

build: release

release:
	@mkdir -p $(BIN_DIR)
	$(CARGO) build --release --manifest-path $(DAEMON_DIR)/Cargo.toml
	@caps=$$(getcap $(TARGET) 2>/dev/null | sed 's/.*=//'); \
	install -m 755 $(DAEMON_DIR)/target/release/astral-plasma $(TARGET); \
	if [ -n "$$caps" ]; then \
	    if setcap $$caps $(TARGET) 2>/dev/null; then \
	        echo "Re-applied $$caps to $(TARGET)"; \
	    else \
	        echo "note: re-apply GPU counter permissions: make gpu-pmu-perms"; \
	    fi; \
	fi
	@echo "Built single self-contained binary: $(TARGET)"

debug:
	@mkdir -p $(BIN_DIR)
	$(CARGO) build --manifest-path $(DAEMON_DIR)/Cargo.toml
	install -m 755 $(DAEMON_DIR)/target/debug/astral-plasma $(TARGET)
	@echo "Built debug: $(TARGET)"

# The fast loop: library/unit/QML/boundaries. `verify` adds the per-app suites and
# the pack/install/launch lifecycle, so an app regression cannot hide behind them.
test: test-rust test-qml test-boundaries

verify: test test-apps platform-e2e

# The Rust suite must not reach the live desktop. Port tests write real INI files
# (kwinrc, kglobalshortcutsrc) and the X11 helpers open $DISPLAY; inheriting the
# developer's session meant the suite edited the *running* desktop - a live
# kwinrc ended up carrying [Xwayland] XwaylandEisNoPromptApps=<test binary>, and
# the shell's keys were re-bound in the user's own config. Every XDG directory is
# therefore redirected into a throwaway root and DISPLAY/WAYLAND_DISPLAY are
# dropped, so a test can neither read nor write the session it runs beside.
# ASTRAL_PLASMA_REQUIRE_ISOLATION makes tests/test_desktop_isolation.rs prove it.
test-rust:
	@tmp=$$(mktemp -d); \
	trap 'rm -rf "$$tmp"' EXIT; \
	env -u DISPLAY -u WAYLAND_DISPLAY \
	    XDG_CONFIG_HOME="$$tmp/config" \
	    XDG_DATA_HOME="$$tmp/data" \
	    XDG_CACHE_HOME="$$tmp/cache" \
	    XDG_STATE_HOME="$$tmp/state" \
	    ASTRAL_PLASMA_REQUIRE_ISOLATION=1 \
	    $(CARGO) test --manifest-path $(DAEMON_DIR)/Cargo.toml

test-qml:
	bash tests/run_qml_tests.sh

test-boundaries:
	@python3 scripts/check_app_boundaries.py --verbose

test-app:
	@test -n "$(APP)" || { echo "usage: make test-app APP=<name>" >&2; exit 2; }
	bash scripts/app_tests.sh "$(APP)"

test-apps:
	@set -e; \
	for app in $$(python3 -c 'import json; print(" ".join(entry["dir"].lower() for entry in json.load(open("modules/Astral/Apps/index.json"))["apps"]))'); do \
	    bash scripts/app_tests.sh "$$app"; \
	done

app-run:
	@test -n "$(APP)" || { echo "usage: make app-run APP=<name>" >&2; exit 2; }
	bash scripts/app_run.sh "$(APP)"

platform-e2e: debug
	ASTRAL_PLASMA_BIN="$(TARGET)" bash tests/platform_e2e.sh

changelog:
	@bash scripts/generate_changelog.sh

release-tag:
	@bash scripts/release.sh $(VERSION)

doctor: build
	./$(TARGET) doctor

# The dashboard's GPU % is measured from DRM engine counters. The unprivileged
# source (/proc/<pid>/fdinfo) cannot read the compositor - KWin is non-dumpable
# because of its cap_sys_nice file capabilities - so on a busy Intel iGPU it
# reported roughly half the truth (46 % while rc6 residency stayed at zero).
# The i915 perf PMU counts the whole GT and needs only CAP_PERFMON; this target
# hands it over (and re-runs harmlessly when already granted).
gpu-pmu-perms: build
	bash scripts/enable_gpu_pmu.sh

run: build
	@trap './bin/astral-plasma desktop cleanup 2>/dev/null || true; ./bin/astral-plasma plasma restore' EXIT INT TERM; \
	./bin/astral-plasma run

appimage: build
	bash packaging/appimage/build.sh --no-build

stop:
	@pkill -9 -x quickshell 2>/dev/null || true
	# Exact process name only. `pkill -f "astral-plasma"` also matches aria2c,
	# whose --input-file path lives under .../astral-plasma/downloads/, and would
	# kill every running download with it.
	@pkill -9 -x astral-plasma 2>/dev/null || true
	@./bin/astral-plasma desktop cleanup 2>/dev/null || true
	@./bin/astral-plasma plasma restore

restore:
	@./bin/astral-plasma desktop cleanup 2>/dev/null || true
	@./bin/astral-plasma plasma restore

clean:
	$(CARGO) clean --manifest-path $(DAEMON_DIR)/Cargo.toml
	rm -rf $(BIN_DIR)
