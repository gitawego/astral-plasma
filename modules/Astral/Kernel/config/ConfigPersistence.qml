pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../../Apps/Dashboard/DashboardTabs.js" as DashboardTabs

// ============================================================================
// ConfigPersistence — the shell-side settings adapter
// ============================================================================
// `Config` is pure Qt: token/settings consumers can load it without Quickshell.
// This singleton owns the parts that need the shell: the two settings files, the
// daemon write, env-derived initial visibility, icon lookup, systemd/desktop
// integration probes, and the avatar import/forget processes. The shell keeps one
// instance alive; the adapter fills `Config.settings` and exposes callables that
// Config's public functions delegate to.
Item {
    id: root

    // Shipped defaults: the app-folder file. Read-only at runtime.
    readonly property string defaultConfigPath: Qt.resolvedUrl("./settings.json").toString().replace("file://", "")

    // Live user settings: the XDG config dir.
    readonly property string userConfigPath: {
        const xdg = (typeof Quickshell !== "undefined" && Quickshell.env)
            ? Quickshell.env("XDG_CONFIG_HOME") : "";
        const home = (typeof Quickshell !== "undefined" && Quickshell.env)
            ? (Quickshell.env("HOME") || "") : "";
        const base = (xdg && xdg.length > 0) ? xdg : (home + "/.config");
        return base + "/astral-plasma/settings.json";
    }

    property bool userFileResolved: false
    property bool userFileExists: false
    property bool avatarMigrationRan: false

    function parseSettingsFile(view) {
        try {
            const text = view.text();
            if (text && text.trim().length > 0) return JSON.parse(text);
        } catch (e) {
            console.warn("[Config] Error parsing", view.path, e);
        }
        return null;
    }

    FileView {
        id: defaultsView
        path: root.defaultConfigPath
        preload: true
        onLoaded: root.applySettings()
    }

    FileView {
        id: userView
        path: root.userConfigPath
        preload: true
        watchChanges: true
        onLoaded: { root.userFileResolved = true; root.userFileExists = true; root.applySettings(); }
        onLoadFailed: { root.userFileResolved = true; root.userFileExists = false; root.applySettings(); }
        onFileChanged: userView.reload()
    }

    function applySettings() {
        if (!defaultsView.loaded || !root.userFileResolved) return;
        const shipped = root.parseSettingsFile(defaultsView) || {};
        const user = root.userFileExists ? (root.parseSettingsFile(userView) || {}) : {};
        const merged = Config.mergeSettings(Config.mergeSettings(Config.defaultSettings, shipped), user);
        const shippedTabs = Config.mergeSettings(Config.defaultSettings, shipped).dashboard.tabs;
        if (merged.dashboard) {
            merged.dashboard.tabs = DashboardTabs.reconcileTabs(merged.dashboard.tabs, shippedTabs);
        }
        Config.settings = merged;
        if (!root.userFileExists) {
            root.userFileExists = true;
            root.saveSettings();
        }
        root.migrateAvatarPaths();
    }

    property bool _pendingSave: false

    Process {
        id: saveProcess
        onRunningChanged: {
            if (!running) {
                Config.settingsSaved();
                if (root._pendingSave) {
                    root._pendingSave = false;
                    root.saveSettings();
                }
            }
        }
    }

    function saveSettings() {
        if (saveProcess.running) {
            root._pendingSave = true;
            return;
        }
        try {
            const jsonStr = JSON.stringify(Config.settings, null, 2);
            saveProcess.command = [Config.daemonBin, "config", "write", root.userConfigPath, jsonStr];
            saveProcess.running = true;
        } catch (e) {
            console.error("[Config] Failed to save settings:", e);
        }
    }

    // ---- icon resolution ----------------------------------------------------
    function iconUrl(iconName) {
        if (!iconName) return "";
        let s = ("" + iconName).trim();
        if (s === "" || s.startsWith("Error")) return "";
        if (s.indexOf("/") !== -1) {
            return s.startsWith("file://") ? s : ("file://" + s);
        }
        if (Quickshell.hasThemeIcon(s)) {
            return Quickshell.iconPath(s);
        }
        const dotIdx = s.lastIndexOf(".");
        let noExt = s;
        if (dotIdx > 0) {
            noExt = s.substring(0, dotIdx);
            if (Quickshell.hasThemeIcon(noExt)) {
                return Quickshell.iconPath(noExt);
            }
        }
        const lower = noExt.toLowerCase();
        const bundledIcons = [
            "antigravity", "anthropic", "deepseek", "gemini", "minimax",
            "ollama", "openai", "opencode", "xiaomi", "bot-message-square"
        ];
        if (bundledIcons.indexOf(lower) !== -1) {
            return Qt.resolvedUrl("../theme/assets/icons/" + lower + ".svg").toString();
        }
        return "";
    }

    // ---- systemd / desktop integration -------------------------------------
    Process {
        id: sysServiceProc
        command: [Config.daemonBin, "systemd", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(this.text.trim());
                    if (res.action === "installed") {
                        Config.systemdServiceInstalled = true;
                        Config.systemdServiceStatusText = "Installed";
                        root.checkSystemdServiceStatus();
                    } else if (res.action === "removed") {
                        Config.systemdServiceInstalled = false;
                        Config.systemdServiceActive = false;
                        Config.systemdServiceEnabled = false;
                        Config.systemdServiceStatusText = "Not Installed";
                    } else if (res.installed !== undefined) {
                        Config.systemdServiceInstalled = res.installed;
                        Config.systemdServiceActive = !!res.active;
                        Config.systemdServiceEnabled = !!res.enabled;
                        Config.systemdServiceStatusText = res.installed ? (res.active ? "Active & Installed" : "Installed (Inactive)") : "Not Installed";
                    }
                } catch (e) {}
            }
        }
    }

    function checkSystemdServiceStatus() {
        if (!sysServiceProc.running) {
            sysServiceProc.command = [Config.daemonBin, "systemd", "status"];
            sysServiceProc.running = true;
        }
    }
    function installSystemdService() {
        if (!sysServiceProc.running) {
            sysServiceProc.command = [Config.daemonBin, "systemd", "install"];
            sysServiceProc.running = true;
        }
    }
    function removeSystemdService() {
        if (!sysServiceProc.running) {
            sysServiceProc.command = [Config.daemonBin, "systemd", "remove"];
            sysServiceProc.running = true;
        }
    }

    Process { id: exitShellProc }

    function exitShell() {
        if (!exitShellProc.running) {
            exitShellProc.command = [Config.daemonBin, "shell", "exit"];
            exitShellProc.running = true;
        }
    }

    Process {
        id: desktopEntriesProc
        command: [Config.daemonBin, "desktop", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(this.text.trim());
                    if (res.action === "installed") {
                        Config.desktopIntegrationInstalled = true;
                        Config.desktopSessionInstalled = true;
                        Config.desktopShortcutsInstalled = true;
                        Config.desktopIntegrationStatusText = "Installed";
                        root.checkDesktopIntegrationStatus();
                    } else if (res.action === "removed") {
                        Config.desktopIntegrationInstalled = false;
                        Config.desktopSessionInstalled = false;
                        Config.desktopShortcutsInstalled = false;
                        Config.desktopIntegrationStatusText = "Not Installed";
                    } else if (res.installed !== undefined) {
                        Config.desktopIntegrationInstalled = !!res.installed;
                        Config.desktopSessionInstalled = !!res.session_installed;
                        Config.desktopShortcutsInstalled = !!res.shortcuts_installed;
                        if (res.session_file) Config.desktopSessionFile = res.session_file;
                        if (res.shortcuts_dir) Config.desktopShortcutsDir = res.shortcuts_dir;
                        Config.desktopIntegrationStatusText = res.installed
                            ? "Installed"
                            : (res.session_installed || res.shortcuts_installed ? "Partially Installed" : "Not Installed");
                    }
                } catch (e) {}
            }
        }
    }

    function checkDesktopIntegrationStatus() {
        if (!desktopEntriesProc.running) {
            desktopEntriesProc.command = [Config.daemonBin, "desktop", "status"];
            desktopEntriesProc.running = true;
        }
    }
    function installDesktopIntegration() {
        if (!desktopEntriesProc.running) {
            desktopEntriesProc.command = [Config.daemonBin, "desktop", "install"];
            desktopEntriesProc.running = true;
        }
    }
    function removeDesktopIntegration() {
        if (!desktopEntriesProc.running) {
            desktopEntriesProc.command = [Config.daemonBin, "desktop", "remove"];
            desktopEntriesProc.running = true;
        }
    }

    // ---- avatars ------------------------------------------------------------
    Component {
        id: avatarProcComponent
        Process {
            id: avatarProc
            property var doneCb: null
            property string fallbackValue: ""
            stdout: StdioCollector { id: avatarProcStdout }
            onExited: (exitCode, exitStatus) => {
                let stored = "";
                try {
                    const parsed = JSON.parse(avatarProcStdout.text.trim());
                    if (parsed && typeof parsed.stored === "string") stored = parsed.stored;
                } catch (e) {}
                const cb = avatarProc.doneCb;
                if (cb) cb(stored !== "" ? stored : avatarProc.fallbackValue);
                avatarProc.destroy();
            }
        }
    }

    function runAvatarProcess(command, fallbackValue, doneCb) {
        const proc = avatarProcComponent.createObject(root, {
            "doneCb": doneCb || null,
            "fallbackValue": fallbackValue || ""
        });
        if (!proc) {
            if (doneCb) doneCb(fallbackValue || "");
            return;
        }
        proc.command = command;
        proc.running = true;
    }

    function importAvatarToConfig(srcPath, kind, done) {
        root.runAvatarProcess([Config.daemonBin, "config", "import-image", srcPath, kind], srcPath, done);
    }

    function migrateAvatarPaths() {
        if (root.avatarMigrationRan) return;
        root.avatarMigrationRan = true;
        if (!Config.settings.dashboard) return;
        for (const entry of Config.dashboardAvatarFields) {
            const current = String(Config.settings.dashboard[entry.key] || "").trim();
            if (current === "") continue;
            root.importAvatarToConfig(current, entry.kind, stored => {
                if (stored === current) return;
                Config.updateSettings(cfg => {
                    if (!cfg.dashboard) cfg.dashboard = {};
                    if (String(cfg.dashboard[entry.key] || "").trim() === current) {
                        cfg.dashboard[entry.key] = stored;
                    }
                });
            });
        }
    }

    Component.onCompleted: {
        Config.daemonBin = Paths.daemonBin;
        Config.persistence = root;
        Config.iconResolver = root.iconUrl;

        // Env-derived initial surfaces. The shell owns them from here on.
        Config.dashboardVisible = Quickshell.env("ASTRAL_PLASMA_DASHBOARD_OPEN") === "1";
        Config.settingsVisible = Quickshell.env("ASTRAL_PLASMA_SETTINGS_OPEN") === "1";
        Config.activeSettingsPage = Quickshell.env("ASTRAL_PLASMA_SETTINGS_PAGE") || "wallpaper";
        Config.assistantVisible = Quickshell.env("ASTRAL_PLASMA_ASSISTANT_OPEN") === "1";
        Config.commandLauncherVisible = Quickshell.env("ASTRAL_PLASMA_LAUNCHER_OPEN") === "1";
        Config.commandLauncherMode = Quickshell.env("ASTRAL_PLASMA_LAUNCHER_MODE") || "apps";

        root.checkSystemdServiceStatus();
        root.checkDesktopIntegrationStatus();
    }
}
