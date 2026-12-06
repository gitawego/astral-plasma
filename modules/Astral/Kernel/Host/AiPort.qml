pragma Singleton

import QtQuick

// ============================================================================
// AiPort — the AI token/quota model and account actions
// ============================================================================
// `AiTokenService` owns the quota polling and provider logins. This pure-Qt
// singleton is filled by the shell and injected as `ai`, so the AI tab, the dock
// pill/popout, the launcher and the settings page read one model without importing
// the service. Operations default to null ("this host cannot do that").
QtObject {
    id: root

    // ---- data ---------------------------------------------------------------
    property var providers: []
    property real highestUsedPercent: 0
    property real lowestRemainingPercent: 100
    property string warningLevel: ""
    property string activeGeminiEmail: ""
    property string lastActiveProviderId: ""
    property string fetchedAt: ""
    property bool isRefreshing: false

    property var globalCacheStats: ({})
    property real cacheHitRate: 0
    property real totalCachedTokens: 0
    property real totalInputTokens: 0

    property bool isAuthenticating: false
    property string authenticatingEmail: ""
    property string authStatusMessage: ""
    property string lastAuthError: ""

    property bool skillInstalled: false
    property var skillLocations: []
    property bool skillOperating: false
    property bool appEnabled: true
    property bool shouldShowPill: false
    property bool isUiActive: false

    // ---- operations (supplied by the shell) ---------------------------------
    property var formatTokenCountImpl: null
    property var formatCountdownImpl: null
    property var refreshSkillStatusImpl: null
    property var installSkillImpl: null
    property var uninstallSkillImpl: null
    property var launchAgentImpl: null
    property var refreshImpl: null
    property var switchAccountImpl: null
    property var switchGeminiAccountImpl: null
    property var cancelLoginImpl: null
    property var loginGeminiImpl: null
    property var removeAccountImpl: null
    property var addAccountImpl: null

    signal operationFailed(string operation, string reason)

    function call(operation, impl, args) {
        if (typeof impl !== "function") {
            root.operationFailed(operation, "not supported by this shell");
            return false;
        }
        try {
            const result = impl.apply(null, args || []);
            return result === undefined ? true : !!result;
        } catch (error) {
            root.operationFailed(operation, String(error));
            return false;
        }
    }

    function formatTokenCount(n) {
        if (formatTokenCountImpl) return String(formatTokenCountImpl(n));
        if (!n || n <= 0) return "0";
        if (n >= 1000000000) return (n / 1000000000).toFixed(1) + "B";
        if (n >= 1000000) return (n / 1000000).toFixed(1) + "M";
        if (n >= 1000) return (n / 1000).toFixed(1) + "k";
        return Math.round(n).toString();
    }

    function formatCountdown(sec) {
        if (formatCountdownImpl) return String(formatCountdownImpl(sec));
        if (!sec || sec <= 0) return "0s";
        if (sec < 60) return Math.floor(sec) + "s";
        if (sec < 3600) return Math.floor(sec / 60) + "m";
        if (sec < 86400) {
            return Math.floor(sec / 3600) + "h " + Math.floor((sec % 3600) / 60) + "m";
        }
        return Math.floor(sec / 86400) + "d " + Math.floor((sec % 86400) / 3600) + "h";
    }

    function refreshSkillStatus() { return call("refreshSkillStatus", refreshSkillStatusImpl, []); }
    function installSkill(name) { return call("installSkill", installSkillImpl, [name]); }
    function uninstallSkill(name) { return call("uninstallSkill", uninstallSkillImpl, [name]); }
    function launchAgent(prompt) { return call("launchAgent", launchAgentImpl, [prompt]); }
    function refresh(force) { return call("refresh", refreshImpl, [!!force]); }
    function switchAccount(provider, target) { return call("switchAccount", switchAccountImpl, [provider, target]); }
    function switchGeminiAccount(target) { return call("switchGeminiAccount", switchGeminiAccountImpl, [target]); }
    function cancelLogin() { return call("cancelLogin", cancelLoginImpl, []); }
    function loginGemini(emailHint) { return call("loginGemini", loginGeminiImpl, [emailHint]); }
    function removeAccount(provider, idOrEmail) { return call("removeAccount", removeAccountImpl, [provider, idOrEmail]); }
    function addAccount(provider, credential, label) { return call("addAccount", addAccountImpl, [provider, credential, label]); }
}
