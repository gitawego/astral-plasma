import QtQuick
import QtQuick.Layouts
import Astral.Kernel 1.0

// AI app (`manifest.entry.dashboardTab` = "ai").
//
// Declared as a Component in `shell.qml` (one kernel registration, spec C.18). `ai` is the
// shell's live AI service, `shellState` carries the privacy setting and icon resolution, and
// settings writes go through `intents`.
Item {
    id: root

    property var ai: null
    property var shellState: null
    property var intents: null

    /// Design tokens from the host's ThemePort; empty objects keep bindings
    /// defined in the offscreen harness before injection.
    property var design: null
    readonly property var theme: design && design.theme ? design.theme : ({})
    readonly property var colors: design && design.colors ? design.colors : ({})

    implicitWidth: 940
    implicitHeight: 310

    property bool testMode: false
    property var testProviders: null
    property string testWarningLevel: "normal"
    property int activeProviderIndex: 0
    property string selectedAccountIdentity: ""
    // The port is the only source: an app cannot see `Config`, and the old
    // `typeof Config` guard made this permanently false.
    property bool privacyMode: root.shellState ? root.shellState.aiPrivacyMode !== false : true

    readonly property var providersList: {
        if (testMode && testProviders !== null) return testProviders;
        if (root.ai !== null && root.ai.providers) return root.ai.providers;
        return [];
    }

    readonly property string warningLevel: {
        if (testMode) return testWarningLevel;
        if (root.ai !== null && root.ai.warningLevel) return root.ai.warningLevel;
        return "normal";
    }

    readonly property bool isRefreshing: {
        if (root.ai !== null) return root.ai.isRefreshing;
        return false;
    }

    function formatTokenCount(n) {
        if (!n || n <= 0) return "0";
        if (n >= 1000000000) return (n / 1000000000).toFixed(1) + "B";
        if (n >= 1000000) return (n / 1000000).toFixed(1) + "M";
        if (n >= 1000) return (n / 1000).toFixed(1) + "k";
        return Math.round(n).toString();
    }

    function getProviderShortName(p) {
        if (!p) return "";
        const pid = (p.provider_id || p.provider || "").toLowerCase();
        if (pid === "gemini") return "Gemini";
        if (pid === "opencode-go" || pid === "opencode") return "OpenCode";
        if (pid === "zcode" || pid.indexOf("zcode") !== -1) return "ZCode";
        if (pid.indexOf("minimax") !== -1) return "MiniMax";
        if (pid.indexOf("xiaomi") !== -1 || pid.indexOf("mimo") !== -1) return "MiMo";
        if (pid.indexOf("deepseek") !== -1) return "DeepSeek";
        if (pid.indexOf("claude") !== -1 || pid.indexOf("anthropic") !== -1) return "Claude";
        if (pid.indexOf("openai") !== -1) return "OpenAI";
        return p.display_name || pid;
    }

    function getProviderIcon(p) {
        if (!p) return "auto_awesome";
        const pid = (p.provider_id || p.provider || "").toLowerCase();
        if (pid === "gemini") return "auto_awesome";
        if (pid.indexOf("zcode") !== -1) return "code";
        if (pid.indexOf("opencode") !== -1) return "terminal";
        if (pid.indexOf("minimax") !== -1) return "bolt";
        if (pid.indexOf("xiaomi") !== -1 || pid.indexOf("mimo") !== -1) return "smartphone";
        if (pid.indexOf("deepseek") !== -1) return "psychology";
        return "astroid";
    }

    function getProviderDiscoverySource(p) {
        if (!p) return "Config";
        const pid = (p.provider_id || p.provider || "").toLowerCase();
        if (pid === "gemini") return "Official Antigravity CLI (/usage)";
        if (pid === "minimax-cn") return "Pi Agent Sessions";
        if (pid === "opencode-go" || pid === "opencode") return "OpenCode & Pi Sessions";
        if (pid === "zcode" || pid.indexOf("zcode") !== -1) return "ZCode Config (~/.zcode)";
        if (pid.indexOf("mimo") !== -1 || pid.indexOf("xiaomi") !== -1) return "OMP Agent (~/.omp/agent)";
        return "Agent Tool Scanner";
    }

    function getProviderDiscoveryBadges(p) {
        if (!p) return "● Config";
        const pid = (p.provider_id || p.provider || "").toLowerCase();
        if (pid === "gemini") {
            return "● Antigravity CLI (/usage)   ● Desktop Keyring";
        }
        if (pid === "minimax-cn") {
            return "● Pi Agent Sessions (~/.pi/agent)   ● Session Logs";
        }
        if (pid === "opencode-go" || pid === "opencode") {
            return "● OpenCode Config (~/.config/opencode)   ● Pi Agent (~/.pi/agent)";
        }
        if (pid === "zcode" || pid.indexOf("zcode") !== -1) {
            return "● ZCode Rules (~/.zcode/v2)   ● ZCode Sessions (~/.zcode/cli)";
        }
        if (pid.indexOf("mimo") !== -1 || pid.indexOf("xiaomi") !== -1) {
            return "● OMP Agent Config (~/.omp/agent)";
        }
        return "● Local Config & Tool Scanner";
    }

    function maskIdentity(raw) {
        if (!raw) return "account";
        const str = String(raw).trim();
        const at = str.indexOf("@");
        if (at > 0) {
            const domain = str.substring(at);
            return "••••••••" + domain;
        }
        if (str.length > 4) {
            return str.substring(0, 2) + "••••••••";
        }
        return "••••••••";
    }

    function syncActiveTab() {
        if (!root.providersList || root.providersList.length === 0) return;
        const lastId = (root.ai !== null && root.ai.lastActiveProviderId)
            ? root.ai.lastActiveProviderId
            : "";
        if (lastId) {
            for (let i = 0; i < root.providersList.length; i++) {
                const pid = root.providersList[i].provider_id || root.providersList[i].provider;
                if (pid === lastId) {
                    root.activeProviderIndex = i;
                    return;
                }
            }
        }
        if (root.activeProviderIndex >= root.providersList.length) {
            root.activeProviderIndex = 0;
        }
    }

    onVisibleChanged: {
        if (visible) syncActiveTab();
    }

    onProvidersListChanged: {
        syncActiveTab();
    }

    Connections {
        target: root.ai
        function onLastActiveProviderIdChanged() {
            root.syncActiveTab();
        }
    }

    Connections {
        target: root.shellState
        function onAiPrivacyModeChanged() {
            if (root.shellState !== null) {
                root.privacyMode = root.shellState.aiPrivacyMode;
            }
        }
    }

    readonly property var currentProvider: (root.providersList && root.providersList.length > activeProviderIndex)
        ? root.providersList[activeProviderIndex]
        : null

    readonly property var activeAccount: {
        if (!currentProvider || !currentProvider.accounts) return null;
        const activeGemini = (root.ai !== null && root.ai.activeGeminiEmail) ? root.ai.activeGeminiEmail.toLowerCase() : "";
        if (activeGemini && (currentProvider.provider_id === "gemini" || currentProvider.provider === "gemini")) {
            for (let i = 0; i < currentProvider.accounts.length; i++) {
                if (currentProvider.accounts[i].identity.toLowerCase() === activeGemini || currentProvider.accounts[i].id === activeGemini) {
                    return currentProvider.accounts[i];
                }
            }
        }
        for (let i = 0; i < currentProvider.accounts.length; i++) {
            if (currentProvider.accounts[i].is_active) return currentProvider.accounts[i];
        }
        return currentProvider.accounts.length > 0 ? currentProvider.accounts[0] : null;
    }

    readonly property var selectedAccount: {
        if (!currentProvider || !currentProvider.accounts || currentProvider.accounts.length === 0) return null;
        if (selectedAccountIdentity) {
            for (let i = 0; i < currentProvider.accounts.length; i++) {
                if (currentProvider.accounts[i].identity === selectedAccountIdentity || currentProvider.accounts[i].id === selectedAccountIdentity) {
                    return currentProvider.accounts[i];
                }
            }
        }
        return activeAccount;
    }

    readonly property string providerErrorMessage: (currentProvider && currentProvider.error_message)
        ? currentProvider.error_message : ""
    readonly property bool hasProviderError: providerErrorMessage !== ""
        && (!currentWindows || currentWindows.length === 0)
    readonly property Item providerErrorBanner: providerErrorBannerItem
    readonly property Item selectedAccountHintItem: selectedAccountHintRow

    /// A selected account is a preview, not a switch. Only the active account has a
    /// quota read (the official CLI runs as the active account), so an inactive
    /// preview must never inherit the active account's windows.
    readonly property bool selectedAccountHasNoQuota: selectedAccount !== null
        && !selectedAccount.is_active
        && (!selectedAccount.windows || selectedAccount.windows.length === 0)
        && currentProvider && currentProvider.accounts && currentProvider.accounts.length > 0
        && !hasProviderError

    readonly property bool isPayAsYouGo: currentProvider !== null
        && !selectedAccountHasNoQuota
        && !hasProviderError
        && currentProvider.is_available !== false
        && (!currentWindows || currentWindows.length === 0)

    readonly property var currentWindows: {
        if (selectedAccount) {
            if (selectedAccount.windows && selectedAccount.windows.length > 0) {
                return selectedAccount.windows;
            }
            // The active account's meter is the provider's meter; a stale/absent
            // account copy falls back only for the account the CLI actually read.
            if (selectedAccount.is_active && currentProvider && currentProvider.windows) {
                return currentProvider.windows;
            }
            return [];
        }
        if (currentProvider && currentProvider.windows && currentProvider.windows.length > 0) {
            return currentProvider.windows;
        }
        return [];
    }

    /// One compact line for an account row, using whichever windows this account
    /// actually reports. A weekly-only free account must not disappear because the
    /// 5-hour field is null.
    function accountQuotaText(account) {
        if (!account) return "";
        const parts = [];
        const windows = account.windows || [];
        for (let i = 0; i < windows.length; i++) {
            const window = windows[i];
            if (!window || window.remaining_percent === undefined || window.remaining_percent === null)
                continue;
            const label = window.label === "5h" ? "5h" : (window.label === "weekly" ? "wk" : window.label);
            parts.push(label + " " + Math.round(window.remaining_percent) + "%");
        }
        if (parts.length === 0) {
            if (account.five_hour_remaining_percent !== undefined && account.five_hour_remaining_percent !== null)
                parts.push("5h " + Math.round(account.five_hour_remaining_percent) + "%");
            if (account.weekly_remaining_percent !== undefined && account.weekly_remaining_percent !== null)
                parts.push("wk " + Math.round(account.weekly_remaining_percent) + "%");
        }
        return parts.join(" · ");
    }

    function hasAccountQuota(account) {
        return accountQuotaText(account) !== "";
    }

    function formatResetTime(resetAtStr) {
        if (!resetAtStr || resetAtStr === "") return "";
        if (resetAtStr.indexOf("Total") !== -1 || resetAtStr.indexOf("in ") === 0) {
            return resetAtStr;
        }
        try {
            const targetMs = Date.parse(resetAtStr);
            if (isNaN(targetMs)) {
                return "Resets at " + resetAtStr.replace("T", " ").replace("Z", "").split(".")[0];
            }
            const diffSec = Math.floor((targetMs - Date.now()) / 1000);
            if (diffSec <= 0) return "Resetting soon";
            if (diffSec < 60) return "Resets in " + diffSec + "s";
            if (diffSec < 3600) return "Resets in " + Math.floor(diffSec / 60) + "m";
            if (diffSec < 86400) {
                const h = Math.floor(diffSec / 3600);
                const m = Math.floor((diffSec % 3600) / 60);
                return "Resets in " + h + "h " + (m < 10 ? "0" : "") + m + "m";
            }
            const d = Math.floor(diffSec / 86400);
            const remH = Math.floor((diffSec % 86400) / 3600);
            const targetDate = new Date(targetMs);
            const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
            const monthStr = months[targetDate.getMonth()];
            const dayStr = targetDate.getDate();
            const timeStr = (targetDate.getHours() < 10 ? "0" : "") + targetDate.getHours() + ":" + (targetDate.getMinutes() < 10 ? "0" : "") + targetDate.getMinutes();
            return "Resets in " + d + "d " + remH + "h (" + monthStr + " " + dayStr + ", " + timeStr + ")";
        } catch (e) {
            return "Resets at " + resetAtStr.replace("T", " ").replace("Z", "").split(".")[0];
        }
    }

    ColumnLayout {
        id: mainLayout
        anchors.fill: parent
        spacing: (theme.spaceMedium) ? theme.spaceMedium : 12

        // =====================================================================
        // 1. UNIFIED TOP NAVIGATION & TELEMETRY BAR (Hero Segmented Control)
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            implicitHeight: 36
            spacing: 10

            // Fluid Segmented Provider Capsule Bar
            Rectangle {
                implicitHeight: 34
                implicitWidth: providerChipsRow.implicitWidth + 8
                radius: (theme.radiusFull) ? theme.radiusFull : 17
                color: (colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.45) : Qt.rgba(255, 255, 255, 0.65)
                border.width: 1
                border.color: (colors.glassBorderSpecular)
                    ? Qt.alpha(colors.glassBorderSpecular, 0.35)
                    : Qt.rgba(1, 1, 1, 0.20)

                Row {
                    id: providerChipsRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 4
                    spacing: 4

                    Repeater {
                        model: root.providersList

                        Item {
                            id: chipDelegate
                            width: chipContent.implicitWidth + 20
                            height: 26

                            readonly property bool isSelected: index === root.activeProviderIndex
                            readonly property bool isHovered: chipMouse.containsMouse

                            Rectangle {
                                anchors.fill: parent
                                radius: (theme.radiusFull) ? theme.radiusFull : 13
                                color: isSelected 
                                    ? Qt.alpha(((colors.primary) ? colors.primary : "#9bcbfb"), 0.28)
                                    : (isHovered ? Qt.rgba(255, 255, 255, 0.12) : "transparent")
                                border.width: isSelected ? 1 : 0
                                border.color: (colors.primary) ? colors.primary : "#9bcbfb"

                                Behavior on color { ColorAnimation { duration: (theme.animExpressiveFastEffects !== undefined) ? theme.animExpressiveFastEffects : 150 } }
                                Behavior on border.color { ColorAnimation { duration: (theme.animExpressiveFastEffects !== undefined) ? theme.animExpressiveFastEffects : 150 } }

                                RowLayout {
                                    id: chipContent
                                    anchors.centerIn: parent
                                    spacing: 6

                                    ThemedIcon {
                                        source: root.shellState !== null
                                            ? root.shellState.providerIconUrl(modelData.provider_id || modelData.provider)
                                            : ""
                                        materialIcon: root.getProviderIcon(modelData)
                                        size: 15
                                        color: isSelected 
                                            ? ((colors.primary) ? colors.primary : "#9bcbfb")
                                            : ((colors.m3onSurface) ? colors.m3onSurface : "#e3e3e3")
                                    }

                                    Text {
                                        text: root.getProviderShortName(modelData)
                                        font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                        font.pixelSize: 12
                                        font.weight: isSelected ? Font.Bold : Font.DemiBold
                                        color: isSelected 
                                            ? ((colors.primary) ? colors.primary : "#9bcbfb")
                                            : ((colors.m3onSurface) ? colors.m3onSurface : "#e3e3e3")
                                        style: Text.Outline
                                        styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                    }

                                    // Compact Plan Badge
                                    Rectangle {
                                        visible: !!modelData.plan_type
                                        implicitWidth: planText.implicitWidth + 8
                                        implicitHeight: 15
                                        radius: (theme.radiusFull) ? theme.radiusFull : 7
                                        color: isSelected 
                                            ? Qt.alpha(((colors.primary) ? colors.primary : "#9bcbfb"), 0.30)
                                            : Qt.rgba(1, 1, 1, 0.12)

                                        Text {
                                            id: planText
                                            anchors.centerIn: parent
                                            text: modelData.plan_type ? modelData.plan_type.replace("Google AI ", "").replace(" Plan", "") : ""
                                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: isSelected 
                                                ? ((colors.primary) ? colors.primary : "#9bcbfb")
                                                : ((colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0")
                                            style: Text.Outline
                                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.activeProviderIndex = index;
                                    const pid = modelData.provider_id || modelData.provider;
                                    if (root.ai !== null && pid) {
                                        root.ai.lastActiveProviderId = pid;
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Global Prompt Cache Hit Rate Pill
            ActionPill {
                visible: (root.ai !== null && root.ai.cacheHitRate > 0)
                icon: "bolt"
                text: Math.round((root.ai !== null ? root.ai.cacheHitRate : 0)) + "% Cache Hit (" + root.formatTokenCount((root.ai !== null && root.ai.totalCachedTokens) ? root.ai.totalCachedTokens : 0) + " saved)"
                variant: "active"
                pill: true
                interactive: false
                fontPixelSize: 10
                fixedHeight: 26
                paddingHorizontal: 10
            }

            // Sync Refresh Button
            LiquidGlassButton {
                implicitWidth: 30
                implicitHeight: 30
                paddingHorizontal: 0
                paddingVertical: 0
                iconText: "refresh"
                iconSize: 15
                elevation: 2
                onClicked: {
                    if (root.ai !== null) {
                        root.ai.refresh(true);
                    }
                }
            }

            // AI Settings Button
            LiquidGlassButton {
                implicitWidth: 30
                implicitHeight: 30
                paddingHorizontal: 0
                paddingVertical: 0
                iconText: "settings"
                iconSize: 15
                elevation: 2
                onClicked: {
                    if (root.intents) {
                        root.intents.request("dashboard.close");
                        root.intents.request("settings.open", { page: "ai" });
                    }
                }
            }
        }

        // =====================================================================
        // 2. MAIN BENTO GRID (Dual-Card Surface)
        // =====================================================================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: (theme.spaceMedium) ? theme.spaceMedium : 12
            visible: root.currentProvider !== null

            // -----------------------------------------------------------------
            // LEFT CARD: Primary Model Quota & Limits (~56% width)
            // -----------------------------------------------------------------
            Card {
                Layout.fillWidth: true
                Layout.preferredWidth: 520
                Layout.minimumWidth: 460
                Layout.fillHeight: true
                radius: (theme.radiusGlassCard) ? theme.radiusGlassCard : 16
                padding: 16
                color: (colors.isDarkMode)
                    ? Qt.tint(Qt.rgba(0.03, 0.04, 0.07, 0.52), Qt.alpha(((colors.primary) ? colors.primary : "#9bcbfb"), 0.06))
                    : ((colors.glassCard) ? colors.glassCard : Qt.rgba(1, 1, 1, 0.50))
                border.color: (colors.glassBorderSpecular)
                    ? Qt.alpha(colors.glassBorderSpecular, 0.40)
                    : Qt.rgba(1, 1, 1, 0.25)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    // Card Header: Provider Identity & Origin
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        ThemedIcon {
                            source: (root.shellState !== null && root.currentProvider)
                                ? root.shellState.providerIconUrl(root.currentProvider.provider_id || root.currentProvider.provider)
                                : ""
                            materialIcon: root.getProviderIcon(root.currentProvider)
                            size: 24
                            color: (colors.primary) ? colors.primary : "#9bcbfb"
                        }

                        ColumnLayout {
                            spacing: 1
                            Layout.fillWidth: true

                            Text {
                                text: root.currentProvider ? root.currentProvider.display_name : ""
                                font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                color: (colors.m3onSurface) ? colors.m3onSurface : "#FFFFFF"
                                style: Text.Outline
                                styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                            }

                            Text {
                                text: root.getProviderDiscoverySource(root.currentProvider)
                                font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                font.pixelSize: 10
                                color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                                style: Text.Outline
                                styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                            }
                        }

                        // Plan Type Pill
                        ActionPill {
                            visible: !!(root.currentProvider && root.currentProvider.plan_type)
                            text: (root.currentProvider && root.currentProvider.plan_type) ? root.currentProvider.plan_type : ""
                            variant: "secondary"
                            fontPixelSize: 10
                            fixedHeight: 22
                            paddingHorizontal: 10
                            interactive: false
                        }
                    }

                    // A provider that answered without quota must explain itself,
                    // not render a blank card that looks healthy.
                    RowLayout {
                        id: providerErrorBannerItem
                        objectName: "providerErrorBanner"
                        Layout.fillWidth: true
                        spacing: 8
                        visible: root.hasProviderError

                        MaterialIcon {
                            text: "error"
                            size: 14
                            color: "#EF4444"
                            Layout.alignment: Qt.AlignTop
                        }

                        Text {
                            objectName: "providerErrorText"
                            Layout.fillWidth: true
                            text: root.providerErrorMessage
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 11
                            color: "#EF4444"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                            wrapMode: Text.WordWrap
                        }
                    }

                    // An inactive account is a preview, not a live read.
                    RowLayout {
                        id: selectedAccountHintRow
                        Layout.fillWidth: true
                        spacing: 8
                        visible: root.selectedAccountHasNoQuota

                        MaterialIcon {
                            text: "info"
                            size: 14
                            color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                        }

                        Text {
                            Layout.fillWidth: true
                            text: "Switch to this account to refresh its quota."
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 11
                            color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                            wrapMode: Text.WordWrap
                        }
                    }

                    // Quota Limit Windows Repeater
                    Repeater {
                        model: root.currentWindows

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            // Top: Label & Remaining %
                            RowLayout {
                                Layout.fillWidth: true

                                Text {
                                    text: {
                                        const l = (modelData.label || "").toLowerCase();
                                        if (l === "5h") return "5-Hour Rolling Limit";
                                        if (l === "weekly") return "Weekly Limit";
                                        if (l === "monthly") return "Monthly Limit";
                                        return modelData.label + " Limit";
                                    }
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: (colors.m3onSurface) ? colors.m3onSurface : "#FFFFFF"
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: Math.round(modelData.remaining_percent) + "% Remaining"
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: (modelData.remaining_percent < 20)
                                        ? "#EF4444"
                                        : ((modelData.remaining_percent <= 50) ? "#F59E0B" : ((colors.primary) ? colors.primary : "#9bcbfb"))
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                }
                            }

                            // Middle: Sleek Rounded Level Bar
                            Rectangle {
                                Layout.fillWidth: true
                                height: 8
                                radius: 4
                                color: (colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.45) : Qt.rgba(0, 0, 0, 0.12)
                                border.width: 1
                                border.color: Qt.rgba(255, 255, 255, 0.08)

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: Math.max(4, parent.width * Math.min(1.0, Math.max(0.0, modelData.remaining_percent / 100.0)))
                                    radius: 4
                                    color: (modelData.remaining_percent < 20)
                                        ? "#EF4444"
                                        : ((modelData.remaining_percent <= 50) ? "#F59E0B" : ((colors.primary) ? colors.primary : "#9bcbfb"))

                                    Behavior on width {
                                        NumberAnimation {
                                            duration: (theme.animExpressiveFastSpatial !== undefined) ? theme.animExpressiveFastSpatial : 350
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: (theme.curveExpressiveFastSpatial) ? theme.curveExpressiveFastSpatial : [0.42, 1.67, 0.21, 0.9, 1.0, 1.0]
                                        }
                                    }
                                }
                            }

                            // Bottom: Humanized Reset Time & Used %
                            RowLayout {
                                Layout.fillWidth: true

                                Text {
                                    text: root.formatResetTime(modelData.reset_at)
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 10
                                    color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: Math.round(modelData.used_percent) + "% used"
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 10
                                    color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                }
                            }
                        }
                    }

                    // Prompt Cache Efficiency Strip (when provider has cache_stats)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        visible: !!(root.currentProvider && root.currentProvider.cache_stats)

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                text: "Prompt Cache Efficiency"
                                font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: (colors.m3onSurface) ? colors.m3onSurface : "#FFFFFF"
                                style: Text.Outline
                                styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: (root.currentProvider && root.currentProvider.cache_stats)
                                    ? (root.currentProvider.cache_stats.cache_hit_rate_percent.toFixed(1) + "% Hit Rate")
                                    : ""
                                font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: "#10B981"
                                style: Text.Outline
                                styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 6
                            radius: 3
                            color: (colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.45) : Qt.rgba(0, 0, 0, 0.12)
                            border.width: 1
                            border.color: Qt.rgba(255, 255, 255, 0.08)

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: (root.currentProvider && root.currentProvider.cache_stats)
                                    ? Math.max(4, parent.width * Math.min(1.0, root.currentProvider.cache_stats.cache_hit_rate_percent / 100.0))
                                    : 0
                                radius: 3
                                color: "#10B981"
                            }
                        }

                        Text {
                            text: (root.currentProvider && root.currentProvider.cache_stats)
                                ? (root.formatTokenCount(root.currentProvider.cache_stats.cached_tokens) + " tokens saved from prompt cache")
                                : ""
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 10
                            color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }

            // -----------------------------------------------------------------
            // RIGHT CARD: Contextual Intelligence Hub (~44% width)
            // -----------------------------------------------------------------
            Card {
                Layout.preferredWidth: 410
                Layout.minimumWidth: 360
                Layout.maximumWidth: 440
                Layout.fillWidth: false
                Layout.fillHeight: true
                radius: (theme.radiusGlassCard) ? theme.radiusGlassCard : 16
                padding: 16
                color: (colors.isDarkMode)
                    ? Qt.tint(Qt.rgba(0.03, 0.04, 0.07, 0.52), Qt.alpha(((colors.primary) ? colors.primary : "#9bcbfb"), 0.06))
                    : ((colors.glassCard) ? colors.glassCard : Qt.rgba(1, 1, 1, 0.50))
                border.color: (colors.glassBorderSpecular)
                    ? Qt.alpha(colors.glassBorderSpecular, 0.40)
                    : Qt.rgba(1, 1, 1, 0.25)

                // -------------------------------------------------------------
                // CASE A: Multi-Account Management (e.g. Gemini with 3 accounts)
                // -------------------------------------------------------------
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 8
                    visible: !!(root.currentProvider && root.currentProvider.accounts && root.currentProvider.accounts.length >= 1)

                    // Header
                    RowLayout {
                        Layout.fillWidth: true

                        MaterialIcon {
                            text: "manage_accounts"
                            size: 18
                            color: (colors.primary) ? colors.primary : "#9bcbfb"
                        }

                        Text {
                            text: "Connected Profiles"
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: (colors.m3onSurface) ? colors.m3onSurface : "#FFFFFF"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                        }

                        ActionPill {
                            text: ((root.currentProvider && root.currentProvider.accounts) ? root.currentProvider.accounts.length : 0) + " Accounts"
                            variant: "info"
                            fontPixelSize: 9
                            fixedHeight: 20
                            paddingHorizontal: 8
                            interactive: false
                        }

                        Item { Layout.fillWidth: true }

                        ActionPill {
                            id: privacyToggleBtn
                            icon: root.privacyMode ? "visibility_off" : "visibility"
                            text: root.privacyMode ? "Masked" : "Visible"
                            variant: root.privacyMode ? "secondary" : "active"
                            fontPixelSize: 9
                            fixedHeight: 20
                            paddingHorizontal: 8
                            onClicked: {
                                const nextVal = !root.privacyMode;
                                if (root.intents) {
                                    root.intents.request("ai.privacyMode", { enabled: nextVal });
                                }
                                root.privacyMode = nextVal;
                            }
                        }

                        ActionPill {
                            text: "Manage"
                            icon: "settings"
                            variant: "secondary"
                            fontPixelSize: 9
                            fixedHeight: 20
                            paddingHorizontal: 8
                            onClicked: {
                                if (root.intents) {
                                    root.intents.request("dashboard.close");
                                    root.intents.request("settings.open", { page: "ai" });
                                }
                            }
                        }
                    }

                    // Accounts List
                    Repeater {
                        model: (root.currentProvider && root.currentProvider.accounts) ? root.currentProvider.accounts : []

                        Item {
                            Layout.fillWidth: true
                            implicitHeight: 38

                            readonly property bool isAccountActive: (root.ai !== null && root.ai.activeGeminiEmail)
                                ? (modelData.identity.toLowerCase() === root.ai.activeGeminiEmail.toLowerCase() || modelData.id === root.ai.activeGeminiEmail)
                                : modelData.is_active
                            readonly property bool isHovered: accMouse.containsMouse

                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                color: isAccountActive 
                                    ? Qt.tint(
                                        (colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.40) : Qt.rgba(255, 255, 255, 0.50),
                                        Qt.alpha(((colors.primary) ? colors.primary : "#9bcbfb"), 0.22)
                                      )
                                    : (isHovered 
                                        ? ((colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.40) : Qt.rgba(255, 255, 255, 0.35))
                                        : ((colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.25) : Qt.rgba(255, 255, 255, 0.20)))
                                border.width: 1
                                border.color: isAccountActive 
                                    ? ((colors.primary) ? colors.primary : "#9bcbfb")
                                    : (isHovered 
                                        ? ((colors.glassBorderSpecular) ? colors.glassBorderSpecular : Qt.rgba(1, 1, 1, 0.25))
                                        : Qt.rgba(1, 1, 1, 0.08))

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    // Profile Avatar Glyph
                                    Rectangle {
                                        width: 22
                                        height: 22
                                        radius: 11
                                        color: isAccountActive 
                                            ? Qt.alpha(((colors.primary) ? colors.primary : "#9bcbfb"), 0.25)
                                            : Qt.rgba(1, 1, 1, 0.08)

                                        MaterialIcon {
                                            anchors.centerIn: parent
                                            text: isAccountActive ? "person" : "account_circle"
                                            size: 14
                                            color: isAccountActive 
                                                ? ((colors.primary) ? colors.primary : "#9bcbfb")
                                                : ((colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0")
                                        }
                                    }

                                    // Identity Email & Friendly Profile Name
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1

                                        Text {
                                            text: (root.privacyMode && !isHovered)
                                                ? root.maskIdentity(modelData.identity || modelData.id)
                                                : (modelData.identity || modelData.id)
                                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                            font.pixelSize: 11
                                            font.weight: isAccountActive ? Font.Bold : Font.Normal
                                            color: isAccountActive 
                                                ? ((colors.m3onSurface) ? colors.m3onSurface : "#FFFFFF")
                                                : ((colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0")
                                            style: Text.Outline
                                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            visible: !!(modelData.label && modelData.label !== modelData.identity)
                                            text: (root.privacyMode && !isHovered) ? "••••••••" : modelData.label
                                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                            font.pixelSize: 9
                                            font.weight: Font.Normal
                                            color: (colors.m3onSurfaceVariant) ? Qt.alpha(colors.m3onSurfaceVariant, 0.75) : Qt.rgba(1, 1, 1, 0.5)
                                            style: Text.Outline
                                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    // Quota Preview Badge. Missing values are omitted;
                                    // they are never rendered as 0%.
                                    Text {
                                        objectName: "accountQuotaText"
                                        visible: root.hasAccountQuota(modelData)
                                        text: root.accountQuotaText(modelData)
                                        font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        color: {
                                            const windows = modelData.windows || [];
                                            let remaining = 100.0;
                                            for (let i = 0; i < windows.length; i++) {
                                                if (windows[i] && windows[i].remaining_percent !== undefined)
                                                    remaining = Math.min(remaining, windows[i].remaining_percent);
                                            }
                                            if (windows.length === 0) {
                                                if (modelData.five_hour_remaining_percent !== undefined && modelData.five_hour_remaining_percent !== null)
                                                    remaining = Math.min(remaining, modelData.five_hour_remaining_percent);
                                                if (modelData.weekly_remaining_percent !== undefined && modelData.weekly_remaining_percent !== null)
                                                    remaining = Math.min(remaining, modelData.weekly_remaining_percent);
                                            }
                                            return (remaining < 20)
                                                ? "#EF4444"
                                                : ((remaining <= 50) ? "#F59E0B" : ((colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"));
                                        }
                                        style: Text.Outline
                                        styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                    }

                                    // Status Badge / Action
                                    ActionPill {
                                        text: isAccountActive ? "Active" : "Switch"
                                        variant: isAccountActive ? "active" : (isHovered ? "primary" : "secondary")
                                        fontPixelSize: 9
                                        fixedHeight: 20
                                        paddingHorizontal: 8
                                        interactive: false
                                    }
                                }
                            }

                            // Hover Tooltip for exact account identity and label
                            Rectangle {
                                z: 200
                                visible: isHovered
                                anchors.bottom: parent.top
                                anchors.bottomMargin: 4
                                anchors.left: parent.left
                                anchors.leftMargin: 20
                                implicitWidth: tipRow.implicitWidth + 16
                                implicitHeight: 22
                                radius: 6
                                color: (colors.isDarkMode) ? Qt.rgba(0.08, 0.09, 0.12, 0.96) : Qt.rgba(0.96, 0.96, 0.98, 0.96)
                                border.width: 1
                                border.color: (colors.glassBorderSpecular) ? colors.glassBorderSpecular : Qt.rgba(1, 1, 1, 0.25)

                                RowLayout {
                                    id: tipRow
                                    anchors.centerIn: parent
                                    spacing: 6

                                    MaterialIcon {
                                        text: "badge"
                                        size: 11
                                        color: (colors.primary) ? colors.primary : "#9bcbfb"
                                    }

                                    Text {
                                        text: (modelData.label ? (modelData.label + " : ") : "") + (modelData.identity || modelData.id)
                                        font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        color: (colors.m3onSurface) ? colors.m3onSurface : "#FFFFFF"
                                    }
                                }
                            }

                            MouseArea {
                                id: accMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selectedAccountIdentity = modelData.identity || modelData.id;
                                    if (root.ai !== null) {
                                        root.ai.switchGeminiAccount(modelData.identity || modelData.id);
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Discovery Telemetry Footer
                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: Qt.rgba(1, 1, 1, 0.08)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: "Discovered via"
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 10
                            color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                        }

                        Text {
                            text: root.getProviderDiscoveryBadges(root.currentProvider)
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            color: (colors.primary) ? colors.primary : "#9bcbfb"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                    }
                }

                // -------------------------------------------------------------
                // CASE B: Prompt Cache Analytics (when no multiple accounts, e.g. MiniMax)
                // -------------------------------------------------------------
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10
                    visible: !!(root.currentProvider && (!root.currentProvider.accounts || root.currentProvider.accounts.length === 0))

                    // Header
                    RowLayout {
                        Layout.fillWidth: true

                        MaterialIcon {
                            text: "bolt"
                            size: 18
                            color: "#10B981"
                        }

                        Text {
                            text: "Session Cache Breakdown"
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: (colors.m3onSurface) ? colors.m3onSurface : "#FFFFFF"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                        }

                        Item { Layout.fillWidth: true }

                        ActionPill {
                            text: (root.currentProvider && root.currentProvider.cache_stats)
                                ? (root.currentProvider.cache_stats.cache_hit_rate_percent.toFixed(1) + "% Hit Rate")
                                : "0% Hit Rate"
                            variant: "active"
                            fontPixelSize: 9
                            fixedHeight: 20
                            paddingHorizontal: 8
                            interactive: false
                        }
                    }

                    // 3-Metric Hero Bento Grid
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        // Cached Tokens
                        Rectangle {
                            Layout.fillWidth: true
                            height: 60
                            radius: 10
                            color: Qt.tint(
                                (colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.40) : Qt.rgba(255, 255, 255, 0.50),
                                Qt.rgba(16/255, 185/255, 129/255, 0.18)
                            )
                            border.width: 1
                            border.color: Qt.rgba(16/255, 185/255, 129/255, 0.35)

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 2
                                Text {
                                    text: (root.currentProvider && root.currentProvider.cache_stats)
                                        ? root.formatTokenCount(root.currentProvider.cache_stats.cached_tokens)
                                        : "0"
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    color: "#10B981"
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                    Layout.alignment: Qt.AlignHCenter
                                }
                                Text {
                                    text: "Cached"
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 10
                                    color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                    Layout.alignment: Qt.AlignHCenter
                                }
                            }
                        }

                        // Uncached Input Tokens
                        Rectangle {
                            Layout.fillWidth: true
                            height: 60
                            radius: 10
                            color: Qt.tint(
                                (colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.40) : Qt.rgba(255, 255, 255, 0.50),
                                Qt.rgba(245/255, 158/255, 11/255, 0.18)
                            )
                            border.width: 1
                            border.color: Qt.rgba(245/255, 158/255, 11/255, 0.35)

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 2
                                Text {
                                    text: (root.currentProvider && root.currentProvider.cache_stats)
                                        ? root.formatTokenCount(root.currentProvider.cache_stats.uncached_input_tokens)
                                        : "0"
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    color: "#F59E0B"
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                    Layout.alignment: Qt.AlignHCenter
                                }
                                Text {
                                    text: "Uncached"
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 10
                                    color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                    Layout.alignment: Qt.AlignHCenter
                                }
                            }
                        }

                        // Output Tokens
                        Rectangle {
                            Layout.fillWidth: true
                            height: 60
                            radius: 10
                            color: Qt.tint(
                                (colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.40) : Qt.rgba(255, 255, 255, 0.50),
                                Qt.rgba(96/255, 165/255, 250/255, 0.18)
                            )
                            border.width: 1
                            border.color: Qt.rgba(96/255, 165/255, 250/255, 0.35)

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 2
                                Text {
                                    text: (root.currentProvider && root.currentProvider.cache_stats)
                                        ? root.formatTokenCount(root.currentProvider.cache_stats.output_tokens)
                                        : "0"
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    color: (colors.primary) ? colors.primary : "#9bcbfb"
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                    Layout.alignment: Qt.AlignHCenter
                                }
                                Text {
                                    text: "Output"
                                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                    font.pixelSize: 10
                                    color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                                    style: Text.Outline
                                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                                    Layout.alignment: Qt.AlignHCenter
                                }
                            }
                        }
                    }

                    // Dual-Tone Ratio Gauge
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Rectangle {
                            Layout.fillWidth: true
                            height: 8
                            radius: 4
                            color: (colors.isDarkMode) ? Qt.rgba(0, 0, 0, 0.45) : Qt.rgba(0, 0, 0, 0.12)
                            border.width: 1
                            border.color: Qt.rgba(255, 255, 255, 0.08)

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: (root.currentProvider && root.currentProvider.cache_stats)
                                    ? Math.max(4, parent.width * Math.min(1.0, root.currentProvider.cache_stats.cache_hit_rate_percent / 100.0))
                                    : 0
                                radius: 4
                                color: "#10B981"
                            }
                        }

                        Text {
                            text: "Prompt Cache Ratio: " + ((root.currentProvider && root.currentProvider.cache_stats) ? root.currentProvider.cache_stats.cache_hit_rate_percent.toFixed(1) + "%" : "0%") + " efficiency"
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 10
                            color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Discovery Telemetry Footer
                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: Qt.rgba(1, 1, 1, 0.08)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: "Discovered via"
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 10
                            color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                        }

                        Text {
                            text: root.getProviderDiscoveryBadges(root.currentProvider)
                            font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            color: (colors.primary) ? colors.primary : "#9bcbfb"
                            style: Text.Outline
                            styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // =====================================================================
        // 3. EMPTY STATE (When no providers detected)
        // =====================================================================
        Card {
            Layout.fillWidth: true
            Layout.preferredHeight: 140
            radius: (theme.radiusGlassCard) ? theme.radiusGlassCard : 16
            color: (colors.isDarkMode)
                ? Qt.tint(Qt.rgba(0.03, 0.04, 0.07, 0.52), Qt.alpha(((colors.primary) ? colors.primary : "#9bcbfb"), 0.06))
                : ((colors.glassCard) ? colors.glassCard : Qt.rgba(1, 1, 1, 0.50))
            visible: Boolean(!root.providersList || root.providersList.length === 0)
            padding: 20

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 8

                MaterialIcon {
                    Layout.alignment: Qt.AlignHCenter
                    text: "cloud_off"
                    size: 32
                    color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "No AI Providers or Coding Plans Detected"
                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    color: (colors.m3onSurface) ? colors.m3onSurface : "#FFFFFF"
                    style: Text.Outline
                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Authenticate in CLI agents ('agy auth login' / 'pi' / 'opencode') or configure credentials in Settings."
                    font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                    font.pixelSize: 11
                    color: (colors.m3onSurfaceVariant) ? colors.m3onSurfaceVariant : "#a0a0a0"
                    style: Text.Outline
                    styleColor: (colors.glassTextHalo) ? colors.glassTextHalo : Qt.rgba(0, 0, 0, 0.62)
                }

                ActionPill {
                    Layout.alignment: Qt.AlignHCenter
                    icon: "settings"
                    text: "Configure AI Providers"
                    variant: "primary"
                    fontPixelSize: 10
                    fixedHeight: 26
                    paddingHorizontal: 14
                    onClicked: {
                        root.intents && root.intents.request("settings.open", { page: "ai" });
                    }
                }
            }
        }
    }
}
