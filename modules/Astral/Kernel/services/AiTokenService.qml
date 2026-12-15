pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../config"
import Astral.Kernel.Host 1.0

Singleton {
    id: root

    property var providers: []
    property real highestUsedPercent: 0.0
    property real lowestRemainingPercent: 100.0
    property string warningLevel: "normal" // "normal", "warning", "critical"
    property string activeGeminiEmail: ""
    property string lastActiveProviderId: "gemini"
    property string fetchedAt: ""
    property bool isRefreshing: false
    property var globalCacheStats: null
    property real cacheHitRate: 0.0
    property double totalCachedTokens: 0
    property double totalInputTokens: 0
    property bool isAuthenticating: false
    property string authenticatingEmail: ""
    property string authStatusMessage: ""
    property string lastAuthError: ""
    property string loginStartEmail: ""
    property bool loginStartedUnavailable: false

    function formatTokenCount(n) {
        if (!n || n <= 0) return "0";
        if (n >= 1000000000) return (n / 1000000000).toFixed(1) + "B";
        if (n >= 1000000) return (n / 1000000).toFixed(1) + "M";
        if (n >= 1000) return (n / 1000).toFixed(1) + "k";
        return Math.round(n).toString();
    }

    /// Owned by `Paths` (spec C.12): a service must not derive the daemon from its
    /// own directory, because that silently breaks the day the directory moves.
    readonly property string daemonBin: Paths.daemonBin

    property bool skillInstalled: false
    property var skillLocations: []
    property bool skillOperating: false

    Process {
        id: skillStatusProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const text = this.text.trim();
                    if (!text) return;
                    let val = JSON.parse(text);
                    if (val && val.name === "astral-desktop-tools") {
                        root.skillInstalled = Boolean(val.installed);
                        root.skillLocations = val.locations || [];
                    }
                } catch(e) {}
            }
        }
    }

    Process {
        id: skillOpProc
        onExited: (code, status) => {
            root.skillOperating = false;
            root.refreshSkillStatus();
        }
    }

    function refreshSkillStatus() {
        skillStatusProc.running = false;
        skillStatusProc.command = [root.daemonBin, "skill", "status", "astral-desktop-tools"];
        skillStatusProc.running = true;
    }

    function installSkill(name) {
        root.skillOperating = true;
        skillOpProc.command = [root.daemonBin, "skill", "install", name || "astral-desktop-tools"];
        skillOpProc.running = true;
    }

    function uninstallSkill(name) {
        root.skillOperating = true;
        skillOpProc.command = [root.daemonBin, "skill", "uninstall", name || "astral-desktop-tools"];
        skillOpProc.running = true;
    }

    function launchAgent(prompt) {
        const agent = (typeof Config !== "undefined" && Config.aiDefaultAgent) ? Config.aiDefaultAgent : "agy";
        const term = (typeof Config !== "undefined" && Config.aiTerminal) ? Config.aiTerminal : "ghostty";
        if (prompt && prompt.length > 0) {
            Quickshell.execDetached([term, "-e", agent, prompt]);
        } else {
            Quickshell.execDetached([term, "-e", agent]);
        }
    }

    /// Whether the app that owns the AI dock location is enabled, pushed by the shell from
    /// the integration declarations. The dock also asks the resolver directly; this flag is
    /// what a singleton can use without crossing a registration boundary (spec C.13).
    ///
    /// A boolean, not a lookup: this service is a singleton, and a singleton that reaches
    /// for another singleton crosses a registration boundary (the shell's import and this
    /// file's import are two instances, spec C.13), so the answer arrives as data.
    property bool appEnabled: true

    readonly property bool shouldShowPill: {
        if (typeof Config === "undefined" || !Config.aiEnabled) return false;
        // The pill is this app's dock surface: disabling AI Quotas in Settings → Apps must
        // take it away, exactly like turning the feature off.
        if (!root.appEnabled) return false;
        if (Config.aiDockPillMode === "always") return true;
        if (Config.aiDockPillMode === "never") return false;
        // "dynamic" mode: show if any model is in warning/critical state, or if valid providers exist
        return (root.warningLevel === "warning" || root.warningLevel === "critical" || root.providers.length > 0);
    }

    // A drawer cannot stay open once its app is disabled.
    onAppEnabledChanged: {
        if (root.appEnabled) return;
        if (typeof Config === "undefined") return;
        if (Config.bottomPopoutVisible && Config.bottomPopoutMode === "ai") {
            Config.closeBottomPopout();
        }
    }


    readonly property bool isUiActive: (typeof Config !== "undefined")
        ? ((Config.bottomPopoutVisible && Config.bottomPopoutMode === "ai") ||
           (Config.settingsVisible && Config.activeSettingsPage === "ai") ||
           (Config.dashboardVisible && Config.activeDashboardTab === "ai"))
        : false

    onIsUiActiveChanged: {
        if (isUiActive) {
            root.refresh(false);
            root.refreshSkillStatus();
        }
    }

    Process {
        id: statusProc
        command: [
            root.daemonBin,
            "ai",
            "status",
            (typeof Config !== "undefined" ? Config.aiWarningThreshold : 80).toString(),
            (typeof Config !== "undefined" ? Config.aiCriticalThreshold : 95).toString()
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                root.isRefreshing = false;
                try {
                    const text = this.text.trim();
                    if (!text) return;
                    const d = JSON.parse(text);
                    root.applySnapshot(d);
                } catch (e) {
                    console.warn("AiTokenService: Failed to parse quota JSON:", e);
                }
            }
        }
    }

    function applySnapshot(d) {
        if (!d) return;
        if (d.providers && Array.isArray(d.providers)) {
            root.providers = d.providers;
        }
        if (d.highest_used_percent !== undefined) {
            root.highestUsedPercent = d.highest_used_percent;
        }
        if (d.lowest_remaining_percent !== undefined) {
            root.lowestRemainingPercent = d.lowest_remaining_percent;
        }
        if (d.warning_level) {
            root.warningLevel = d.warning_level;
        }
        if (d.active_gemini_email !== undefined) {
            root.activeGeminiEmail = d.active_gemini_email || "";
        }
        if (d.active_gemini_account !== undefined) {
            root.activeGeminiEmail = d.active_gemini_account || "";
        }
        if (d.fetched_at) {
            root.fetchedAt = d.fetched_at;
        }
        if (d.global_cache_stats) {
            root.globalCacheStats = d.global_cache_stats;
            root.cacheHitRate = d.global_cache_stats.cache_hit_rate_percent || 0.0;
            root.totalCachedTokens = d.global_cache_stats.cached_tokens || 0;
            root.totalInputTokens = d.global_cache_stats.uncached_input_tokens || 0;
        }

        // The official CLI owns sign-in. Clear the waiting state once the active
        // Gemini account has changed, or a previously unavailable one recovers.
        if (root.isAuthenticating) {
            const gemini = root.geminiProvider();
            if (gemini && gemini.is_available) {
                const newEmail = gemini.account_email || root.activeGeminiEmail || "";
                const changed = root.loginStartEmail !== ""
                    && newEmail !== ""
                    && newEmail.toLowerCase() !== root.loginStartEmail.toLowerCase();
                if (changed || root.loginStartedUnavailable) {
                    root.isAuthenticating = false;
                    root.authenticatingEmail = "";
                    root.authStatusMessage = "Signed in: " + (newEmail || "Antigravity CLI");
                    root.loginStartEmail = "";
                    root.loginStartedUnavailable = false;
                    loginResetTimer.stop();
                }
            }
        }
    }

    function geminiProvider() {
        const list = root.providers || [];
        for (let i = 0; i < list.length; i++) {
            const provider = list[i];
            if (provider && (provider.provider_id === "gemini" || provider.provider === "gemini"))
                return provider;
        }
        return null;
    }

    function formatCountdown(sec) {
        if (!sec || sec <= 0) return "0s";
        if (sec < 60) return Math.floor(sec) + "s";
        if (sec < 3600) {
            let m = Math.floor(sec / 60);
            return m + "m";
        }
        if (sec < 86400) {
            let h = Math.floor(sec / 3600);
            let remM = Math.floor((sec % 3600) / 60);
            return h + "h " + (remM < 10 ? "0" : "") + remM + "m";
        }
        let d = Math.floor(sec / 86400);
        let remH = Math.floor((sec % 86400) / 3600);
        return d + "d " + (remH < 10 ? "0" : "") + remH + "h";
    }

    Process {
        id: switchProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const text = this.text.trim();
                    if (text) {
                        const res = JSON.parse(text);
                        if (res.success && res.account) {
                            root.activeGeminiEmail = res.account;
                        }
                    }
                } catch (e) {
                    console.warn("AiTokenService: switch-account output parse error:", e);
                }
                root.isRefreshing = false;
                root.refresh(true);
            }
        }
    }

    function refresh(force) {
        if (root.isRefreshing) return;
        root.isRefreshing = true;

        statusProc.command = [
            root.daemonBin,
            "ai",
            force ? "refresh" : "status",
            (typeof Config !== "undefined" ? Config.aiWarningThreshold : 80).toString(),
            (typeof Config !== "undefined" ? Config.aiCriticalThreshold : 95).toString()
        ];

        if (!statusProc.running) {
            statusProc.running = true;
        }
    }

    function switchAccount(provider, targetIdOrEmail) {
        if (!provider || !targetIdOrEmail) return;
        if (provider === "gemini") {
            let email = "";
            if (targetIdOrEmail.indexOf("@") !== -1) {
                email = targetIdOrEmail;
            } else {
                for (let i = 0; i < root.providers.length; i++) {
                    if (root.providers[i].provider_id === "gemini" && root.providers[i].accounts) {
                        for (let j = 0; j < root.providers[i].accounts.length; j++) {
                            if (root.providers[i].accounts[j].id === targetIdOrEmail) {
                                email = root.providers[i].accounts[j].identity;
                                break;
                            }
                        }
                    }
                }
            }
            if (email) {
                root.activeGeminiEmail = email;
            }
        }
        switchProc.command = [root.daemonBin, "ai", "switch-account", provider, targetIdOrEmail];
        if (!switchProc.running) {
            switchProc.running = true;
        }
    }

    function switchGeminiAccount(targetIdOrEmail) {
        root.switchAccount("gemini", targetIdOrEmail);
    }

    /// Sign-in is owned by the official Antigravity CLI. Launch it in the user's
    /// terminal; the shell never performs its own OAuth exchange or handles the
    /// Antigravity client credentials.
    function loginGemini(emailHint) {
        if (root.isAuthenticating) return;
        root.isAuthenticating = true;
        // The official CLI chooses which Google account is signed in; the email
        // hint is not a selector and must not mark an unrelated row as active.
        root.authenticatingEmail = "";
        root.authStatusMessage = "Complete sign-in in the Antigravity CLI window, then press Refresh.";
        root.lastAuthError = "";
        const gemini = root.geminiProvider();
        root.loginStartEmail = root.activeGeminiEmail || "";
        root.loginStartedUnavailable = !(gemini && gemini.is_available);

        const term = (typeof Config !== "undefined" && Config.aiTerminal) ? Config.aiTerminal : "ghostty";
        Quickshell.execDetached([term, "-e", "agy"]);
        loginResetTimer.restart();
    }

    Timer {
        id: loginResetTimer
        interval: 180000
        repeat: false
        onTriggered: {
            if (!root.isAuthenticating) return;
            root.isAuthenticating = false;
            root.authStatusMessage = "Still waiting for sign-in — complete it in the Antigravity CLI, then press Refresh.";
            root.loginStartEmail = "";
            root.loginStartedUnavailable = false;
        }
    }

    function cancelLogin() {
        root.isAuthenticating = false;
        root.authenticatingEmail = "";
        root.authStatusMessage = "Authentication cancelled";
        root.loginStartEmail = "";
        root.loginStartedUnavailable = false;
        loginResetTimer.stop();
        root.refresh(false);
    }

    Process {
        id: removeProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.refresh(true);
            }
        }
    }

    function removeAccount(provider, idOrEmail) {
        if (!provider || !idOrEmail) return;
        removeProc.command = [root.daemonBin, "ai", "remove-account", provider, idOrEmail];
        if (!removeProc.running) {
            removeProc.running = true;
        }
    }

    Process {
        id: addProc
        onExited: (code, status) => {
            addProc.environment = {};
            root.refresh(true);
        }
        stdout: StdioCollector {
            onStreamFinished: {
                root.refresh(true);
            }
        }
    }

    function addAccount(provider, credential, label) {
        if (!provider || !credential) return;
        // The credential travels in the child's environment, not argv: argv is visible in
        // /proc/<pid>/cmdline and ps, while an environment override is not.
        let cmd = [root.daemonBin, "ai", "add-account", provider, "--credential-env"];
        if (label && label.trim().length > 0) {
            cmd.push(label.trim());
        }
        addProc.environment = { "ASTRAL_AI_CREDENTIAL": credential };
        addProc.command = cmd;
        if (!addProc.running) {
            addProc.running = true;
        }
    }

    Timer {
        id: pollTimer
        interval: Math.max(60000, (typeof Config !== "undefined" ? Config.aiPollIntervalMinutes : 5) * 60000)
        running: (typeof Config !== "undefined" ? Config.aiEnabled : true)
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.refresh(false);
        }
    }

    Component.onCompleted: {
        root.refresh(false);
    }
}
