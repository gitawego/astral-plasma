pragma Singleton

import QtQuick
import "../config"
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property int count: 1
    property string currentId: ""
    property var desktops: [] // Array of { id, name, index, active }

    /// Owned by `Paths` (spec C.12): a service must not derive the daemon from its
    /// own directory, because that silently breaks the day the directory moves.
    readonly property string daemonBin: Paths.daemonBin

    function applyState(data) {
        if (!data) return;
        root.currentId = data.current || "";
        root.count = data.count !== undefined ? data.count : (data.items ? data.items.length : 0);
        root.desktops = data.items || [];
    }

    // Long-lived event stream backed by KWin's VirtualDesktopManager D-Bus
    // signals; the daemon emits the same JSON shape as `workspaces query`.
    Process {
        id: watchProc
        command: [root.daemonBin, "workspaces", "watch"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (raw) => {
                const text = raw.trim();
                if (!text) return;
                try {
                    root.applyState(JSON.parse(text));
                } catch (e) {}
            }
        }
        stderr: StdioCollector {}
        onExited: watchRetry.restart()
    }

    Timer {
        id: watchRetry
        interval: 5000
        repeat: false
        onTriggered: {
            if (!watchProc.running) watchProc.running = true;
        }
    }

    // One-shot fallback for explicit refreshes while the stream is down. While
    // `workspaces watch` is connected it already publishes every change, so no
    // `workspaces query` subprocess is needed.
    Process {
        id: queryDesktops
        command: [root.daemonBin, "workspaces", "query"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.applyState(JSON.parse(this.text.trim()));
                } catch (e) {}
            }
        }
    }

    Process {
        id: switchProc
        onRunningChanged: {
            if (!running) root.refresh();
        }
    }

    Process {
        id: createAndSwitchProc
        onRunningChanged: {
            if (!running) root.refresh();
        }
    }

    Process {
        id: actionProc
        onRunningChanged: {
            if (!running) root.refresh();
        }
    }

    function refresh() {
        if (watchProc.running) return;
        if (!queryDesktops.running) queryDesktops.running = true;
    }

    function switchTo(id) {
        switchProc.command = [root.daemonBin, "workspaces", "switch", id];
        switchProc.running = true;
        root.currentId = id;
        let updated = [];
        for (let i = 0; i < root.desktops.length; i++) {
            let item = Object.assign({}, root.desktops[i]);
            item.active = (item.id === id);
            updated.push(item);
        }
        root.desktops = updated;
    }

    function switchToDesktop(id) {
        switchTo(id);
    }

    function switchToWorkspace(index) {
        if (index < root.desktops.length && root.desktops[index] && root.desktops[index].id) {
            switchTo(root.desktops[index].id);
        } else {
            createAndSwitchProc.command = [root.daemonBin, "workspaces", "ensure", "" + index];
            createAndSwitchProc.running = true;
        }
    }

    function moveWindow(winId, desktopId) {
        if (!winId || !desktopId) return;
        actionProc.command = [root.daemonBin, "workspaces", "move-window", winId, desktopId];
        actionProc.running = true;
    }

    function createDesktop(name) {
        let cmd = [root.daemonBin, "workspaces", "create"];
        if (name && ("" + name).trim().length > 0) {
            cmd.push(("" + name).trim());
        }
        actionProc.command = cmd;
        actionProc.running = true;
    }

    function removeDesktop(desktopId) {
        if (!desktopId) return;
        actionProc.command = [root.daemonBin, "workspaces", "remove", desktopId];
        actionProc.running = true;
    }

    function renameDesktop(desktopId, name) {
        if (!desktopId || !name) return;
        actionProc.command = [root.daemonBin, "workspaces", "rename", desktopId, ("" + name).trim()];
        actionProc.running = true;
    }

    function toggleOverview() {
        actionProc.command = [root.daemonBin, "workspaces", "overview"];
        actionProc.running = true;
    }

    function toggleGrid() {
        actionProc.command = [root.daemonBin, "workspaces", "grid"];
        actionProc.running = true;
    }

    Component.onCompleted: {
        watchProc.running = true;
    }
}
