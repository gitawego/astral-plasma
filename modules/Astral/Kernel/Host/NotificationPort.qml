pragma Singleton

import QtQuick

// NotificationPort — the notification centre model/actions a surface may use.
// Filled by the shell from NotificationService (which owns the server).
QtObject {
    id: root

    property var dispatcher: null
    signal operationFailed(string operation, string reason)

    property string currentSummary: ""
    property string currentBody: ""
    property string currentAppName: ""
    property string currentIcon: ""
    property string currentImage: ""
    property string currentTime: ""
    property bool hasNotification: false
    property var currentNotification: []
    property var currentActions: []
    property var defaultAction: []
    property int timeoutMs: 0
    property var history: []
    property int unreadCount: 0
    property string daemonBin: ""
    property string storageQuery: ""
    property bool storageConfirmed: false
    property string crashPromptBuffer: ""
    property string pendingApp: ""

    function dispatch(name, args) {
        if (typeof dispatcher !== "function") {
            root.operationFailed(name, "not supported by this shell");
            return undefined;
        }
        try { return dispatcher(name, args || []); }
        catch (error) { root.operationFailed(name, String(error)); return undefined; }
    }

    function markAllRead() { return dispatch("markAllRead", Array.prototype.slice.call(arguments)); }
    function clearHistory() { return dispatch("clearHistory", Array.prototype.slice.call(arguments)); }
    function removeHistoryItem() { return dispatch("removeHistoryItem", Array.prototype.slice.call(arguments)); }
    function resolveStorageActions() { return dispatch("resolveStorageActions", Array.prototype.slice.call(arguments)); }
    function applyStorageMatch() { return dispatch("applyStorageMatch", Array.prototype.slice.call(arguments)); }
    function runDeviceAction() { return dispatch("runDeviceAction", Array.prototype.slice.call(arguments)); }
    function diagnoseCrashWithAgent() { return dispatch("diagnoseCrashWithAgent", Array.prototype.slice.call(arguments)); }
    function isCrashNotification() { return dispatch("isCrashNotification", Array.prototype.slice.call(arguments)); }
    function isDeviceNotification() { return dispatch("isDeviceNotification", Array.prototype.slice.call(arguments)); }
    function showNotification() { return dispatch("showNotification", Array.prototype.slice.call(arguments)); }
    function show() { return dispatch("show", Array.prototype.slice.call(arguments)); }
    function invokeAction() { return dispatch("invokeAction", Array.prototype.slice.call(arguments)); }
    function invokeDefaultAction() { return dispatch("invokeDefaultAction", Array.prototype.slice.call(arguments)); }
    function dismiss() { return dispatch("dismiss", Array.prototype.slice.call(arguments)); }
    function expire() { return dispatch("expire", Array.prototype.slice.call(arguments)); }
}
