import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Astral.Kernel 1.0

// Active-apps overview: a fullscreen liquid-glass surface listing every
// running window with a live thumbnail and integrated type-to-search across
// both open windows and installed applications.
// Toggled by the bare Meta key:
//   KWin registerShortcut -> daemon ShellIpc whitelist -> `overview` IPC ->
//   shellState !== null && shellState.overviewVisible -> this surface asks the injected
//   SessionPort to capture thumbnails while open.
PanelWindow {
    id: root

    property ShellScreen targetScreen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    screen: targetScreen

    readonly property bool openRequested: shellState !== null && shellState.overviewVisible

    // A pick already handed activation to its window; dismissing WITHOUT a
    // pick must hand compositor activation back (`focus restore`), because
    // KWin does not reassign it when our Exclusive focus request is withdrawn
    // - which would freeze the dock's active-app display (the power modal and
    // UnifiedShell close over the exact same loop).
    property string pickedWindowId: ""
    /// SurfaceBroker is injected by the shell AppHost. A migrated surface asks
    /// for actions through the broker; the direct Config path is only a fallback
    /// for the standalone/dev case.
    property var surfaces: null
    property var shellState: null
    property var intents: null
    /// The shell's window model and actions, injected as a port.
    property var session: null
    /// Design tokens, injected as a ThemePort (`theme` + `colors`). The surface
    /// never imports the kernel theme; until the port arrives the aliases are empty
    /// objects, so bindings stay defined while the surface is still hidden.
    property var design: null
    readonly property var theme: design && design.theme ? design.theme : ({})
    readonly property var colors: design && design.colors ? design.colors : ({})

    /// Every action leaves through the broker so the shell knows which app asked
    /// (`args.from`) and the broker can refuse an app outside the load plan. The
    /// raw bus is only the standalone fallback, never the first choice.
    function dispatchIntent(name, args) {
        const payload = args || {};
        if (surfaces !== null) {
            const result = surfaces.request("org.astralplasma.overview", name, payload);
            if (result && (result.status === "applied" || result.status === "pending")) {
                return result;
            }
        }
        return intents !== null ? intents.request(name, payload) : null;
    }

    function closeOverview() {
        dispatchIntent("overview.close", {});
    }

    function openLauncher(panel) {
        dispatchIntent("launcher.open", { panel: panel, arg: root.commandArg });
    }

    function exitShell() {
        dispatchIntent("shell.exit", {});
    }

    // Window state and actions come from the injected SessionPort, never from an
    // import: a Loader-loaded app gets its own WindowService singleton with no
    // windows (spec C.10). The port is the shell's live model, so every read here
    // and every action below travels the same path the dock uses.
    readonly property var sessionWindows: session !== null ? (session.windows || []) : []
    readonly property var sessionInstalledApps: session !== null ? (session.installedApps || []) : []
    readonly property var sessionThumbnails: session !== null ? (session.overviewThumbnails || ({})) : ({})

    function activateSessionWindow(windowId) {
        if (session !== null) session.activateWindow(windowId);
    }

    function closeSessionWindow(windowId) {
        if (session !== null) session.closeWindow(windowId);
    }

    function launchSessionApp(target, meta) {
        if (session !== null) session.launchApp(target, meta);
    }

    // Entrance/exit progress. The window stays mapped while the close
    // animation still has frames (CentralDropdown's proven pattern).
    // Uses canonical 6-float Theme bezier splines and effect durations so Qt
    // Quick executes real deceleration instead of falling back to linear.
    property real offsetProgress: openRequested ? 1.0 : 0.0
    Behavior on offsetProgress {
        NumberAnimation {
            duration: root.openRequested
                ? (theme.animExpressiveDefaultEffects !== undefined ? theme.animExpressiveDefaultEffects : 200)
                : (theme.animExpressiveFastEffects !== undefined ? theme.animExpressiveFastEffects : 150)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.openRequested
                ? (theme.curveEmphasizedDecel || [0.05, 0.70, 0.10, 1.0, 1.0, 1.0])
                : (theme.curveExpressiveFastEffects || [0.31, 0.94, 0.34, 1.0, 1.0, 1.0])
        }
    }

    visible: offsetProgress > 0.001
    onVisibleChanged: {
        if (!visible && !openRequested) {
            root.queryText = "";
        }
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Transparent root surface - background scrim is handled by child Rectangle
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: openRequested ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // Compositor backdrop blur across the whole surface. ONE boolean gates
    // every dimension, so the region is always a valid positive-area rect or
    // fully empty - never a degenerate sliver KWin would keep painting. It
    // clears the moment closing starts, while 650ms of animation frames
    // remain to flush the clear (docs/LESSONS.md blur-region teardown rules).
    readonly property bool blurWanted: openRequested
    BackgroundEffect.blurRegion: Region {
        x: 0
        y: 0
        width: root.blurWanted ? root.width : 0
        height: root.blurWanted ? root.height : 0
    }

    // Installed applications source (the shell's live index, through the port)
    readonly property var installedApps: root.sessionInstalledApps

    // Search query state
    property string queryText: ""
    readonly property string searchQuery: queryText.trim().toLowerCase()

    // Command shortcuts definitions (matching CommandLauncher)
    readonly property var commandItems: [
        {
            id: "wallpaper",
            name: "Wallpaper",
            description: "Change the current wallpaper",
            icon: "wallpaper",
            aliases: ["wallpaper", "wp", "wallpapers", "background"]
        },
        {
            id: "scheme",
            name: "Color Scheme",
            description: "Switch Material 3 color presets",
            icon: "palette",
            aliases: ["scheme", "color", "colors", "theme"]
        },
        {
            id: "mode",
            name: "Dark / Light Mode",
            description: "Toggle system dark or light appearance",
            icon: "brightness_6",
            aliases: ["mode", "dark", "light", "appearance"]
        },
        {
            id: "settings",
            name: "System Settings",
            description: "Jump to system configuration pages",
            icon: "settings",
            aliases: ["settings", "set", "config", "preferences"]
        },
        {
            id: "exit",
            name: "Exit Astral Plasma",
            description: "Leave the shell and restore the Plasma desktop",
            icon: "exit_to_app",
            aliases: ["exit", "quit", "leave"]
        }
    ]

    readonly property bool isCommandMode: queryText.startsWith(">")
    readonly property string commandName: {
        if (!isCommandMode) return "";
        const parts = queryText.slice(1).trim().split(" ");
        return parts[0].toLowerCase();
    }
    readonly property string commandArg: {
        if (!isCommandMode) return "";
        const parts = queryText.slice(1).trim().split(" ");
        return parts.length > 1 ? parts.slice(1).join(" ").toLowerCase() : "";
    }

    // Navigation indices
    property int selectedSearchIndex: 0
    property int selectedGridIndex: 0

    // Match scoring helper: exact = 100, prefix = 80, word-start = 60, substring = 40
    function scoreItem(text, q) {
        if (!text) return 0;
        const t = text.toLowerCase();
        if (t === q) return 100;
        if (t.startsWith(q)) return 80;
        const wordIdx = t.indexOf(" " + q);
        if (wordIdx !== -1) return 60;
        if (t.indexOf(q) !== -1) return 40;
        return 0;
    }

    // Filtered & ranked commands matching search query or command mode
    readonly property var matchingCommands: {
        if (isCommandMode) {
            const q = commandName;
            if (!q) return commandItems;
            const scored = [];
            for (let i = 0; i < commandItems.length; i++) {
                const item = commandItems[i];
                let best = scoreItem(item.id, q);
                best = Math.max(best, scoreItem(item.name, q));
                for (let a = 0; a < item.aliases.length; a++) {
                    best = Math.max(best, scoreItem(item.aliases[a], q));
                }
                if (best === 0) {
                    if (item.id.indexOf(q) !== -1 || item.name.toLowerCase().indexOf(q) !== -1) {
                        best = 30;
                    }
                    for (let a = 0; a < item.aliases.length; a++) {
                        if (item.aliases[a].indexOf(q) !== -1) best = Math.max(best, 30);
                    }
                }
                if (best > 0) {
                    scored.push({ cmd: item, score: best });
                }
            }
            scored.sort((a, b) => b.score - a.score);
            return scored.map(item => item.cmd);
        } else {
            if (!searchQuery || searchQuery.length < 3) return [];
            const q = searchQuery;
            const scored = [];
            for (let i = 0; i < commandItems.length; i++) {
                const item = commandItems[i];
                let best = scoreItem(item.id, q);
                best = Math.max(best, scoreItem(item.name, q));
                for (let a = 0; a < item.aliases.length; a++) {
                    best = Math.max(best, scoreItem(item.aliases[a], q));
                }
                if (best >= 60) {
                    scored.push({ cmd: item, score: best });
                }
            }
            scored.sort((a, b) => b.score - a.score);
            return scored.map(item => item.cmd);
        }
    }

    // Filtered & ranked open windows matching search query
    readonly property var matchingWindows: {
        if (!searchQuery || isCommandMode) return [];
        const q = searchQuery;
        const wins = root.sessionWindows;
        const scored = [];
        for (let i = 0; i < wins.length; i++) {
            const w = wins[i];
            const sApp = scoreItem(w.appName, q);
            const sTitle = scoreItem(w.title, q);
            const sId = scoreItem(w.appId, q);
            const best = Math.max(sApp, sTitle, sId);
            if (best > 0) {
                scored.push({ win: w, score: best });
            }
        }
        scored.sort((a, b) => b.score - a.score);
        return scored.map(item => item.win);
    }

    // Filtered & ranked installed applications matching search query
    readonly property var matchingInstalledApps: {
        if (!searchQuery || isCommandMode) return [];
        const q = searchQuery;
        const apps = root.installedApps || [];
        const scored = [];
        for (let i = 0; i < apps.length; i++) {
            const a = apps[i];
            const sName = scoreItem(a.name, q);
            const sComment = scoreItem(a.comment, q);
            const sExec = scoreItem(a.exec, q);
            const best = Math.max(sName, sComment > 0 ? sComment - 20 : 0, sExec > 0 ? sExec - 30 : 0);
            if (best > 0) {
                scored.push({ app: a, score: best });
            }
        }
        scored.sort((a, b) => b.score - a.score);
        const maxMatches = 12;
        return scored.slice(0, maxMatches).map(item => item.app);
    }

    // Unified flat list for search navigation & virtualized display
    readonly property var searchResults: {
        if (!searchQuery && !isCommandMode) return [];
        const res = [];
        if (isCommandMode) {
            for (let k = 0; k < matchingCommands.length; k++) {
                res.push({ type: "command", data: matchingCommands[k] });
            }
            return res;
        }
        for (let i = 0; i < matchingWindows.length; i++) {
            res.push({ type: "window", data: matchingWindows[i] });
        }
        for (let j = 0; j < matchingInstalledApps.length; j++) {
            res.push({ type: "app", data: matchingInstalledApps[j] });
        }
        for (let k = 0; k < matchingCommands.length; k++) {
            res.push({ type: "command", data: matchingCommands[k] });
        }
        return res;
    }

    onQueryTextChanged: {
        if (searchInput.text !== root.queryText) {
            searchInput.text = root.queryText;
        }
        selectedSearchIndex = 0;
        if (resultsList && resultsList.visible) {
            resultsList.positionViewAtIndex(0, ListView.Beginning);
        }
    }

    onSelectedSearchIndexChanged: {
        if (resultsList && resultsList.visible && selectedSearchIndex >= 0 && selectedSearchIndex < searchResults.length) {
            resultsList.positionViewAtIndex(selectedSearchIndex, ListView.Contain);
        }
    }

    function selectNextSearchItem() {
        if (searchResults.length > 0) {
            selectedSearchIndex = Math.min(searchResults.length - 1, selectedSearchIndex + 1);
        }
    }

    function selectPreviousSearchItem() {
        if (searchResults.length > 0) {
            selectedSearchIndex = Math.max(0, selectedSearchIndex - 1);
        }
    }

    function executeCommand(cmd) {
        if (!cmd) return;
        const id = cmd.id;
        root.closeOverview();
        if (id === "wallpaper") {
            root.openLauncher("wallpaper");
        } else if (id === "scheme") {
            root.openLauncher("scheme");
        } else if (id === "mode") {
            root.openLauncher("mode");
        } else if (id === "settings") {
            root.openLauncher("settings");
        } else if (id === "exit") {
            root.exitShell();
        }
    }

    function executeSearchItem() {
        if (searchResults.length === 0) {
            if (root.isCommandMode) {
                const cmdName = root.commandName;
                if (cmdName === "wallpaper" || cmdName === "wp" || cmdName === "wallpapers" || cmdName === "background") {
                    root.closeOverview();
                    root.openLauncher("wallpaper");
                    return;
                } else if (cmdName === "scheme" || cmdName === "color" || cmdName === "colors" || cmdName === "theme") {
                    root.closeOverview();
                    root.openLauncher("scheme");
                    return;
                } else if (cmdName === "mode" || cmdName === "dark" || cmdName === "light" || cmdName === "appearance") {
                    root.closeOverview();
                    root.openLauncher("mode");
                    return;
                } else if (cmdName === "settings" || cmdName === "set" || cmdName === "config" || cmdName === "preferences") {
                    root.closeOverview();
                    root.openLauncher("settings");
                    return;
                } else if (cmdName === "exit" || cmdName === "quit" || cmdName === "leave") {
                    root.closeOverview();
                    root.exitShell();
                    return;
                }
            }
            return;
        }
        const item = searchResults[selectedSearchIndex];
        if (!item) return;
        if (item.type === "window") {
            root.pickedWindowId = String(item.data.id);
            root.activateSessionWindow(item.data.id);
            root.closeOverview();
        } else if (item.type === "app") {
            root.launchSessionApp(item.data.desktop_file || item.data.exec || item.data.name, item.data);
            root.closeOverview();
        } else if (item.type === "command") {
            root.executeCommand(item.data);
        }
    }

    function selectGridLeft() {
        const count = root.sessionWindows.length;
        if (count > 0) {
            selectedGridIndex = Math.max(0, selectedGridIndex - 1);
        }
    }

    function selectGridRight() {
        const count = root.sessionWindows.length;
        if (count > 0) {
            selectedGridIndex = Math.min(count - 1, selectedGridIndex + 1);
        }
    }

    function selectGridUp() {
        const count = root.sessionWindows.length;
        const cols = root.grid.cols || 1;
        if (count > 0) {
            selectedGridIndex = Math.max(0, selectedGridIndex - cols);
        }
    }

    function selectGridDown() {
        const count = root.sessionWindows.length;
        const cols = root.grid.cols || 1;
        if (count > 0) {
            selectedGridIndex = Math.min(count - 1, selectedGridIndex + cols);
        }
    }

    function executeGridItem() {
        const wins = root.sessionWindows;
        if (selectedGridIndex >= 0 && selectedGridIndex < wins.length) {
            const win = wins[selectedGridIndex];
            root.pickedWindowId = String(win.id);
            root.activateSessionWindow(win.id);
            root.closeOverview();
        }
    }

    // Escape closes. The scrim handles pointer dismissal; Meta toggles from
    // anywhere through IPC and needs no focus of its own.
    Item {
        id: keySink
        anchors.fill: parent
        focus: root.openRequested && !searchInput.activeFocus
        Keys.onEscapePressed: root.closeOverview()
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.closeOverview()
    }

    Process {
        id: focusRestoreProc
    }

    Connections {
        target: shellState
        function onOverviewVisibleChanged() {
            if (shellState !== null && shellState.overviewVisible) {
                root.pickedWindowId = "";
                root.queryText = "";
                root.selectedSearchIndex = 0;
                root.selectedGridIndex = 0;
                searchInput.text = "";
                searchInput.forceActiveFocus();
                if (session !== null) session.startThumbnails();
                // The shared app index caches live desktop entries, so it is
                // re-read on every open: an application installed while the shell
                // runs must be searchable here too (a cached list of live things
                // is a stale list).
                if (session !== null) session.reloadInstalledApps();
            } else {
                if (session !== null) session.stopThumbnails();
                if (root.pickedWindowId === "" && shellState !== null && !shellState.commandLauncherVisible) {
                    focusRestoreProc.command = [shellState.daemonBin, "focus", "restore"];
                    focusRestoreProc.running = true;
                }
                root.pickedWindowId = "";
            }
        }
    }

    // Windows opening/closing while the overview is visible re-target the
    // rotation without restarting it (PreviewCycle re-reads items at wrap).
    Connections {
        target: root.session
        function onWindowsChanged() {
            if (shellState !== null && shellState.overviewVisible) {
                if (session !== null) session.refreshThumbnails();
            }
        }
    }

    // Dim scrim fading smoothly with entrance (never an opaque slab)
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.55)
        opacity: root.offsetProgress
    }

    // Subtle vertical depth gradient behind cards for authentic dark glass depth
    Rectangle {
        anchors.fill: parent
        opacity: root.offsetProgress
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.28) }
            GradientStop { position: 0.45; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.38) }
        }
    }

    // Integrated Liquid Glass Search & Status Capsule (macOS & Raycast style)
    LiquidGlassCard {
        id: searchCapsule
        anchors.top: parent.top
        anchors.topMargin: Math.max(16, root.gridMargin * 0.32)
        anchors.horizontalCenter: parent.horizontalCenter
        height: 46
        width: Math.min((root.searchQuery.length > 0 || root.isCommandMode) ? 680 : 540, root.width - 48)
        radius: theme.radiusGlassPill
        elevation: 8
        showShadow: true
        showSpecular: true
        showCaustic: true
        opacity: root.offsetProgress

        Behavior on width {
            NumberAnimation {
                duration: theme.animExpressiveFastSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: theme.curveExpressiveDefaultSpatial
            }
        }

        transform: Translate {
            y: (1.0 - root.offsetProgress) * -20
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 12
            spacing: 10

            MaterialIcon {
                text: root.isCommandMode ? "terminal" : "search"
                size: 20
                color: (root.searchQuery.length > 0 || root.isCommandMode) ? colors.primary : colors.textMuted
            }

            TextInput {
                id: searchInput
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                font.family: theme.fontFamily
                font.pixelSize: 14
                font.weight: Font.Medium
                color: "#FFFFFF"
                selectByMouse: true
                clip: true
                text: root.queryText
                onTextEdited: {
                    root.queryText = text;
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !searchInput.text && !searchInput.inputMethodComposing
                    text: "Search windows & apps, or type > for commands..."
                    font: searchInput.font
                    color: Qt.alpha("#FFFFFF", 0.45)
                }

                Keys.onEscapePressed: {
                    if (root.queryText.length > 0) {
                        root.queryText = "";
                    } else {
                        root.closeOverview();
                    }
                }

                Keys.onPressed: (event) => {
                    if (event.key === Qt.Key_Escape) {
                        if (root.queryText.length > 0) {
                            root.queryText = "";
                            event.accepted = true;
                        } else {
                            root.closeOverview();
                            event.accepted = true;
                        }
                    } else if (event.key === Qt.Key_Down) {
                        if (root.searchQuery.length > 0 || root.isCommandMode) {
                            root.selectNextSearchItem();
                        } else {
                            root.selectGridDown();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up) {
                        if (root.searchQuery.length > 0 || root.isCommandMode) {
                            root.selectPreviousSearchItem();
                        } else {
                            root.selectGridUp();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Left) {
                        if (root.searchQuery.length === 0 && !root.isCommandMode) {
                            root.selectGridLeft();
                            event.accepted = true;
                        }
                    } else if (event.key === Qt.Key_Right) {
                        if (root.searchQuery.length === 0 && !root.isCommandMode) {
                            root.selectGridRight();
                            event.accepted = true;
                        }
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (root.searchQuery.length > 0 || root.isCommandMode) {
                            root.executeSearchItem();
                        } else {
                            root.executeGridItem();
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Tab) {
                        if (root.searchResults.length > 0) {
                            root.executeSearchItem();
                            event.accepted = true;
                        }
                    }
                }
            }

            // Results count badge when searching
            Rectangle {
                visible: root.searchQuery.length > 0 || root.isCommandMode
                height: 22
                width: matchText.implicitWidth + 14
                radius: 11
                color: colors.primaryContainer

                Text {
                    id: matchText
                    anchors.centerIn: parent
                    text: root.isCommandMode
                        ? (root.matchingCommands.length + " command" + (root.matchingCommands.length === 1 ? "" : "s"))
                        : (root.matchingWindows.length + " win · " + root.matchingInstalledApps.length + " app" + (root.matchingCommands.length > 0 ? (" · " + root.matchingCommands.length + " cmd") : ""))
                    font.family: theme.fontFamily
                    font.pixelSize: theme.fontLabelSmall
                    font.weight: Font.Bold
                    color: colors.onPrimaryContainer
                }
            }

            // Clear search button
            Rectangle {
                visible: searchInput.text.length > 0
                width: 24
                height: 24
                radius: 12
                color: clearMouse.containsMouse ? colors.glassCardHover : "transparent"

                MaterialIcon {
                    anchors.centerIn: parent
                    text: "close"
                    size: 15
                    color: clearMouse.containsMouse ? "#FFFFFF" : colors.textMuted
                }

                MouseArea {
                    id: clearMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.queryText = "";
                        searchInput.forceActiveFocus();
                    }
                }
            }

            // Active windows badge and Esc hint when idle
            Row {
                visible: root.searchQuery.length === 0
                spacing: 6
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    height: 22
                    width: badgeText.implicitWidth + 14
                    radius: 11
                    color: colors.primaryContainer

                    Row {
                        anchors.centerIn: parent
                        spacing: 4

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "space_dashboard"
                            size: 13
                            color: colors.onPrimaryContainer
                        }

                        Text {
                            id: badgeText
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(root.sessionWindows.length) + " Active"
                            font.family: theme.fontFamily
                            font.pixelSize: theme.fontLabelSmall
                            font.weight: Font.Bold
                            color: colors.onPrimaryContainer
                        }
                    }
                }

                Rectangle {
                    height: 22
                    width: escText.implicitWidth + 12
                    radius: 6
                    color: Qt.rgba(1, 1, 1, colors.isDarkMode ? 0.08 : 0.12)
                    border.width: 1
                    border.color: colors.glassBorderSubtle

                    Text {
                        id: escText
                        anchors.centerIn: parent
                        text: "esc"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: colors.textMuted
                    }
                }
            }
        }
    }

    OverviewLayout {
        id: layout
    }

    readonly property int gridMargin: theme.spaceExtraLarge * 2
    readonly property int gridGap: theme.spaceLarge
    readonly property real availW: Math.max(0, root.width - 2 * root.gridMargin)
    readonly property real availH: Math.max(0, root.height - 2 * root.gridMargin - 28)
    readonly property var grid: layout.compute(
        root.availW,
        root.availH,
        root.sessionWindows.length,
        { gap: root.gridGap })
    readonly property bool gridOverflow: root.grid.gridH > root.availH

    // macOS Exposé dispersal entrance: board glides vertically and settles cleanly.
    // Search-mode crossfade lives on its own property so show/hide offsetProgress
    // drives opacity directly with zero competing Behavior lag, and no offscreen
    // FBO layer sits on the animated transform container (docs/LESSONS.md §34).
    Item {
        id: content
        anchors.fill: parent
        property real gridModeOpacity: root.searchQuery.length === 0 ? 1.0 : 0.0
        Behavior on gridModeOpacity {
            NumberAnimation {
                duration: theme.animExpressiveFastEffects !== undefined ? theme.animExpressiveFastEffects : 150
                easing.type: Easing.BezierSpline
                easing.bezierCurve: theme.curveExpressiveFastEffects || [0.31, 0.94, 0.34, 1.0, 1.0, 1.0]
            }
        }
        visible: root.searchQuery.length === 0
        opacity: gridModeOpacity * root.offsetProgress
        scale: 0.95 + 0.05 * root.offsetProgress
        transform: Translate {
            y: (1.0 - root.offsetProgress) * 18
        }
        transformOrigin: Item.Center

        SmoothGridView {
            id: gridV
            visible: root.grid.cols > 0
            clip: root.gridOverflow
            width: root.grid.cols > 0 ? root.grid.gridW + root.gridGap : 0
            height: root.gridOverflow ? root.availH : root.grid.gridH + root.gridGap
            x: (root.width - width) / 2 + root.gridGap / 2
            y: root.gridOverflow ? (root.gridMargin + 24) : ((root.height - height) / 2 + root.gridGap / 2 + 16)
            cellWidth: root.grid.cellW + root.gridGap
            cellHeight: root.grid.cellH + root.gridGap
            interactive: contentHeight > height
            model: root.sessionWindows

            delegate: Item {
                id: cardWrapper
                width: root.grid.cellW
                height: root.grid.cellH

                readonly property bool isPicked: root.pickedWindowId === String(modelData.id)
                readonly property bool isOtherPicked: root.pickedWindowId !== "" && !isPicked
                readonly property bool isKeyboardSelected: root.searchQuery.length === 0 && root.selectedGridIndex === index

                z: isPicked ? 100 : (cardMouse.containsMouse || isKeyboardSelected ? 35 : (modelData.isActive ? 5 : 1))

                // macOS Exposé: other cards dissolve smoothly when one is chosen
                opacity: isOtherPicked ? 0.0 : 1.0
                Behavior on opacity {
                    NumberAnimation {
                        duration: theme.animExpressiveFastEffects
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: theme.curveExpressiveFastEffects
                    }
                }

                // macOS Exposé spring physics: subtle 3.5% lift on hover, zoom forward on selection
                scale: isPicked ? 1.08 : (cardMouse.containsMouse || isKeyboardSelected ? 1.035 : 1.0)
                Behavior on scale {
                    NumberAnimation {
                        duration: theme.animExpressiveFastSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: theme.curveExpressiveFastSpatial
                    }
                }

                transform: Translate {
                    y: (cardMouse.containsMouse || isKeyboardSelected) ? -4 : 0
                    Behavior on y {
                        NumberAnimation {
                            duration: theme.animExpressiveFastSpatial
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: theme.curveExpressiveFastSpatial
                        }
                    }
                }

                LiquidGlassCard {
                    id: card
                    anchors.fill: parent
                    radius: theme.radiusGlassCard
                    interactive: true
                    hovered: cardMouse.containsMouse || isKeyboardSelected
                    selected: Boolean(modelData.isActive) || isKeyboardSelected
                    accentGlint: (modelData.isActive || isKeyboardSelected) ? colors.primary : colors.glassBorderSpecular
                    elevation: isPicked ? 24 : (cardMouse.containsMouse || isKeyboardSelected ? 16 : (modelData.isActive ? 8 : 4))
                    showShadow: true
                    showSpecular: true
                    showCaustic: true
                    showRefraction: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: theme.padSmall
                        spacing: theme.spaceSmall

                        // Thumbnail well: concentric inner radius
                        // R_inner = R_outer - padding (AGENTS.md glass rule).
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            Rectangle {
                                anchors.fill: parent
                                radius: theme.radiusGlassCard - theme.padSmall
                                color: colors.surfaceContainerLowest
                                border.width: 1
                                border.color: (cardMouse.containsMouse || isKeyboardSelected)
                                    ? Qt.alpha(colors.primary, 0.45)
                                    : (modelData.isActive
                                        ? Qt.alpha(colors.primary, 0.25)
                                        : (colors.isDarkMode ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.06)))
                                clip: true

                                Behavior on border.color { ColorAnimation { duration: theme.animExpressiveFastEffects } }

                                LiveWindowThumbnail {
                                    id: thumb
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    source: root.sessionThumbnails[String(modelData.id)] || ""
                                    identity: modelData.id
                                    fillMode: Image.PreserveAspectFit
                                }

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: "wallpaper"
                                    size: 28
                                    color: colors.textOnSurfaceVariant
                                    visible: !thumb.hasImage
                                }

                                // Specular top glint on thumbnail inner well
                                Rectangle {
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 1
                                    color: Qt.rgba(1, 1, 1, colors.isDarkMode ? 0.16 : 0.35)
                                }
                            }
                        }

                        // App identity card footer
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            spacing: theme.spaceSmall

                            Item {
                                Layout.preferredWidth: 18
                                Layout.preferredHeight: 18

                                Image {
                                    anchors.fill: parent
                                    source: (shellState !== null ? shellState.iconUrl(modelData.iconName) : "")
                                    fillMode: Image.PreserveAspectFit
                                    visible: status === Image.Ready
                                }

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: modelData.materialIcon ? modelData.materialIcon : "window"
                                    size: 15
                                    color: colors.primary
                                    visible: !parent.children[0].visible
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: (modelData.title && modelData.title.trim() !== "")
                                    ? modelData.title
                                    : (modelData.appName || "")
                                font.family: theme.fontFamily
                                font.pixelSize: theme.fontLabelSmall
                                font.weight: modelData.isActive ? Font.Bold : Font.Medium
                                color: modelData.isActive ? colors.primary : colors.textOnSurface
                                elide: Text.ElideRight
                            }

                            // Active window indicator dot
                            Rectangle {
                                visible: Boolean(modelData.isActive)
                                Layout.preferredWidth: 6
                                Layout.preferredHeight: 6
                                radius: 3
                                color: colors.primary
                            }
                        }
                    }

                    // macOS-like circular close ("X") button on card hover
                    Rectangle {
                        id: closeBtn
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: Math.round(theme.padSmall * 0.75)
                        width: 22
                        height: 22
                        radius: 11
                        z: 50
                        color: closeMouse.containsMouse
                            ? colors.accentError
                            : (colors.isDarkMode ? Qt.rgba(0.12, 0.12, 0.16, 0.85) : Qt.rgba(1.0, 1.0, 1.0, 0.90))
                        border.width: 1
                        border.color: closeMouse.containsMouse
                            ? colors.accentOnError
                            : (colors.isDarkMode ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(0, 0, 0, 0.12))

                        opacity: cardMouse.containsMouse ? 1.0 : 0.0
                        scale: cardMouse.containsMouse ? (closeMouse.pressed ? 0.88 : (closeMouse.containsMouse ? 1.10 : 1.0)) : 0.70
                        visible: opacity > 0.01

                        Behavior on opacity { NumberAnimation { duration: theme.animExpressiveFastEffects } }
                        Behavior on scale {
                            NumberAnimation {
                                duration: theme.animExpressiveFastSpatial
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: theme.curveExpressiveFastSpatial
                            }
                        }
                        Behavior on color { ColorAnimation { duration: theme.animExpressiveFastEffects } }

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "close"
                            size: 13
                            color: closeMouse.containsMouse ? colors.accentOnError : colors.textOnSurface
                        }

                        MouseArea {
                            id: closeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                mouse.accepted = true;
                                root.closeSessionWindow(modelData.id);
                            }
                        }
                    }

                    MouseArea {
                        id: cardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPositionChanged: root.selectedGridIndex = index
                        onClicked: {
                            root.pickedWindowId = String(modelData.id);
                            root.activateSessionWindow(modelData.id);
                            root.closeOverview();
                        }
                    }
                }
            }
        }

        // Empty state: an empty overview is an invitation, not a void.
        Column {
            anchors.centerIn: parent
            spacing: theme.spaceMedium
            visible: root.sessionWindows.length === 0

            MaterialIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "space_dashboard"
                size: 44
                color: colors.textOnSurfaceVariant
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "No open windows"
                font.family: theme.fontFamily
                font.pixelSize: theme.fontBodyMedium
                font.weight: Font.Medium
                color: colors.textOnSurfaceVariant
            }
        }
    }

    // Unified Liquid Glass Search Results Board
    Item {
        id: searchResultsContainer
        visible: root.searchQuery.length > 0 || root.isCommandMode
        anchors.top: searchCapsule.bottom
        anchors.topMargin: 16
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(760, root.width - 48)

        readonly property real estimatedContentHeight: {
            if (root.searchResults.length === 0) return 140;
            let h = 0;
            if (root.matchingCommands.length > 0) {
                h += 34 + root.matchingCommands.length * 52;
            }
            if (root.matchingWindows.length > 0) {
                h += 34 + root.matchingWindows.length * 62;
            }
            if (root.matchingInstalledApps.length > 0) {
                h += 34 + root.matchingInstalledApps.length * 54;
            }
            return h + 28;
        }

        height: Math.min(estimatedContentHeight, Math.min(root.height - searchCapsule.y - searchCapsule.height - 40, 560))
        property real searchModeOpacity: (root.searchQuery.length > 0 || root.isCommandMode) ? 1.0 : 0.0
        Behavior on searchModeOpacity {
            NumberAnimation {
                duration: theme.animExpressiveFastEffects !== undefined ? theme.animExpressiveFastEffects : 150
                easing.type: Easing.BezierSpline
                easing.bezierCurve: theme.curveExpressiveFastEffects || [0.31, 0.94, 0.34, 1.0, 1.0, 1.0]
            }
        }
        opacity: searchModeOpacity * root.offsetProgress
        scale: (root.searchQuery.length > 0 || root.isCommandMode) ? 1.0 : 0.96
        transform: Translate {
            y: (root.searchQuery.length > 0 || root.isCommandMode) ? 0 : 16
            Behavior on y {
                NumberAnimation {
                    duration: theme.animExpressiveFastSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: theme.curveExpressiveDefaultSpatial
                }
            }
        }

        Behavior on height {
            NumberAnimation {
                duration: theme.animExpressiveFastSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: theme.curveExpressiveDefaultSpatial
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: theme.animExpressiveFastSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: theme.curveExpressiveDefaultSpatial
            }
        }

        LiquidGlassCard {
            id: searchCard
            anchors.fill: parent
            radius: theme.radiusGlassModal
            elevation: 16
            showShadow: true
            showSpecular: true
            showCaustic: true
            showRefraction: true

            // Results List View
            SmoothListView {
                id: resultsList
                anchors.fill: parent
                anchors.margins: 14
                clip: true
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds
                model: root.searchResults
                currentIndex: root.selectedSearchIndex
                highlightFollowsCurrentItem: true
                reuseItems: true
                cacheBuffer: 160
                pixelAligned: true
                highlightMoveDuration: 0

                section.property: "type"
                section.criteria: ViewSection.FullString
                section.delegate: Item {
                    width: resultsList.width
                    height: 34

                    Row {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        spacing: 8

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: section === "window" ? "space_dashboard" : (section === "command" ? "terminal" : "apps")
                            size: 14
                            color: colors.primary
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: section === "window" ? "OPEN WINDOWS" : (section === "command" ? "COMMANDS" : "APPLICATIONS")
                            font.family: theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: 0.8
                            color: colors.textMuted
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: 16
                            width: secBadge.implicitWidth + 8
                            radius: 8
                            color: Qt.rgba(1, 1, 1, colors.isDarkMode ? 0.08 : 0.12)

                            Text {
                                id: secBadge
                                anchors.centerIn: parent
                                text: String(section === "window" ? root.matchingWindows.length : (section === "command" ? root.matchingCommands.length : root.matchingInstalledApps.length))
                                font.family: theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: colors.textMuted
                            }
                        }
                    }
                }

                delegate: Rectangle {
                    id: resultRow
                    required property var modelData
                    required property int index

                    readonly property bool isSelected: root.selectedSearchIndex === index
                    readonly property bool isWindow: modelData.type === "window"
                    readonly property bool isCommand: modelData.type === "command"
                    width: resultsList.width
                    height: isWindow ? 58 : 50
                    radius: theme.radiusGlassItem
                    color: isSelected
                        ? colors.glassCardActive
                        : (rowMouse.containsMouse ? colors.glassCardHover : "transparent")
                    border.color: isSelected
                        ? colors.glassBorderSpecular
                        : (rowMouse.containsMouse ? colors.glassBorderSubtle : "transparent")
                    border.width: isSelected ? 1.5 : 1

                    scale: rowMouse.pressed ? 0.985 : (rowMouse.containsMouse ? 1.008 : 1.0)
                    Behavior on scale {
                        NumberAnimation {
                            duration: theme.animExpressiveFastSpatial
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: theme.curveExpressiveFastSpatial
                        }
                    }
                    Behavior on color { ColorAnimation { duration: theme.animExpressiveFastEffects } }
                    Behavior on border.color { ColorAnimation { duration: theme.animExpressiveFastEffects } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        // Window item: Live thumbnail preview box with overlaid app icon
                        Item {
                            visible: resultRow.isWindow
                            Layout.preferredWidth: 68
                            Layout.preferredHeight: 42
                            Layout.alignment: Qt.AlignVCenter

                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                color: colors.surfaceContainerLowest
                                border.width: 1
                                border.color: isSelected ? Qt.alpha(colors.primary, 0.45) : Qt.rgba(1, 1, 1, 0.10)
                                clip: true

                                LiveWindowThumbnail {
                                    id: rowThumb
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    source: root.sessionThumbnails[String(modelData.data.id)] || ""
                                    identity: modelData.data.id
                                    fillMode: Image.PreserveAspectFit
                                }

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: "wallpaper"
                                    size: 20
                                    color: colors.textOnSurfaceVariant
                                    visible: !rowThumb.hasImage
                                }
                            }

                            // Small overlaid icon badge
                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.right: parent.right
                                anchors.bottomMargin: -2
                                anchors.rightMargin: -2
                                width: 18
                                height: 18
                                radius: 4
                                color: colors.surfaceContainer
                                border.width: 1
                                border.color: colors.glassBorderSubtle

                                Image {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    source: (shellState !== null ? shellState.iconUrl(modelData.data.iconName) : "")
                                    fillMode: Image.PreserveAspectFit
                                    visible: status === Image.Ready
                                }

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: modelData.data.materialIcon || "window"
                                    size: 11
                                    color: colors.primary
                                    visible: !parent.children[0].visible
                                }
                            }
                        }

                        // App item: Application Icon
                        Item {
                            visible: !resultRow.isWindow && !resultRow.isCommand
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            Layout.alignment: Qt.AlignVCenter

                            Image {
                                anchors.fill: parent
                                source: (shellState !== null ? shellState.iconUrl(modelData.data.icon) : "")
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                asynchronous: true
                                sourceSize.width: 32
                                sourceSize.height: 32
                                cache: true
                                visible: status === Image.Ready
                            }

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: "rocket_launch"
                                size: 22
                                color: isSelected ? colors.primary : colors.textMuted
                                visible: !parent.children[0].visible
                            }
                        }

                        // Command item: Command Terminal / Action Icon
                        Item {
                            visible: resultRow.isCommand
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            Layout.alignment: Qt.AlignVCenter

                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                color: isSelected ? colors.primary : colors.surfaceContainer
                                border.width: 1
                                border.color: isSelected ? "transparent" : colors.glassBorderSubtle

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: (modelData.data && modelData.data.icon) ? modelData.data.icon : "terminal"
                                    size: 18
                                    color: isSelected ? colors.onPrimary : colors.primary
                                }
                            }
                        }

                        // Text details
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: resultRow.isWindow
                                    ? ((modelData.data.title && modelData.data.title.trim() !== "") ? modelData.data.title : (modelData.data.appName || "Window"))
                                    : (resultRow.isCommand ? (modelData.data.name || "Command") : (modelData.data.name || "Application"))
                                font.family: theme.fontFamily
                                font.pixelSize: 13
                                font.weight: isSelected ? Font.Bold : Font.DemiBold
                                color: isSelected ? "#FFFFFF" : colors.textOnSurface
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: resultRow.isWindow
                                    ? (modelData.data.appName || "")
                                    : (resultRow.isCommand
                                        ? (modelData.data.description + (modelData.data.aliases && modelData.data.aliases.length > 0 ? (" · >" + modelData.data.aliases[0]) : ""))
                                        : (modelData.data.comment || modelData.data.exec || ""))
                                font.family: theme.fontFamily
                                font.pixelSize: 11
                                color: isSelected ? Qt.alpha("#FFFFFF", 0.75) : colors.textMuted
                                elide: Text.ElideRight
                            }
                        }

                        // Action CTA Pill
                        Rectangle {
                            height: 26
                            width: ctaText.implicitWidth + 16
                            radius: 13
                            color: isSelected ? colors.primaryContainer : Qt.rgba(1, 1, 1, colors.isDarkMode ? 0.06 : 0.08)
                            border.width: isSelected ? 0 : 1
                            border.color: colors.glassBorderSubtle

                            Text {
                                id: ctaText
                                anchors.centerIn: parent
                                text: isSelected
                                    ? (resultRow.isWindow ? "Switch ↵" : (resultRow.isCommand ? "Run ↵" : "Launch ↵"))
                                    : (resultRow.isWindow ? "Window" : (resultRow.isCommand ? "Command" : "App"))
                                font.family: theme.fontFamily
                                font.pixelSize: 11
                                font.weight: isSelected ? Font.Bold : Font.Medium
                                color: isSelected ? colors.onPrimaryContainer : colors.textMuted
                            }
                        }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPositionChanged: root.selectedSearchIndex = index
                        onClicked: {
                            root.selectedSearchIndex = index;
                            root.executeSearchItem();
                        }
                    }
                }
            }

            // Empty state if no results match query
            Column {
                anchors.centerIn: parent
                spacing: theme.spaceMedium
                visible: (root.searchQuery.length > 0 || root.isCommandMode) && root.searchResults.length === 0

                MaterialIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.isCommandMode ? "terminal" : "search_off"
                    size: 40
                    color: colors.textMuted
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.isCommandMode ? "No matching commands" : "No matching windows or applications"
                    font.family: theme.fontFamily
                    font.pixelSize: theme.fontBodyMedium
                    font.weight: Font.DemiBold
                    color: colors.textOnSurface
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.isCommandMode
                        ? "Try >wallpaper, >scheme, >mode, >settings, or >exit"
                        : "Try searching with a different name or keyword"
                    font.family: theme.fontFamily
                    font.pixelSize: theme.fontBodySmall
                    color: colors.textMuted
                }
            }
        }
    }
}
