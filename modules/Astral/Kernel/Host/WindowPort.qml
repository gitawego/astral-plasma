pragma Singleton

import QtQuick

// ============================================================================
// WindowPort — the window/taskbar read model and actions
// ============================================================================
// `WindowService` imports Quickshell (watch process, KWin bridge, tray menu) and
// is a singleton. The dock, frame, context menus and the performance app need its
// data and a few actions, so the shell fills this pure-Qt port and those consumers
// read it instead of reaching into the service. The callables default to null,
// which makes "this host cannot do that" a representable state.
QtObject {
    property var windows: []
    property var pendingLaunches: []
    property var tray: []
    property string activeId: ""
    property string activeAppId: ""
    property string activeTitle: ""
    property string activeIconName: ""
    property string activeMaterialIcon: "desktop_windows"
    property bool hasMaximizedWindow: false
    property bool hasActiveMaximized: false
    property string activePreviewThumbnail: ""
    property var activeWindow: null
    property string title: ""
    property string materialIcon: "desktop_windows"
    property string appId: ""
    property var activeTrayItem: null
    property var activeTrayMenuItems: []
    property bool activeTrayLoading: false
    property var activePreviewApp: null
    property bool activePreviewLoading: false
    property var previewCache: ({})

    property var canonicalAppIdImpl: null
    property var activateWindowImpl: null
    property var activateWindowByTitleImpl: null
    property var closeWindowImpl: null
    property var launchAppImpl: null
    property var openSystemMonitorImpl: null
    property var activateTrayImpl: null
    property var contextMenuTrayImpl: null
    property var loadTrayMenuImpl: null
    property var fetchTrayMenuImpl: null
    property var triggerTrayMenuItemImpl: null
    property var loadAppPreviewImpl: null
    property var launchTerminalImpl: null
    property var loadWindowPreviewImpl: null
    property var refreshAppPreviewImpl: null

    function canonicalAppId(rawId) {
        return canonicalAppIdImpl ? canonicalAppIdImpl(rawId) : String(rawId || "");
    }
    function activateWindow(winId) {
        if (activateWindowImpl) activateWindowImpl(winId);
    }
    function activateWindowByTitle(title) {
        if (activateWindowByTitleImpl) activateWindowByTitleImpl(title);
    }
    function closeWindow(winId) {
        if (closeWindowImpl) closeWindowImpl(winId);
    }
    function launchApp(target, meta) {
        if (launchAppImpl) launchAppImpl(target, meta);
    }
    function openSystemMonitor() {
        if (openSystemMonitorImpl) openSystemMonitorImpl();
    }
    function activateTray(service, path, x, y) {
        if (activateTrayImpl) activateTrayImpl(service, path, x, y);
    }
    function contextMenuTray(service, path, x, y) {
        if (contextMenuTrayImpl) contextMenuTrayImpl(service, path, x, y);
    }
    function loadTrayMenu(item) {
        if (loadTrayMenuImpl) loadTrayMenuImpl(item);
    }
    function fetchTrayMenu(service, menuPath, callback, channel) {
        if (fetchTrayMenuImpl) fetchTrayMenuImpl(service, menuPath, callback, channel);
    }
    function triggerTrayMenuItem(service, menuPath, itemId, label, trayItem) {
        if (triggerTrayMenuItemImpl) triggerTrayMenuItemImpl(service, menuPath, itemId, label, trayItem);
    }
    function loadAppPreview(app) {
        if (loadAppPreviewImpl) loadAppPreviewImpl(app);
    }
    function launchTerminal(cmd) {
        if (launchTerminalImpl) launchTerminalImpl(cmd);
    }
    function loadWindowPreview(win) {
        if (loadWindowPreviewImpl) loadWindowPreviewImpl(win);
    }
    function refreshAppPreview(app) {
        if (refreshAppPreviewImpl) refreshAppPreviewImpl(app);
    }
}
