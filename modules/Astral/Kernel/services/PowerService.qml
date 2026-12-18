pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../config"

Singleton {
    id: root

    property string currentProfile: "performance" // "power-saver", "balanced", "performance"
    property string batteryString: "No battery detected"
    property int batteryPercentage: 100
    readonly property real percentage: batteryPercentage / 100.0
    property bool hasBattery: false
    property bool isCharging: false
    // True once `powerprofilesctl get` answers with a real profile. Desktops have
    // no battery, but they can still switch profiles; the dock's battery slot is
    // the single entry for both, so it must stay reachable there too.
    property bool hasPowerProfiles: false

    // Confirmation dialog state
    property bool confirmDialogVisible: false
    property string pendingAction: "" // "logout", "restart", "shutdown"
    property string pendingTitle: ""
    property string pendingMessage: ""
    property string pendingIcon: ""
    property string pendingConfirmLabel: ""
    property color pendingAccentColor: (typeof Colors !== "undefined" && Colors.primary) ? Colors.primary : "#6B4FA0"

    // Testing and safety guards
    property bool isTesting: false
    property string lastExecutedAction: ""

    function setProfile(profile) {
        currentProfile = profile;
        Quickshell.execDetached(["powerprofilesctl", "set", profile]);
    }

    function cycleProfile() {
        if (currentProfile === "power-saver") {
            setProfile("balanced");
        } else if (currentProfile === "balanced") {
            setProfile("performance");
        } else {
            setProfile("power-saver");
        }
    }

    function lock() {
        Quickshell.execDetached(["loginctl", "lock-session"]);
    }

    function suspend() {
        Quickshell.execDetached(["systemctl", "suspend"]);
    }

    // Request methods that trigger confirmation dialog
    function requestLogout() {
        if (typeof Config !== "undefined" && Config.closeBottomPopout) {
            Config.closeBottomPopout();
        }
        pendingAction = "logout";
        pendingTitle = "Log Out";
        pendingMessage = "Are you sure you want to end your current session and log out?";
        pendingIcon = "logout";
        pendingConfirmLabel = "Log Out";
        pendingAccentColor = (typeof Colors !== "undefined" && Colors.primary) ? Colors.primary : "#6B4FA0";
        confirmDialogVisible = true;
    }

    function requestReboot() {
        if (typeof Config !== "undefined" && Config.closeBottomPopout) {
            Config.closeBottomPopout();
        }
        pendingAction = "restart";
        pendingTitle = "Restart";
        pendingMessage = "Are you sure you want to restart your computer? Any unsaved work will be lost.";
        pendingIcon = "restart_alt";
        pendingConfirmLabel = "Restart";
        pendingAccentColor = (typeof Colors !== "undefined" && Colors.primary) ? Colors.primary : "#6B4FA0";
        confirmDialogVisible = true;
    }

    function requestPoweroff() {
        if (typeof Config !== "undefined" && Config.closeBottomPopout) {
            Config.closeBottomPopout();
        }
        pendingAction = "shutdown";
        pendingTitle = "Shut Down";
        pendingMessage = "Are you sure you want to shut down your computer? Any unsaved work will be lost.";
        pendingIcon = "power_settings_new";
        pendingConfirmLabel = "Shut Down";
        pendingAccentColor = (typeof Colors !== "undefined" && Colors.error) ? Colors.error : "#BA1A1A";
        confirmDialogVisible = true;
    }

    function cancelAction() {
        confirmDialogVisible = false;
        pendingAction = "";
        pendingTitle = "";
        pendingMessage = "";
        pendingIcon = "";
        pendingConfirmLabel = "";
    }

    function confirmAction() {
        const act = pendingAction;
        confirmDialogVisible = false;
        pendingAction = "";
        pendingTitle = "";
        pendingMessage = "";
        pendingIcon = "";
        pendingConfirmLabel = "";

        if (act === "logout") {
            executeLogout();
        } else if (act === "restart") {
            executeReboot();
        } else if (act === "shutdown") {
            executePoweroff();
        }
    }

    // Direct execution methods (called only after user confirmation)
    function executeLogout() {
        lastExecutedAction = "logout";
        if (isTesting) return;
        Quickshell.execDetached(["qdbus6", "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown.logout"]);
    }

    function executeReboot() {
        lastExecutedAction = "restart";
        if (isTesting) return;
        Quickshell.execDetached(["systemctl", "reboot"]);
    }

    function executePoweroff() {
        lastExecutedAction = "shutdown";
        if (isTesting) return;
        Quickshell.execDetached(["systemctl", "poweroff"]);
    }

    // Safe entry points: always require confirmation
    function logout() {
        requestLogout();
    }

    function reboot() {
        requestReboot();
    }

    function poweroff() {
        requestPoweroff();
    }

    function getIcon() {
        if (!hasBattery) {
            switch (currentProfile) {
                case "power-saver": return "energy_savings_leaf";
                case "balanced": return "balance";
                default: return "rocket_launch";
            }
        }
        if (isCharging) return "battery_charging_full";
        if (batteryPercentage < 20) return "battery_alert";
        if (batteryPercentage < 60) return "battery_3_bar";
        return "battery_full";
    }

    function applyState(data) {
        if (!data) return;
        if (data.profile === "performance" || data.profile === "balanced" || data.profile === "power-saver") {
            root.currentProfile = data.profile;
        }
        if (data.hasPowerProfiles !== undefined) {
            root.hasPowerProfiles = Boolean(data.hasPowerProfiles);
        }
        if (data.hasBattery !== undefined) {
            root.hasBattery = Boolean(data.hasBattery);
            if (data.batteryPercentage !== undefined) root.batteryPercentage = data.batteryPercentage;
            root.isCharging = Boolean(data.isCharging);
            root.batteryString = data.batteryString || (root.hasBattery ? root.batteryString : "No battery detected");
        }
    }

    // One worker keeps the system-bus subscriptions (PowerProfiles + UPower)
    // and emits JSON only on changes. Replaces the Python powerprofilesctl +
    // upower subprocess pair every 10s.
    Process {
        id: powerWatchProc
        command: [Paths.daemonBin, "power", "watch"]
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
        onExited: retryTimer.restart()
    }

    Timer {
        id: retryTimer
        interval: 5000
        repeat: false
        onTriggered: {
            if (!powerWatchProc.running) powerWatchProc.running = true;
        }
    }

    Component.onCompleted: {
        powerWatchProc.running = true;
    }
}
