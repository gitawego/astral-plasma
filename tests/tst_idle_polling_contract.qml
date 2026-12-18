import QtQuick

// Idle resource contract: event-driven services must not fork subprocesses on
// short periodic timers while the shell is at rest. Each check pins one loop
// replaced after the 2026-12-18 performance audit.
Item {
    id: root
    width: 400
    height: 300

    function readLocalFile(relUrl) {
        const xhr = new XMLHttpRequest();
        const bust = (relUrl.indexOf("?") < 0 ? "?v=" : "&v=") + Date.now() + Math.random();
        xhr.open("GET", Qt.resolvedUrl(relUrl) + bust, false);
        xhr.send();
        return xhr.responseText || "";
    }

    function assert(cond, msg) {
        if (!cond) {
            console.error("FAIL: " + msg);
            Qt.exit(1);
            throw new Error(msg);
        }
    }

    Timer {
        interval: 50
        running: true
        repeat: false
        onTriggered: runTests()
    }

    function runTests() {
        console.log("RUNNING: Idle polling elimination contract");

        const audio = readLocalFile("../modules/Astral/Kernel/services/AudioStreams.qml");
        assert(audio.length > 500, "AudioStreams.qml must be readable");
        assert(audio.indexOf("pactl") >= 0 && audio.indexOf("subscribe") >= 0,
            "AudioStreams must subscribe to PipeWire/Pulse stream events instead of polling");
        assert(!/interval:\s*2000[\s\S]{0,300}streamsProc\.running\s*=\s*true/.test(audio),
            "AudioStreams must not spawn `audio streams` from a 2s timer");

        const clip = readLocalFile("../modules/Astral/Kernel/services/ClipboardService.qml");
        assert(clip.indexOf("--watch") >= 0,
            "ClipboardService must watch Wayland selection changes with wl-paste --watch");
        assert(!/id:\s*autoPollTimer/.test(clip),
            "ClipboardService must not own the old 2s autoPollTimer");

        const ws = readLocalFile("../modules/Astral/Kernel/services/KWinWorkspaces.qml");
        assert(ws.indexOf("\"workspaces\", \"watch\"") >= 0,
            "KWinWorkspaces must use the long-lived `workspaces watch` stream");
        assert(!/interval:\s*6000/.test(ws),
            "KWinWorkspaces must not poll every 6s");

        const power = readLocalFile("../modules/Astral/Kernel/services/PowerService.qml");
        assert(power.indexOf("\"power\", \"watch\"") >= 0,
            "PowerService must use the long-lived `power watch` stream");
        assert(!/interval:\s*10000/.test(power),
            "PowerService must not poll every 10s");

        const updates = readLocalFile("../modules/Astral/Kernel/services/Updates.qml");
        assert(!/interval:\s*120000/.test(updates),
            "Updates must not poll status/changelog every 2 minutes while idle");
        assert(updates.indexOf("settingsVisible") >= 0,
            "Updates must refresh reactively when Settings opens");

        const assistant = readLocalFile("../modules/Astral/Kernel/services/AssistantService.qml");
        assert(!/interval:\s*15000/.test(assistant),
            "AssistantService must not scan crashes every 15s while closed");
        assert(/assistantVisible[\s\S]{0,200}refreshCrashes/.test(assistant),
            "AssistantService must refresh crashes when the assistant opens");

        const system = readLocalFile("../modules/Astral/Kernel/services/SystemService.qml");
        assert(system.indexOf("\"metrics\", \"watch\"") >= 0,
            "SystemService must start one long-lived `metrics watch` stream while monitoring is active");
        assert(system.indexOf("SplitParser") >= 0,
            "SystemService must consume streamed metric lines incrementally");
        assert(!/interval:\s*root\.isPerfTabVisibleInConfig\s*\?\s*1000/.test(system),
            "SystemService must not spawn `metrics` from a 1s timer");

        const inputMethod = readLocalFile("../modules/Astral/Kernel/services/InputMethodService.qml");
        assert(inputMethod.indexOf("function refreshCurrentOnly") >= 0 &&
               /pollTicks\s*%\s*10/.test(inputMethod),
            "InputMethodService must poll only the current method between 30s full refreshes");

        const watchSrc = readLocalFile("../daemon/src/application/watch_events.rs");
        assert(watchSrc.indexOf("if current_windows.is_empty()") >= 0,
            "Wine MPRIS bridge must only attach while a Wine window exists");
        assert(watchSrc.indexOf("cmd.pre_exec") >= 0,
            "watcher's persistent pactl subscribe child must die with its parent");
        assert(watchSrc.indexOf("window_is_wine_media") >= 0 &&
               watchSrc.indexOf("registry.is_wine_media_window") >= 0,
            "lazy Wine MPRIS bridge must detect localized resolved windows through the shared player registry");
        assert(watchSrc.indexOf("attach_failures <= 8") >= 0,
            "Wine MPRIS attach must retry quickly across a watcher reload bus-name handover");

        const shell = readLocalFile("../shell.qml");
        assert(/Loader\s*\{\s*id:\s*settingsLoader[\s\S]{0,120}active:\s*Config\.settingsVisible/.test(shell),
            "SettingsWindow must be lazy-loaded while hidden and unloaded when closed");
        assert(/Loader\s*\{\s*id:\s*downloadsLoader[\s\S]{0,120}active:\s*Config\.downloadsWindowVisible/.test(shell),
            "DownloadsWindow must be lazy-loaded while hidden and unloaded when closed");
        assert(/Loader\s*\{\s*id:\s*assistantLoader[\s\S]{0,120}active:\s*Config\.assistantVisible/.test(shell),
            "AssistantWindow must be lazy-loaded while hidden and unloaded when closed");
        assert(shell.indexOf("withAssistantItem") < 0,
            "IpcHandler must not expose a function-typed helper to IPC introspection");

        const mpris = readLocalFile("../modules/Astral/Kernel/services/MprisMedia.qml");
        assert(!/id:\s*playerWatcher\s*\n\s*interval:\s*1000/.test(mpris),
            "MprisMedia must not poll the player list every 1s");
        assert(!/interval:\s*5000[\s\S]{0,240}updateWinePlaybackStatus/.test(mpris),
            "MprisMedia must sync the Wine bridge on state changes, not a 5s timer");

        console.log("PASS: Idle polling elimination contract");
        Qt.exit(0);
    }
}
