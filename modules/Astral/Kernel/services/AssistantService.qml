pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../config"
import "PiUpdateMessage.js" as PiUpdateMessage
import "."

Singleton {
    id: root

    property var messages: [
        {
            "id": "welcome",
            "role": "assistant",
            "content": "Hello! I am your **Astral Plasma System Copilot**. I can help you inspect system logs, monitor and kill runaway processes, fix audio/display glitches, and optimize packages.\n\nType a question or pick a diagnostic action below to start.",
            "tool_calls": [],
            "isStreaming": false,
            "timestamp": Date.now()
        }
    ]

    property bool isStreaming: false
    onIsStreamingChanged: {
        if (typeof AiActivityService !== "undefined") {
            if (isStreaming) {
                AiActivityService.applyActivity({
                    agent: selectedHarness || "astral-copilot",
                    model: selectedModelId || "mimo-v2.6-flash",
                    display_name: selectedModelId || "Astral Copilot",
                    is_active: true,
                    intensity: 1.0,
                    rate: 1.0,
                    tokens: 1.0
                });
            } else {
                AiActivityService.applyActivity({
                    agent: selectedHarness || "astral-copilot",
                    model: selectedModelId || "mimo-v2.6-flash",
                    display_name: selectedModelId || "Astral Copilot",
                    is_active: false,
                    intensity: 0.0,
                    rate: 0.0,
                    tokens: 0.0
                });
            }
        }
    }
    property string activeStreamingContent: ""
    property var activeToolProposals: []
    property int messagesRevision: 0
    property var sessions: []
    property string activeSessionId: ""
    property string activeSessionTitle: "New Chat"
    property string selectedHarness: (typeof Config !== "undefined" && Config.assistantHarness) ? Config.assistantHarness : "pi"
    property string selectedProviderId: (typeof Config !== "undefined" && Config.assistantDefaultProvider) ? Config.assistantDefaultProvider : "opencode-go"
    property string selectedModelId: (typeof Config !== "undefined" && Config.assistantDefaultModel) ? Config.assistantDefaultModel : "mimo-v2.6-flash"
    property var availableProviders: [
        { "id": "opencode-go", "name": "OpenCode Go", "models": ["mimo-v2.6-flash", "mimo-v2.6-pro", "deepseek-v4-flash", "qwen3.8-flash"] },
        { "id": "gemini", "name": "Google Gemini", "models": ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"] },
        { "id": "claude", "name": "Anthropic Claude", "models": ["claude-3-7-sonnet", "claude-3-5-sonnet", "claude-3-5-haiku"] },
        { "id": "deepseek", "name": "DeepSeek", "models": ["deepseek-chat", "deepseek-reasoner"] },
        { "id": "openai", "name": "OpenAI", "models": ["gpt-4o", "gpt-4o-mini", "o3-mini"] },
        { "id": "minimax-cn", "name": "MiniMax CN", "models": ["MiniMax-M2.7", "MiniMax-M3"] },
        { "id": "ollama", "name": "Local Ollama", "models": ["llama3.2", "mistral", "deepseek-r1"] }
    ]
    // Fallback shown until the daemon reports: the harness version is *probed*
    // there (`pi --version`), so this list must never carry one - a hardcoded
    // version lies about the user's installation the moment pi is upgraded.
    property var availableHarnesses: [
        { "id": "pi", "name": "Pi Agent", "is_available": true, "version": "", "is_default": true },
        { "id": "hermes", "name": "Hermes Agent", "is_available": false, "version": null, "is_default": false }
    ]
    property var discoveredSkills: []
    property var recentCrashes: []
    property var dismissedCrashIds: []
    property int crashesRevision: 0

    readonly property var activeCrashes: {
        let rev = crashesRevision;
        if (!recentCrashes || !Array.isArray(recentCrashes)) return [];
        let dismissed = dismissedCrashIds || [];
        let filtered = recentCrashes.filter(function(c) {
            return c && c.id && dismissed.indexOf(c.id) === -1;
        });

        let deduped = [];
        let seen = {};
        for (let i = 0; i < filtered.length; i++) {
            let c = filtered[i];
            let key = (c.process_name && c.process_name !== "system") ? c.process_name : (c.summary || c.id);
            if (seen[key] !== undefined) {
                let existing = deduped[seen[key]];
                existing.count = (existing.count || 1) + (c.count || 1);
                continue;
            }
            let copy = Object.assign({}, c);
            if (!copy.count) copy.count = 1;
            seen[key] = deduped.length;
            deduped.push(copy);
        }
        return deduped;
    }

    function dismissCrash(crashId) {
        if (!crashId) return;
        let list = (dismissedCrashIds || []).slice();
        if (list.indexOf(crashId) === -1) {
            list.push(crashId);
        }
        // Also dismiss all other crashes with the same process_name
        let targetProcess = "";
        for (let i = 0; i < recentCrashes.length; i++) {
            if (recentCrashes[i] && recentCrashes[i].id === crashId) {
                targetProcess = recentCrashes[i].process_name;
                break;
            }
        }
        if (targetProcess && targetProcess !== "system") {
            for (let i = 0; i < recentCrashes.length; i++) {
                let c = recentCrashes[i];
                if (c && c.id && c.process_name === targetProcess) {
                    if (list.indexOf(c.id) === -1) {
                        list.push(c.id);
                    }
                }
            }
        }
        dismissedCrashIds = list;
        crashesRevision++;
    }

    function dismissAllCrashes() {
        if (!recentCrashes || recentCrashes.length === 0) return;
        let list = (dismissedCrashIds || []).slice();
        for (let i = 0; i < recentCrashes.length; i++) {
            let id = recentCrashes[i].id;
            if (id && list.indexOf(id) === -1) {
                list.push(id);
            }
        }
        dismissedCrashIds = list;
        crashesRevision++;
    }

    property var unnotifiedCrashes: []

    function getModelsForProvider(providerId) {
        if (!providerId) return [];
        for (let i = 0; i < availableProviders.length; i++) {
            if (availableProviders[i].id === providerId) {
                return availableProviders[i].models || [];
            }
        }
        return [];
    }

    function getProviderDisplayName(providerId) {
        if (!providerId) return "Default Provider";
        for (let i = 0; i < availableProviders.length; i++) {
            if (availableProviders[i].id === providerId) {
                return availableProviders[i].name || providerId;
            }
        }
        return providerId.toUpperCase();
    }

    function selectProvider(providerId) {
        if (!providerId) return;
        selectedProviderId = providerId;
        if (typeof Config !== "undefined") {
            Config.assistantDefaultProvider = providerId;
        }
        let models = getModelsForProvider(providerId);
        if (models.length > 0) {
            // Keep current model if valid for this provider, else switch to first
            if (models.indexOf(selectedModelId) === -1) {
                selectModel(models[0]);
            } else {
                selectModel(selectedModelId);
            }
        }
    }

    function selectModel(modelId) {
        if (!modelId) return;
        selectedModelId = modelId;
        if (typeof Config !== "undefined") {
            Config.assistantDefaultModel = modelId;
        }
        if (selectedProviderId) {
            runProc(setModelProc, [daemonBin, "assistant", "set-model", selectedProviderId, modelId]);
        }
    }

    /// One authority for the layout (`Paths`), so a move cannot leave a service
    /// pointing at a directory that no longer exists (spec C.12).
    readonly property string daemonBin: Paths.daemonBin

    Component.onCompleted: {
        refreshStatus();
        refreshSkills();
        refreshCrashes();
        loadActiveSession();
        refreshSessions();
    }

    /**
     * Cancels a probe without discarding the next one: `discardOutput` makes
     * the superseded run's late output be dropped, and `running` is tested
     * because cancelling without restarting leaves it false while restarting
     * re-arms it immediately -- only `running` catches the superseded case.
     */
    function cancelProc(proc) {
        if (proc.running) {
            proc.discardOutput = true;
            proc.running = false;
        }
    }

    /** Arms a probe: its output is meaningful again from here on. */
    function runProc(proc, command) {
        proc.discardOutput = false;
        proc.command = command;
        proc.running = true;
    }

    function loadActiveSession() {
        cancelProc(activeSessionProc);
        runProc(activeSessionProc, [daemonBin, "assistant", "active-session"]);
    }

    function refreshSessions() {
        cancelProc(loadSessionsProc);
        runProc(loadSessionsProc, [daemonBin, "assistant", "sessions"]);
    }

    function loadSession(id) {
        if (!id) return;
        // Idempotent per id. At startup the active-session probe and the
        // sessions list independently decide to load the same session, and they
        // share one process slot: the second call supersedes the first mid-flight,
        // the superseded stream is dropped, and the run that replaces it can
        // finish with no output at all -- so the chat history silently failed to
        // load. Re-requesting the session already being fetched is a no-op.
        if (getSessionProc.running && getSessionProc.targetId === id) return;
        cancelProc(getSessionProc);
        getSessionProc.targetId = id;
        runProc(getSessionProc, [daemonBin, "assistant", "get-session", id]);
    }

    function createNewSession() {
        if (isStreaming) {
            stopStreaming();
        }
        let newId = "session_" + Date.now();
        activeSessionId = newId;
        activeSessionTitle = "New Chat";
        messages = [
            {
                "id": "welcome_" + Date.now(),
                "role": "assistant",
                "content": "Hello! I am your **Astral Plasma System Copilot**. I can help you inspect system logs, monitor and kill runaway processes, fix audio/display glitches, and optimize packages.\n\nType a question or pick a diagnostic action below to start.",
                "tool_calls": [],
                "images": [],
                "files": [],
                "isStreaming": false,
                "timestamp": Date.now()
            }
        ];
        messagesRevision++;
        persistActiveSession();
    }

    function deleteSession(id) {
        if (!id) return;
        cancelProc(deleteSessionProc);
        runProc(deleteSessionProc, [daemonBin, "assistant", "delete-session", id]);

        let filtered = sessions.filter(function(s) { return s.id !== id; });
        sessions = filtered;

        if (activeSessionId === id) {
            if (sessions.length > 0) {
                loadSession(sessions[0].id);
            } else {
                createNewSession();
            }
        }
    }

    function persistActiveSession() {
        if (!activeSessionId) {
            activeSessionId = "session_" + Date.now();
        }

        // Derive title from first user prompt if still default
        let derivedTitle = activeSessionTitle;
        if (!derivedTitle || derivedTitle === "New Chat" || derivedTitle.trim().length === 0) {
            for (let i = 0; i < messages.length; i++) {
                if (messages[i].role === "user" && messages[i].content) {
                    let firstLine = messages[i].content.trim().split("\n")[0];
                    if (firstLine.length > 36) {
                        derivedTitle = firstLine.substring(0, 36) + "...";
                    } else {
                        derivedTitle = firstLine;
                    }
                    activeSessionTitle = derivedTitle;
                    break;
                }
            }
        }

        let sessionObj = {
            "id": activeSessionId,
            "title": derivedTitle || "New Chat",
            "created_at": Date.now(),
            "updated_at": Date.now(),
            "provider": selectedProviderId,
            "model": selectedModelId,
            "harness": selectedHarness,
            "messages": messages
        };

        let jsonPayload = JSON.stringify(sessionObj);
        cancelProc(saveSessionProc);
        runProc(saveSessionProc, [daemonBin, "assistant", "save-session", jsonPayload]);
    }

    function clearChat() {
        if (isStreaming) {
            stopStreaming();
        }
        messages = [
            {
                "id": "welcome_" + Date.now(),
                "role": "assistant",
                "content": "Chat cleared. What can I help you inspect or configure?",
                "tool_calls": [],
                "images": [],
                "files": [],
                "isStreaming": false,
                "timestamp": Date.now()
            }
        ];
        messagesRevision++;
        persistActiveSession();
    }

    function stopStreaming() {
        streamWatchdog.stop();
        cancelProc(streamProc);
        finalizeAssistantTurn();
    }

    function sendMessage(promptText, attachedImages) {
        if (!promptText || promptText.trim().length === 0) return;

        // If a previous stream is still marked active, safely preempt it
        if (isStreaming) {
            stopStreaming();
        }

        let trimmed = promptText.trim();
        let imagesList = (attachedImages && attachedImages.length > 0) ? attachedImages.slice() : [];

        let userMsg = {
            "id": "user_" + Date.now(),
            "role": "user",
            "content": trimmed,
            "images": imagesList,
            "tool_calls": [],
            "isStreaming": false,
            "timestamp": Date.now()
        };

        let currentList = messages.slice();
        currentList.push(userMsg);

        // Add assistant placeholder
        let assistantMsgId = "asst_" + Date.now();
        let assistantMsg = {
            "id": assistantMsgId,
            "role": "assistant",
            "content": "",
            "tool_calls": [],
            "isStreaming": true,
            "timestamp": Date.now()
        };
        currentList.push(assistantMsg);
        messages = currentList;
        messagesRevision++;
        persistActiveSession();

        isStreaming = true;
        activeStreamingContent = "";
        activeToolProposals = [];
        streamWatchdog.restart();

        // If images attached, pass @<path> for multimodal processing by Pi
        let effectivePrompt = trimmed;
        for (let i = 0; i < imagesList.length; i++) {
            let imgP = String(imagesList[i]).startsWith("file://") ? String(imagesList[i]).substring(7) : String(imagesList[i]);
            if (!effectivePrompt.includes("@" + imgP)) {
                effectivePrompt += " @" + imgP;
            }
        }

        // Build CLI args
        let args = ["assistant", "chat", "--prompt", effectivePrompt];
        if (selectedHarness) {
            args.push("--harness");
            args.push(selectedHarness);
        }
        if (selectedProviderId) {
            args.push("--provider");
            args.push(selectedProviderId);
        }
        if (selectedModelId) {
            args.push("--model");
            args.push(selectedModelId);
        }

        runProc(streamProc, [daemonBin].concat(args));
    }

    function diagnoseCrash(crashItem) {
        if (!crashItem) return;
        Config.openAssistant();
        let prompt = "Diagnose this crash: Application '" + crashItem.process_name +
                     "' terminated with signal " + (crashItem.signal || "unknown") +
                     ". Recent log: " + (crashItem.summary || crashItem.log_snippet || "");
        if (crashItem.id) {
            dismissCrash(crashItem.id);
        }
        sendMessage(prompt);
    }

    function approveToolCall(toolCall) {
        if (!toolCall || !toolCall.command) return;

        // Remove from active proposals
        let filtered = activeToolProposals.filter(function(tc) { return tc.id !== toolCall.id; });
        activeToolProposals = filtered;

        // Execute command via daemon
        let execArgs = [daemonBin, "assistant", "exec", toolCall.command];
        if (toolCall.requires_sudo) {
            execArgs.push("--sudo");
        }

        pendingToolCall = toolCall;
        runProc(toolExecProc, execArgs);
    }

    property var pendingToolCall: null

    Process {
        id: toolExecProc
        property bool discardOutput: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let res = JSON.parse(this.text.trim());
                    let cmd = root.pendingToolCall ? root.pendingToolCall.command : "command";
                    let outputText = "Command executed (`" + cmd + "`):\n```\n" + (res.stdout || res.stderr || "No output") + "\n```";
                    let currentList = root.messages.slice();
                    currentList.push({
                        "id": "tool_" + Date.now(),
                        "role": "tool",
                        "content": outputText,
                        "tool_calls": [],
                        "isStreaming": false,
                        "timestamp": Date.now()
                    });
                    root.messages = currentList;
                } catch (e) {
                    console.warn("[AssistantService] Failed to parse exec output:", e);
                }
            }
        }
    }

    function denyToolCall(toolCall) {
        if (!toolCall) return;
        let filtered = activeToolProposals.filter(function(tc) { return tc.id !== toolCall.id; });
        activeToolProposals = filtered;

        let currentList = messages.slice();
        currentList.push({
            "id": "denied_" + Date.now(),
            "role": "system",
            "content": "Execution of `" + toolCall.command + "` was denied by user.",
            "tool_calls": [],
            "isStreaming": false,
            "timestamp": Date.now()
        });
        messages = currentList;
    }

    function refreshStatus() {
        runProc(statusProc, [daemonBin, "assistant", "status"]);
    }

    // -----------------------------------------------------------------------
    // Harness updates (Settings -> AI -> Pi Harness)
    //
    // The Copilot runs on the user's own pi installation, so "update it" is the
    // same `pi update` their terminal would run - run by the daemon, reported
    // back as a version before/after plus pi's own output. The shell never
    // installs a fixed version: it reports what happened.
    // -----------------------------------------------------------------------

    /** The `pi` harness entry as the daemon reports it. */
    readonly property var piHarness: {
        const list = root.availableHarnesses;
        if (!list || !Array.isArray(list)) return null;
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].id === "pi") return list[i];
        }
        return null;
    }
    /** Installed harness version ("1.0.0"), empty until the daemon reports. */
    readonly property string harnessVersion: (root.piHarness && root.piHarness.version)
        ? String(root.piHarness.version) : ""
    readonly property bool harnessInstalled: root.piHarness ? Boolean(root.piHarness.is_available) : false
    readonly property string harnessPath: (root.piHarness && root.piHarness.path)
        ? String(root.piHarness.path) : ""

    /** "idle" | "running" | "done" | "failed" */
    property string harnessUpdateState: "idle"
    /** "pi" | "extensions" | "models" - which update the message describes. */
    property string harnessUpdateTarget: ""
    property string harnessUpdateMessage: ""
    /** pi's own output, shown as the detail line. */
    property string harnessUpdateDetail: ""

    /** Human line for one update report (see services/PiUpdateMessage.js). */
    function describeHarnessUpdate(report) {
        return PiUpdateMessage.describe(report);
    }

    /** Last non-empty line of pi's output, for the detail under the message. */
    function harnessOutputTail(output) {
        return PiUpdateMessage.tail(output);
    }

    /** Update the harness, its packages, or its model catalogs. */
    function updateHarness(target) {
        if (harnessUpdateProc.running) return;
        const which = target || "pi";
        const argv = [daemonBin, "assistant", "update-pi"];
        if (which === "extensions") argv.push("--extensions");
        else if (which === "models") argv.push("--models");
        root.harnessUpdateTarget = which;
        root.harnessUpdateState = "running";
        root.harnessUpdateMessage = "";
        root.harnessUpdateDetail = "";
        runProc(harnessUpdateProc, argv);
    }

    /** Convenience wrappers for the three buttons. */
    function updatePi() { updateHarness("pi"); }
    function updatePiPackages() { updateHarness("extensions"); }
    function refreshPiModelCatalogs() { updateHarness("models"); }

    Process {
        id: harnessUpdateProc
        property bool discardOutput: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.discardOutput) return;
                const text = this.text.trim();
                if (text.length === 0) return;
                try {
                    const report = JSON.parse(text);
                    root.harnessUpdateState = "done";
                    root.harnessUpdateMessage = root.describeHarnessUpdate(report);
                    root.harnessUpdateDetail = root.harnessOutputTail(report.output);
                    // The version the daemon probed after the update is the truth
                    // from here on.
                    refreshStatus();
                } catch (e) {
                    root.harnessUpdateState = "failed";
                    root.harnessUpdateMessage = text;
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const err = this.text.trim();
                if (err && root.harnessUpdateState === "running") {
                    root.harnessUpdateState = "failed";
                    root.harnessUpdateMessage = err;
                    root.harnessUpdateDetail = "";
                }
            }
        }
    }

    function refreshSkills() {
        runProc(skillsProc, [daemonBin, "assistant", "skills"]);
    }

    function refreshCrashes() {
        runProc(crashesProc, [daemonBin, "assistant", "crashes", "5"]);
    }

    Process {
        id: setModelProc
        property bool discardOutput: false
    }

    Process {
        id: statusProc
        property bool discardOutput: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let obj = JSON.parse(this.text.trim());
                    if (obj.harnesses) {
                        root.availableHarnesses = obj.harnesses;
                    }
                    if (obj.providers && Array.isArray(obj.providers) && obj.providers.length > 0) {
                        root.availableProviders = obj.providers;
                    }
                    if (obj.default_provider && (!Config.assistantDefaultProvider || root.selectedProviderId === "gemini")) {
                        root.selectedProviderId = obj.default_provider;
                    }
                    if (obj.default_model && (!Config.assistantDefaultModel || root.selectedModelId === "gemini-2.5-flash")) {
                        root.selectedModelId = obj.default_model;
                    }
                } catch (e) {
                    console.warn("[AssistantService] Failed to parse status:", e);
                }
            }
        }
    }

    Process {
        id: skillsProc
        property bool discardOutput: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let list = JSON.parse(this.text.trim());
                    if (Array.isArray(list)) {
                        root.discoveredSkills = list;
                    }
                } catch (e) {
                    console.warn("[AssistantService] Failed to parse skills:", e);
                }
            }
        }
    }

    Process {
        id: crashesProc
        property bool discardOutput: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let list = JSON.parse(this.text.trim());
                    if (Array.isArray(list)) {
                        root.recentCrashes = list;
                        root.crashesRevision++;
                    }
                } catch (e) {
                    console.warn("[AssistantService] Failed to parse crashes:", e);
                }
            }
        }
    }

    Process {
        id: activeSessionProc
        property bool discardOutput: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (activeSessionProc.discardOutput || activeSessionProc.running) return;
                try {
                    let obj = JSON.parse(this.text.trim());
                    if (obj && obj.active_session_id) {
                        root.loadSession(obj.active_session_id);
                    } else {
                        root.refreshSessions();
                    }
                } catch (e) {
                    console.warn("[AssistantService] Failed to parse active session:", e);
                }
            }
        }
    }

    Process {
        id: loadSessionsProc
        property bool discardOutput: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (loadSessionsProc.discardOutput || loadSessionsProc.running) return;
                try {
                    let list = JSON.parse(this.text.trim());
                    if (Array.isArray(list)) {
                        root.sessions = list;
                        if (!root.activeSessionId && list.length > 0) {
                            root.loadSession(list[0].id);
                        }
                    }
                } catch (e) {
                    console.warn("[AssistantService] Failed to parse sessions list:", e);
                }
            }
        }
    }

    Process {
        id: getSessionProc
        property bool discardOutput: false
        property string targetId: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (getSessionProc.discardOutput || getSessionProc.running) return;
                try {
                    let session = JSON.parse(this.text.trim());
                    if (session && session.id) {
                        root.activeSessionId = session.id;
                        root.activeSessionTitle = session.title || "Chat";
                        if (session.messages && Array.isArray(session.messages)) {
                            root.messages = session.messages;
                            root.messagesRevision++;
                        }
                        if (session.provider) {
                            root.selectedProviderId = session.provider;
                        }
                        if (session.model) {
                            root.selectedModelId = session.model;
                        }
                        root.refreshSessions();
                    }
                } catch (e) {
                    console.warn("[AssistantService] Failed to load session content:", e);
                }
            }
        }
    }

    Process {
        id: saveSessionProc
        property bool discardOutput: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (saveSessionProc.discardOutput || saveSessionProc.running) return;
                root.refreshSessions();
            }
        }
    }

    Process {
        id: deleteSessionProc
        property bool discardOutput: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (deleteSessionProc.discardOutput || deleteSessionProc.running) return;
                root.refreshSessions();
            }
        }
    }

    Process {
        id: streamProc
        property bool discardOutput: false

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: chunk => {
                if (streamProc.discardOutput) return;   // cancelled: output is truncated
                streamWatchdog.restart();                // any event proves the stream is alive
                let line = chunk.trim();
                if (!line) return;
                try {
                    let ev = JSON.parse(line);
                    if (ev.type === "TextChunk") {
                        root.activeStreamingContent += ev.payload;
                        root.updateAssistantStreamContent(root.activeStreamingContent);
                    } else if (ev.type === "ToolProposal") {
                        let props = root.activeToolProposals.slice();
                        props.push(ev.payload);
                        root.activeToolProposals = props;
                    } else if (ev.type === "TurnCompleted") {
                        root.finalizeAssistantTurn();
                    } else if (ev.type === "Error") {
                        root.activeStreamingContent += "\n\n⚠️ Error: " + ev.payload;
                        root.updateAssistantStreamContent(root.activeStreamingContent);
                        root.finalizeAssistantTurn();
                    }
                } catch (e) {
                    // Raw string fallback
                    root.activeStreamingContent += line + "\n";
                    root.updateAssistantStreamContent(root.activeStreamingContent);
                }
            }
        }

        stderr: SplitParser {
            splitMarker: "\n"
            onRead: chunk => {
                let line = chunk.trim();
                if (!line) return;
                console.warn("[AssistantService stream stderr]:", line);
                if (!root.activeStreamingContent) {
                    root.activeStreamingContent = "⚠️ " + line;
                    root.updateAssistantStreamContent(root.activeStreamingContent);
                }
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (root.isStreaming) {
                if (!root.activeStreamingContent) {
                    root.activeStreamingContent = "⚠️ Assistant exited (code " + exitCode + ").";
                }
                root.finalizeAssistantTurn();
            }
        }
    }

    // Idle timeout, not a wall-clock budget. An agent turn legitimately runs
    // many tool calls over minutes; what signals a dead stream is silence.
    // Every event from the stream re-arms this timer. The interval must
    // outlast one slow silent tool run (the harness reports a tool when it
    // starts, not while it runs).
    Timer {
        id: streamWatchdog
        interval: 180000 // 180s without any stream event
        repeat: false
        onTriggered: {
            if (root.isStreaming) {
                console.warn("[AssistantService] Stream silent for 180s. Forcing finalize.");
                cancelProc(streamProc);
                const notice = "⚠️ Request timed out: no response for 3 minutes. Check your network connection or model settings.";
                root.activeStreamingContent = root.activeStreamingContent
                    ? root.activeStreamingContent + "\n\n" + notice
                    : notice;
                root.updateAssistantStreamContent(root.activeStreamingContent);
                root.finalizeAssistantTurn();
            }
        }
    }

    function updateAssistantStreamContent(text) {
        if (messages.length === 0) return;
        let lastIdx = messages.length - 1;
        if (messages[lastIdx].role === "assistant") {
            let updated = Object.assign({}, messages[lastIdx], {
                "content": text,
                "tool_calls": activeToolProposals
            });
            let copy = messages.slice();
            copy[lastIdx] = updated;
            messages = copy;
            messagesRevision++;
        }
    }

    function finalizeAssistantTurn() {
        streamWatchdog.stop();
        root.isStreaming = false;
        if (messages.length === 0) return;
        let lastIdx = messages.length - 1;
        if (messages[lastIdx].role === "assistant") {
            let updated = Object.assign({}, messages[lastIdx], {
                "content": root.activeStreamingContent || "No response received.",
                "tool_calls": activeToolProposals,
                "isStreaming": false
            });
            let copy = messages.slice();
            copy[lastIdx] = updated;
            messages = copy;
            messagesRevision++;
            persistActiveSession();
        }
    }

    // Clipboard & Mermaid Rendering
    function copyToClipboard(text) {
        if (!text) return;
        runProc(copyClipProc, ["wl-copy", text]);
    }

    Process {
        id: copyClipProc
        property bool discardOutput: false
    }

    function pasteClipboardImage(callback) {
        clipProc.callback = callback;
        runProc(clipProc, ["sh", "-c", "if wl-paste -l 2>/dev/null | grep -q 'image/'; then out=\"/tmp/astral_clip_$(date +%s%N).png\"; wl-paste --type image/png > \"$out\" && echo \"$out\"; fi"]);
    }

    Process {
        id: clipProc
        property bool discardOutput: false
        property var callback: null
        stdout: StdioCollector {
            onDataChanged: {
                const p = data.trim();
                if (p.length > 0 && typeof clipProc.callback === "function") {
                    clipProc.callback(p);
                    clipProc.callback = null;
                }
            }
        }
    }

    property var mermaidCallbacks: ({})
    property int mermaidReqId: 0

    function renderMermaid(code, callback) {
        if (!code) return;
        const reqId = "req_" + (++mermaidReqId);
        mermaidCallbacks[reqId] = callback;

        const script = Qt.resolvedUrl("../../../../scripts/render_mermaid.mjs").toString().replace("file://", "");
        mermaidRenderProc.currentReqId = reqId;
        runProc(mermaidRenderProc, ["node", script, code.trim()]);
    }

    Process {
        id: mermaidRenderProc
        property bool discardOutput: false
        property string currentReqId: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const reqId = mermaidRenderProc.currentReqId;
                const cb = root.mermaidCallbacks[reqId];
                if (typeof cb === "function") {
                    try {
                        const raw = String(this.text || "").trim();
                        const parsed = JSON.parse(raw);
                        cb(parsed);
                    } catch (e) {
                        cb({ success: false, error: "JSON parse error: " + e });
                    }
                    delete root.mermaidCallbacks[reqId];
                }
            }
        }
    }

    // Crash records only matter when the Copilot surface is actually open;
    // refreshing there avoids a daemon spawn every 15s for a closed panel.
    Connections {
        target: (typeof Config !== "undefined") ? Config : null
        ignoreUnknownSignals: true
        function onAssistantVisibleChanged() {
            if (Config.assistantVisible) root.refreshCrashes();
        }
    }
}
