pragma Singleton

import QtQuick

// AssistantPort — pure-Qt quota/chat/harness model filled by the shell.
// The functions dispatch to the live AssistantService through `dispatcher`; a
// missing dispatch is a reported failure, never a silent no-op.
QtObject {
    id: root

    property var dispatcher: null
    signal operationFailed(string operation, string reason)

    property var messages: []
    property bool isStreaming: false
    property string activeStreamingContent: ""
    property var activeToolProposals: []
    property int messagesRevision: 0
    property var sessions: []
    property string activeSessionId: ""
    property string activeSessionTitle: ""
    property string selectedHarness: ""
    property string selectedProviderId: ""
    property string selectedModelId: ""
    property var availableProviders: []
    property var availableHarnesses: []
    property var discoveredSkills: []
    property var recentCrashes: []
    property var dismissedCrashIds: []
    property int crashesRevision: 0
    property var activeCrashes: []
    property var unnotifiedCrashes: []
    property string daemonBin: ""
    property var pendingToolCall: []
    property bool discardOutput: false
    property var piHarness: []
    property string harnessVersion: ""
    property bool harnessInstalled: false
    property string harnessPath: ""
    property string harnessUpdateState: ""
    property string harnessUpdateTarget: ""
    property string harnessUpdateMessage: ""
    property string harnessUpdateDetail: ""
    property string targetId: ""
    property var callback: []
    property var mermaidCallbacks: []
    property int mermaidReqId: 0
    property string currentReqId: ""

    function dispatch(name, args) {
        if (typeof dispatcher !== "function") {
            root.operationFailed(name, "not supported by this shell");
            return undefined;
        }
        try { return dispatcher(name, args || []); }
        catch (error) { root.operationFailed(name, String(error)); return undefined; }
    }

    function dismissCrash() { return dispatch("dismissCrash", Array.prototype.slice.call(arguments)); }
    function dismissAllCrashes() { return dispatch("dismissAllCrashes", Array.prototype.slice.call(arguments)); }
    function getModelsForProvider() { return dispatch("getModelsForProvider", Array.prototype.slice.call(arguments)); }
    function getProviderDisplayName() { return dispatch("getProviderDisplayName", Array.prototype.slice.call(arguments)); }
    function selectProvider() { return dispatch("selectProvider", Array.prototype.slice.call(arguments)); }
    function selectModel() { return dispatch("selectModel", Array.prototype.slice.call(arguments)); }
    function cancelProc() { return dispatch("cancelProc", Array.prototype.slice.call(arguments)); }
    function runProc() { return dispatch("runProc", Array.prototype.slice.call(arguments)); }
    function runMicCheck() { return dispatch("runMicCheck", Array.prototype.slice.call(arguments)); }
    function loadActiveSession() { return dispatch("loadActiveSession", Array.prototype.slice.call(arguments)); }
    function refreshSessions() { return dispatch("refreshSessions", Array.prototype.slice.call(arguments)); }
    function loadSession() { return dispatch("loadSession", Array.prototype.slice.call(arguments)); }
    function createNewSession() { return dispatch("createNewSession", Array.prototype.slice.call(arguments)); }
    function deleteSession() { return dispatch("deleteSession", Array.prototype.slice.call(arguments)); }
    function persistActiveSession() { return dispatch("persistActiveSession", Array.prototype.slice.call(arguments)); }
    function clearChat() { return dispatch("clearChat", Array.prototype.slice.call(arguments)); }
    function stopStreaming() { return dispatch("stopStreaming", Array.prototype.slice.call(arguments)); }
    function sendMessage() { return dispatch("sendMessage", Array.prototype.slice.call(arguments)); }
    function diagnoseCrash() { return dispatch("diagnoseCrash", Array.prototype.slice.call(arguments)); }
    function approveToolCall() { return dispatch("approveToolCall", Array.prototype.slice.call(arguments)); }
    function denyToolCall() { return dispatch("denyToolCall", Array.prototype.slice.call(arguments)); }
    function refreshStatus() { return dispatch("refreshStatus", Array.prototype.slice.call(arguments)); }
    function describeHarnessUpdate() { return dispatch("describeHarnessUpdate", Array.prototype.slice.call(arguments)); }
    function harnessOutputTail() { return dispatch("harnessOutputTail", Array.prototype.slice.call(arguments)); }
    function updateHarness() { return dispatch("updateHarness", Array.prototype.slice.call(arguments)); }
    function updatePi() { return dispatch("updatePi", Array.prototype.slice.call(arguments)); }
    function updatePiPackages() { return dispatch("updatePiPackages", Array.prototype.slice.call(arguments)); }
    function refreshPiModelCatalogs() { return dispatch("refreshPiModelCatalogs", Array.prototype.slice.call(arguments)); }
    function refreshSkills() { return dispatch("refreshSkills", Array.prototype.slice.call(arguments)); }
    function refreshCrashes() { return dispatch("refreshCrashes", Array.prototype.slice.call(arguments)); }
    function updateAssistantStreamContent() { return dispatch("updateAssistantStreamContent", Array.prototype.slice.call(arguments)); }
    function finalizeAssistantTurn() { return dispatch("finalizeAssistantTurn", Array.prototype.slice.call(arguments)); }
    function copyToClipboard() { return dispatch("copyToClipboard", Array.prototype.slice.call(arguments)); }
    function pasteClipboardImage() { return dispatch("pasteClipboardImage", Array.prototype.slice.call(arguments)); }
    function renderMermaid() { return dispatch("renderMermaid", Array.prototype.slice.call(arguments)); }
}
