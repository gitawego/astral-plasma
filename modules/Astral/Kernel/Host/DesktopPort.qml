pragma Singleton

import QtQuick

// DesktopPort — the compositor/session profile and active-window view.
// Filled by the shell from DesktopSessionFacade.
QtObject {
    id: root

    property var dispatcher: null
    signal operationFailed(string operation, string reason)

    property string daemonBin: ""
    property string profile: ""
    property string connection: ""
    property int revision: 0
    property string focusedOutputId: ""
    property bool isStale: false
    property var outputs: []
    property var workspaces: []
    property var windows: []
    property var capabilities: []
    property string activeId: ""
    property string activeTitle: ""
    property string activeAppId: ""
    property string activeIconName: ""
    property string activeMaterialIcon: ""
    property bool hasMaximizedWindow: false

    function dispatch(name, args) {
        if (typeof dispatcher !== "function") {
            root.operationFailed(name, "not supported by this shell");
            return undefined;
        }
        try { return dispatcher(name, args || []); }
        catch (error) { root.operationFailed(name, String(error)); return undefined; }
    }

    function refresh() { return dispatch("refresh", Array.prototype.slice.call(arguments)); }
    function switchWorkspace() { return dispatch("switchWorkspace", Array.prototype.slice.call(arguments)); }
    function activateWindow() { return dispatch("activateWindow", Array.prototype.slice.call(arguments)); }
    function closeWindow() { return dispatch("closeWindow", Array.prototype.slice.call(arguments)); }
    function togglePopout() { return dispatch("togglePopout", Array.prototype.slice.call(arguments)); }
    function launchAgent() { return dispatch("launchAgent", Array.prototype.slice.call(arguments)); }
    function diagnoseCrash() { return dispatch("diagnoseCrash", Array.prototype.slice.call(arguments)); }
    function isCapabilityAvailable() { return dispatch("isCapabilityAvailable", Array.prototype.slice.call(arguments)); }
    function getCapabilityReason() { return dispatch("getCapabilityReason", Array.prototype.slice.call(arguments)); }
    function getCapabilityMode() { return dispatch("getCapabilityMode", Array.prototype.slice.call(arguments)); }
    function applySnapshot() { return dispatch("applySnapshot", Array.prototype.slice.call(arguments)); }
}
