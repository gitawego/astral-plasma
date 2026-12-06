pragma Singleton

import QtQuick

// ClipboardPort — clipboard history and actions for the dock surfaces.
// Filled by the shell from ClipboardService.
QtObject {
    id: root

    property var dispatcher: null
    signal operationFailed(string operation, string reason)

    property var history: []
    property string currentText: ""
    property bool isBusy: false
    property string serviceDir: ""
    property string daemonBin: ""

    function dispatch(name, args) {
        if (typeof dispatcher !== "function") {
            root.operationFailed(name, "not supported by this shell");
            return undefined;
        }
        try { return dispatcher(name, args || []); }
        catch (error) { root.operationFailed(name, String(error)); return undefined; }
    }

    function isBinaryJunk() { return dispatch("isBinaryJunk", Array.prototype.slice.call(arguments)); }
    function applyItem() { return dispatch("applyItem", Array.prototype.slice.call(arguments)); }
    function fallbackRead() { return dispatch("fallbackRead", Array.prototype.slice.call(arguments)); }
    function refresh() { return dispatch("refresh", Array.prototype.slice.call(arguments)); }
    function setClipboard() { return dispatch("setClipboard", Array.prototype.slice.call(arguments)); }
    function clearHistory() { return dispatch("clearHistory", Array.prototype.slice.call(arguments)); }
}
