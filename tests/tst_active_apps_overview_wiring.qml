import QtQuick

// Meta-key active-apps overview: the cross-file wiring contract.
//
// The chain is: KWin registerShortcut("Meta") -> daemon ShellIpc whitelist ->
// quickshell IPC target "overview" -> Config.overviewVisible -> the
// Overview app -> SessionPort thumbnail cycle ->
// WindowService.activateWindow on pick, with `focus restore` on dismiss.
// Every hop is a different file and a rename at ANY hop silently kills the
// feature while every other suite stays green, so each link is pinned here at
// the source level (cache-busted reads; see tst_blur_region_teardown.qml for
// why the bust matters).
Item {
    id: testRoot
    width: 400
    height: 300

    function readLocalFile(relUrl) {
        const xhr = new XMLHttpRequest();
        // Cache-buster: Qt caches file:// reads, so a guard can silently test
        // STALE source and pass while the real file has changed. (CACHEBUST)
        const bust = (relUrl.indexOf("?") < 0 ? "?v=" : "&v=") + Date.now() + Math.random();
        xhr.open("GET", Qt.resolvedUrl(relUrl) + bust, false);
        xhr.send();
        return xhr.responseText || "";
    }

    Timer {
        interval: 50
        running: true
        repeat: false
        onTriggered: runTests()
    }

    function assert(cond, msg) {
        if (!cond) {
            console.error("FAIL: " + msg);
            Qt.exit(1);
            // Halt: falling through to the final Qt.exit(0) would overwrite
            // the exit code and turn a failing suite green.
            throw new Error(msg);
        }
    }

    function runTests() {
        console.log("RUNNING: Active apps overview Meta wiring tests");

        // ---- 1. KWin shortcut script: bare Meta registers the action -------
        const kwinJs = readLocalFile("../kwin/astral-plasma-shortcuts/contents/code/main.js");
        assert(kwinJs.length > 200, "KWin shortcuts script must be readable");
        assert(/registerShortcut\(\s*"AstralOverview"/.test(kwinJs),
            "the KWin script must register the AstralOverview action");
        assert(/"AstralOverview"[\s\S]{0,600}"Meta"/.test(kwinJs),
            "AstralOverview must be bound to the bare Meta key");
        assert(/"overview\.toggle"/.test(kwinJs),
            "AstralOverview must forward to the overview.toggle whitelisted action");

        // ---- 2. Daemon whitelist: only overview.toggle may cross ------------
        const watch = readLocalFile("../daemon/src/application/watch_events.rs");
        assert(watch.length > 1000, "watch_events.rs must be readable");
        assert(/"overview\.toggle"\s*=>\s*Some\(vec!\["call",\s*"overview",\s*"toggle"\]\)/.test(watch),
            "shell_ipc_arguments must map overview.toggle to the overview toggle IPC");

        // ---- 3. Branding: the shortcut identity exists exactly once --------
        const branding = readLocalFile("../daemon/src/domain/branding.rs");
        assert(branding.length > 500, "branding.rs must be readable");
        assert(/SHORTCUT_OVERVIEW_KEY:\s*&str\s*=\s*"AstralOverview"/.test(branding),
            "branding must own the AstralOverview shortcut key");
        assert(/SHORTCUT_OVERVIEW_LABEL/.test(branding),
            "branding must own the overview shortcut label");

        // ---- 4. Shortcut lifecycle: monitored for backup + cleared in-memory -
        const shortcuts = readLocalFile("../daemon/src/infrastructure/kwin_shortcuts.rs");
        assert(shortcuts.length > 1000, "kwin_shortcuts.rs must be readable");
        assert(/SHORTCUT_OVERVIEW_KEY/.test(shortcuts),
            "the overview key must be part of the granular backup/restore set");
        assert(/setForeignShortcut\(\[\s*'kwin',\s*'\{overview\}'/.test(shortcuts),
            "restore must clear the in-memory AstralOverview registration");

        // ---- 5. The installer binds Meta and frees it from plasmashell ------
        const bind = readLocalFile("../scripts/bind_shortcuts.sh");
        assert(bind.length > 1000, "bind_shortcuts.sh must be readable");
        assert(/--key "AstralOverview"/.test(bind),
            "the bind script must write the AstralOverview kglobalaccel entry");
        assert(/'AstralOverview'/.test(bind),
            "the bind script must register AstralOverview over D-Bus");
        assert(/16777250/.test(bind),
            "bare Meta must use Qt::Key_Meta = 16777250 for Super presses");

        // ---- 6. Manual fallback script follows the toggle-script convention -
        const toggle = readLocalFile("../scripts/toggle_overview.sh");
        assert(/call overview toggle/.test(toggle),
            "scripts/toggle_overview.sh must call the overview toggle IPC");

        // ---- 7. Shell IPC surface ------------------------------------------------
        const shell = readLocalFile("../shell.qml");
        assert(shell.length > 1000, "shell.qml must be readable");
        assert(/IpcHandler\s*\{[\s\S]{0,200}target:\s*"overview"/.test(shell),
            "shell.qml must expose the overview IPC target");
        assert(/function toggle\(\)[\s\S]{0,120}Config\.toggleOverview\(\)/.test(shell),
            "overview IPC toggle must route to Config.toggleOverview()");
        assert(/overviewAppComponent/.test(shell)
                && /"org\.astralplasma\.overview":\s*overviewAppComponent/.test(shell),
            "shell.qml must declare Overview and register it with AppHost");

        // ---- 8. Config state machine ------------------------------------------------
        const config = readLocalFile("../modules/Astral/Kernel/config/Config.qml");
        assert(config.length > 1000, "Config.qml must be readable");
        assert(/property bool overviewVisible/.test(config),
            "Config must expose the overviewVisible gate");
        assert(/function toggleOverview\(\)[\s\S]{0,200}function openOverview\(\)/.test(config),
            "Config must expose toggle/open overview functions");
        assert(/function closeOverview\(\)/.test(config),
            "Config must expose closeOverview()");
        assert(/openOverview\(\)[\s\S]{0,300}closeBottomPopout\(\)/.test(config),
            "opening the overview must close the bottom popout (single capture owner)");

        // ---- 9. The surface itself ---------------------------------------------------
        const surface = readLocalFile("../modules/Astral/Apps/Overview/OverviewApp.qml");
        assert(surface.length > 1000, "modules/Astral/Apps/Overview/OverviewApp.qml must exist and be readable");
        assert(/shellState[\s\S]{0,80}overviewVisible/.test(surface),
            "the surface must be gated by the injected shellState.overviewVisible");
        assert(/Keys\.onEscapePressed/.test(surface),
            "the surface must close on Escape");
        assert(/sessionWindows/.test(surface) && /activateSessionWindow\(/.test(surface),
            "the surface must read windows and activate through the injected SessionPort");
        assert(!/WindowService\.(windows|activateWindow|overviewThumbnails)/.test(surface),
            "the surface must not import WindowService: a Loader-loaded app gets an empty copy (spec C.10)");
        assert(/"focus",\s*"restore"/.test(surface),
            "dismissing without a pick must hand compositor activation back (focus restore)");
        assert(/!shellState\.commandLauncherVisible/.test(surface),
            "focus restore must be skipped while the command launcher takes focus");
        assert(/session\.startThumbnails\(\)/.test(surface) && /session\.stopThumbnails\(\)/.test(surface),
            "the surface must drive the thumbnail cycle through the SessionPort");

        // ---- 10. WindowService thumbnail cycle ---------------------------------------
        const ws = readLocalFile("../modules/Astral/Kernel/services/WindowService.qml");
        assert(ws.length > 1000, "WindowService.qml must be readable");
        assert(/function startOverviewThumbnails\(/.test(ws),
            "WindowService must expose startOverviewThumbnails()");
        assert(/function stopOverviewThumbnails\(/.test(ws),
            "WindowService must expose stopOverviewThumbnails()");
        assert(/overviewThumbnails/.test(ws),
            "WindowService must publish the per-window thumbnail map");
        const cycleMatch = ws.match(/PreviewCycle\s*\{[\s\S]{0,500}?interval:\s*(\d+)/);
        assert(cycleMatch !== null && Number(cycleMatch[1]) >= 1000,
            "overview PreviewCycle must be paced at >=1000ms, not 120ms per window");

        // ---- 11. UnifiedShell keyboard-focus hand-back -------------------------------
        // The shell's own surfaces request keyboard focus too (the Downloads add
        // sheet's text field, the power modal). KWin does not reassign activation
        // when a layer surface stops requesting keyboard focus, so every release
        // must call `focus restore`: a full-screen layer surface left as the
        // active window leaves the tabbox with nothing to switch away from
        // (Alt+Tab goes dead) and starves the watcher of windowActivated events.
        const unified = readLocalFile("../shell/UnifiedShell.qml");
        assert(unified.length > 1000, "shell/UnifiedShell.qml must be readable");
        assert(/WlrKeyboardFocus\.Exclusive/.test(unified),
            "UnifiedShell requests exclusive keyboard focus for text input");
        assert(/keyboardFocus:[\s\S]{0,600}requestsKeyboardFocus/.test(unified),
            "the keyboard-focus policy must be driven by one named request property");
        assert(/onRequestsKeyboardFocusChanged/.test(unified),
            "UnifiedShell must react to its keyboard-focus request ending");
        assert(/"focus",\s*"restore"/.test(unified),
            "releasing keyboard focus must hand compositor activation back (focus restore)");

        // ---- 12. Overview show/hide animation invariants -----------------------------
        // 1) offsetProgress must use a valid 6-float Theme bezier spline and Theme
        //    durations; the old 4-float [0.22, 1.0, 0.36, 1.0] silently fell back
        //    to linear easing in Qt Quick.
        const offsetBehavior = surface.match(/Behavior on offsetProgress\s*\{[\s\S]{0,600}?\}/);
        assert(offsetBehavior !== null, "OverviewApp must define Behavior on offsetProgress");
        assert(!/bezierCurve:\s*\[\s*[\d.]+\s*,\s*[\d.]+\s*,\s*[\d.]+\s*,\s*[\d.]+\s*\]/.test(surface),
            "OverviewApp must not use an invalid 4-float easing.bezierCurve (Qt falls back to linear)");
        assert(/theme\.curve(EmphasizedDecel|Expressive)/.test(offsetBehavior[0]),
            "offsetProgress must use a canonical Theme bezier curve");
        assert(/theme\.animExpressive/.test(offsetBehavior[0]),
            "offsetProgress must use canonical Theme expressive durations");

        // 2) content must not attach Behavior on opacity directly to an expression
        //    multiplied by offsetProgress (restarts a 150ms animation every frame,
        //    lagging behind the scrim and cutting off mid-fade on close).
        const contentMatch = surface.match(/id:\s*content\b[\s\S]{0,900}SmoothGridView/);
        assert(contentMatch !== null, "OverviewApp must declare the content container before SmoothGridView");
        assert(!/Behavior on opacity/.test(contentMatch[0]),
            "content must not attach Behavior on opacity to an offsetProgress-driven opacity");

        // 3) Per docs/LESSONS.md §34, do not allocate a full-screen FBO layer on
        //    the same item carrying animated scale/Translate/opacity.
        assert(!/layer\.enabled\s*:/.test(contentMatch[0]),
            "content must not enable an offscreen layer on the animated transform container");

        console.log("PASS: Active apps overview Meta wiring tests passed");
        Qt.exit(0);
    }
}
