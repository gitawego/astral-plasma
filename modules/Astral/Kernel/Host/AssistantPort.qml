pragma Singleton

import QtQuick

// AssistantPort — pure-Qt quota/chat/voice/harness model filled by the shell.
// The functions dispatch to the live AssistantService through `dispatcher`; a
// missing dispatch is a reported failure, never a silent no-op.
QtObject {
    id: root

    property var dispatcher: null
    signal operationFailed(string operation, string reason)
    signal voiceSentencePolished(string original, string corrected)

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
    property string voiceState: ""
    property real voiceLevel: 0
    property int voiceElapsedMs: 0
    property string voiceLanguage: ""
    property string voicePartialText: ""
    property string voiceCommittedText: ""
    property var voiceLastPolished: []
    property string voiceTranscript: ""
    property string voiceEmptyNotice: ""
    property bool voiceSpeechDetected: false
    property string voiceDetectedLanguage: ""
    property real voiceLanguageConfidence: 0
    property bool voiceContinuousActive: false
    property int voiceConsecutiveEmpty: 0
    property string voiceLanguageOverride: ""
    property real voiceModelInstallProgress: 0
    property bool voiceModelInstalling: false
    property real voiceVadInstallProgress: 0
    property bool voiceVadInstalling: false
    property var voiceMicCheckResult: []
    property bool voiceMicChecking: false
    property string voiceSetupMessage: ""
    property string voiceWarning: ""
    property var voiceStatus: []
    property bool voiceAwaitingStart: false
    property string voiceDismissedGap: ""
    property bool isVoiceRecording: false
    property bool isVoiceBusy: false
    property bool voiceEnabled: false
    property bool voiceReady: false
    property bool voiceMicUsable: false
    property var activeCrashes: []
    property var unnotifiedCrashes: []
    property string daemonBin: ""
    property bool voiceSetupDismissed: false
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
    function describeVoiceGap() { return dispatch("describeVoiceGap", Array.prototype.slice.call(arguments)); }
    function dismissVoiceSetupNotice() { return dispatch("dismissVoiceSetupNotice", Array.prototype.slice.call(arguments)); }
    function showVoiceSetupNotice() { return dispatch("showVoiceSetupNotice", Array.prototype.slice.call(arguments)); }
    function toggleVoiceInput() { return dispatch("toggleVoiceInput", Array.prototype.slice.call(arguments)); }
    function cancelProc() { return dispatch("cancelProc", Array.prototype.slice.call(arguments)); }
    function runProc() { return dispatch("runProc", Array.prototype.slice.call(arguments)); }
    function refreshVoiceStatus() { return dispatch("refreshVoiceStatus", Array.prototype.slice.call(arguments)); }
    function installVoiceModel() { return dispatch("installVoiceModel", Array.prototype.slice.call(arguments)); }
    function removeVoiceModel() { return dispatch("removeVoiceModel", Array.prototype.slice.call(arguments)); }
    function installVoiceVadModel() { return dispatch("installVoiceVadModel", Array.prototype.slice.call(arguments)); }
    function runMicCheck() { return dispatch("runMicCheck", Array.prototype.slice.call(arguments)); }
    function startVoiceInput() { return dispatch("startVoiceInput", Array.prototype.slice.call(arguments)); }
    function stopVoiceInput() { return dispatch("stopVoiceInput", Array.prototype.slice.call(arguments)); }
    function setVoiceLanguageOverride() { return dispatch("setVoiceLanguageOverride", Array.prototype.slice.call(arguments)); }
    function clearVoiceLanguageOverride() { return dispatch("clearVoiceLanguageOverride", Array.prototype.slice.call(arguments)); }
    function dismissVoiceEmptyNotice() { return dispatch("dismissVoiceEmptyNotice", Array.prototype.slice.call(arguments)); }
    function cancelVoiceInput() { return dispatch("cancelVoiceInput", Array.prototype.slice.call(arguments)); }
    function appendVoiceTranscript() { return dispatch("appendVoiceTranscript", Array.prototype.slice.call(arguments)); }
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
    function reportVoiceCrash() { return dispatch("reportVoiceCrash", Array.prototype.slice.call(arguments)); }
    function updateAssistantStreamContent() { return dispatch("updateAssistantStreamContent", Array.prototype.slice.call(arguments)); }
    function finalizeAssistantTurn() { return dispatch("finalizeAssistantTurn", Array.prototype.slice.call(arguments)); }
    function copyToClipboard() { return dispatch("copyToClipboard", Array.prototype.slice.call(arguments)); }
    function pasteClipboardImage() { return dispatch("pasteClipboardImage", Array.prototype.slice.call(arguments)); }
    function renderMermaid() { return dispatch("renderMermaid", Array.prototype.slice.call(arguments)); }
}
