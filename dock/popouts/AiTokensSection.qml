import QtQuick
import QtQuick.Layouts
import "../../modules/Astral/Kernel/theme"
import "../../modules/Astral/Kernel/components"
import "../../modules/Astral/Kernel/services"
import "../../modules/Astral/Kernel/config"
import Astral.Kernel.Host 1.0

Item {
    id: root

    implicitWidth: 320
    implicitHeight: (mainLayout.implicitHeight || 0) + ((typeof Theme !== "undefined" && Theme.padLarge !== undefined) ? Theme.padLarge : 16) * 2

    property bool testMode: false
    property var testProviders: null
    property string testWarningLevel: "normal"
    property int activeProviderIndex: 0

    readonly property var providersList: {
        if (testMode && testProviders !== null) return testProviders;
        if (typeof AiPort !== "undefined" && AiPort.providers) return AiPort.providers;
        return [];
    }

    readonly property string warningLevel: {
        if (testMode) return testWarningLevel;
        if (typeof AiPort !== "undefined" && AiPort.warningLevel) return AiPort.warningLevel;
        return "normal";
    }

    readonly property int providerErrorCount: {
        let count = 0;
        const list = providersList || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].error_message) count++;
        }
        return count;
    }

    // The subtitle must never claim health while a provider is failing to authenticate.
    readonly property string statusText: {
        if (warningLevel === "critical") return "Critical Quota Alert (>= 95%)";
        if (warningLevel === "warning") return "Quota Warning (>= 80%)";
        if (providerErrorCount > 0) {
            return providerErrorCount === 1
                ? "1 provider needs attention"
                : providerErrorCount + " providers need attention";
        }
        return "All Quotas Healthy";
    }

    readonly property color statusColor: {
        if (warningLevel === "critical") return "#E05353";
        if (warningLevel === "warning" || providerErrorCount > 0) return "#F59E0B";
        return Colors.m3onSurfaceVariant;
    }

    readonly property bool isRefreshing: {
        if (typeof AiPort !== "undefined") return AiPort.isRefreshing;
        return false;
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

    function syncActiveTab() {
        if (!root.providersList || root.providersList.length === 0) return;
        const lastId = (typeof AiPort !== "undefined" && AiPort.lastActiveProviderId)
            ? AiPort.lastActiveProviderId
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
        target: (typeof AiTokenService !== "undefined") ? AiTokenService : null
        function onLastActiveProviderIdChanged() {
            root.syncActiveTab();
        }
    }

    readonly property var currentProvider: (root.providersList && root.providersList.length > activeProviderIndex)
        ? root.providersList[activeProviderIndex]
        : null

    property string selectedAccountIdentity: ""

    readonly property var activeAccount: {
        if (!currentProvider || !currentProvider.accounts) return null;
        const activeGemini = (typeof AiPort !== "undefined" && AiPort.activeGeminiEmail) ? AiPort.activeGeminiEmail.toLowerCase() : "";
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
    readonly property Item payAsYouGoItem: payAsYouGoRow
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
        anchors.margins: 0
        spacing: Theme.spaceMedium

        // Header: Title & Rescan
        RowLayout {
            Layout.fillWidth: true

            MaterialIcon {
                text: "auto_awesome"
                size: 20
                color: (root.warningLevel === "critical")
                    ? "#E05353"
                    : ((root.warningLevel === "warning") ? "#F59E0B" : Colors.primary)
            }

            ColumnLayout {
                spacing: 1
                Layout.fillWidth: true

                Text {
                    text: "AI Token Quotas"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontTitleSmall
                    font.weight: Font.Bold
                    color: Colors.m3onSurface
                }

                Text {
                    objectName: "quotaStatusText"
                    text: root.statusText
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: root.statusColor
                }
            }

            // Rescan / Refresh Button
            Rectangle {
                width: 28
                height: 28
                radius: 14
                color: rescanHover.containsMouse ? Qt.rgba(1.0, 1.0, 1.0, 0.16) : Qt.rgba(1.0, 1.0, 1.0, 0.06)
                border.color: (typeof Colors !== "undefined" && Colors.glassBorderSpecular)
                    ? Qt.alpha(Colors.glassBorderSpecular, 0.25)
                    : Qt.rgba(1.0, 1.0, 1.0, 0.12)
                border.width: 1

                MaterialIcon {
                    id: refreshIcon
                    anchors.centerIn: parent
                    text: "refresh"
                    size: 16
                    color: Colors.m3onSurface

                    RotationAnimation on rotation {
                        running: root.isRefreshing
                        from: 0
                        to: 360
                        duration: 800
                        loops: Animation.Infinite
                    }
                }

                MouseArea {
                    id: rescanHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (typeof AiPort !== "undefined") {
                            AiPort.refresh(true);
                        }
                    }
                }
            }

            // Open Copilot Button
            Rectangle {
                width: 28
                height: 28
                radius: 14
                color: copilotHover.containsMouse ? Qt.rgba(1.0, 1.0, 1.0, 0.16) : Qt.rgba(1.0, 1.0, 1.0, 0.06)
                border.color: (typeof Colors !== "undefined" && Colors.glassBorderSpecular)
                    ? Qt.alpha(Colors.glassBorderSpecular, 0.25)
                    : Qt.rgba(1.0, 1.0, 1.0, 0.12)
                border.width: 1

                MaterialIcon {
                    anchors.centerIn: parent
                    text: "chat"
                    size: 15
                    color: Colors.primary
                }

                MouseArea {
                    id: copilotHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Config.closeBottomPopout();
                        Config.openAssistant();
                    }
                }
            }

            // Open DSH Web: the DeepSeek Harness UI, right beside the Copilot
            // button. The mark is themed with the palette accent (monochrome),
            // never the brand blue, so it sits in the theme's design language.
            Rectangle {
                id: dshWebButton
                width: 28
                height: 28
                radius: 14
                // While our web UI is on screen the button keeps the tinted active
                // fill, so the icon reports the state it launched.
                color: {
                    const open = (typeof DshWebService !== "undefined") && DshWebService.windowOpen;
                    if (dshWebHover.containsMouse) return Qt.rgba(1.0, 1.0, 1.0, 0.16);
                    if (open) return Qt.alpha(Colors.primary, 0.18);
                    return Qt.rgba(1.0, 1.0, 1.0, 0.06);
                }
                border.color: (typeof Colors !== "undefined" && Colors.glassBorderSpecular)
                    ? Qt.alpha(Colors.glassBorderSpecular, 0.25)
                    : Qt.rgba(1.0, 1.0, 1.0, 0.12)
                border.width: 1

                ThemedIcon {
                    anchors.centerIn: parent
                    source: Qt.resolvedUrl("../../modules/Astral/Kernel/theme/assets/icons/deepseek.svg")
                    forceColorize: true
                    size: 15
                    color: {
                        if (typeof DshWebService === "undefined") return Colors.primary;
                        return DshWebService.failed ? Colors.error : Colors.primary;
                    }
                }

                // Running dot: the same "this is live" mark the dock uses. It
                // shows when the server answers or its window is already up.
                Rectangle {
                    visible: (typeof DshWebService !== "undefined") && DshWebService.live
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    // Inset so the 5px dot sits fully inside the 28px circle.
                    anchors.rightMargin: 4
                    anchors.bottomMargin: 4
                    width: 5
                    height: 5
                    radius: 2.5
                    color: (typeof DshWebService !== "undefined" && DshWebService.failed)
                        ? Colors.error
                        : Colors.primary
                }

                MouseArea {
                    id: dshWebHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Config.closeBottomPopout();
                        if (typeof DshWebService !== "undefined") DshWebService.open();
                    }
                }
            }

            // Stop DSH: only exists while Astral owns the server it started, so
            // the button reports real ownership, never a guess. A dsh the user
            // runs in a terminal is theirs; this never appears for it.
            Rectangle {
                visible: (typeof DshWebService !== "undefined") && DshWebService.canStop
                width: 28
                height: 28
                radius: 14
                color: dshStopHover.containsMouse ? Qt.rgba(1.0, 1.0, 1.0, 0.16) : Qt.rgba(1.0, 1.0, 1.0, 0.06)
                border.color: (typeof Colors !== "undefined" && Colors.glassBorderSpecular)
                    ? Qt.alpha(Colors.glassBorderSpecular, 0.25)
                    : Qt.rgba(1.0, 1.0, 1.0, 0.12)
                border.width: 1

                MaterialIcon {
                    anchors.centerIn: parent
                    text: "stop_circle"
                    size: 15
                    color: dshStopHover.containsMouse ? Colors.error : Colors.m3onSurfaceVariant
                }

                MouseArea {
                    id: dshStopHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (typeof DshWebService === "undefined") return;
                        if (!DshWebService.canStop) return;   // not ours to stop
                        DshWebService.stopServer();
                    }
                }
            }
        }

        // Horizontal Segmented Provider Tabs (Responsive Chip Bar for 2, 3, 4, 5+ providers)
        SmoothFlickable {
            id: providerFlickable
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            visible: root.providersList.length > 1
            contentWidth: providerTabRow.implicitWidth
            contentHeight: height
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Row {
                id: providerTabRow
                spacing: 6

                Repeater {
                    model: root.providersList
                    delegate: Rectangle {
                        id: tabChip
                        required property var modelData
                        required property int index

                        readonly property bool isSelected: root.activeProviderIndex === index
                        readonly property bool hasWarning: {
                            for (let i = 0; i < (modelData.windows || []).length; i++) {
                                if (modelData.windows[i].used_percent >= (typeof Config !== "undefined" ? Config.aiWarningThreshold : 80)) {
                                    return true;
                                }
                            }
                            return false;
                        }

                        height: 28
                        implicitWidth: tabRow.implicitWidth + 18
                        radius: 14
                        color: isSelected
                            ? (hasWarning ? Qt.alpha("#F59E0B", 0.30) : Colors.primary)
                            : (tabHover.containsMouse ? Qt.rgba(1.0, 1.0, 1.0, 0.14) : Qt.rgba(1.0, 1.0, 1.0, 0.06))
                        border.color: isSelected
                            ? (hasWarning ? "#F59E0B" : Colors.primary)
                            : (tabHover.containsMouse ? Qt.alpha(Colors.glassBorderSpecular, 0.40) : Qt.rgba(1.0, 1.0, 1.0, 0.12))
                        border.width: 1

                        RowLayout {
                            id: tabRow
                            anchors.centerIn: parent
                            spacing: 5

                            ThemedIcon {
                                source: (typeof Config !== "undefined" && typeof Config.providerIconUrl === "function") ? Config.providerIconUrl(modelData.provider_id || modelData.provider) : ""
                                materialIcon: root.getProviderIcon(modelData)
                                size: 14
                                color: isSelected
                                    ? (hasWarning ? "#F59E0B" : Colors.textOnPrimary)
                                    : (tabHover.containsMouse ? Colors.primary : Colors.m3onSurfaceVariant)
                            }

                            Text {
                                text: root.getProviderShortName(modelData)
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: isSelected ? Font.Bold : Font.Normal
                                color: isSelected
                                    ? (hasWarning ? "#F59E0B" : Colors.textOnPrimary)
                                    : Colors.m3onSurface
                            }

                            Rectangle {
                                visible: hasWarning
                                width: 6
                                height: 6
                                radius: 3
                                color: "#F59E0B"
                            }
                        }

                        MouseArea {
                            id: tabHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.activeProviderIndex = index;
                                const pid = modelData.provider_id || modelData.provider;
                                if (typeof AiPort !== "undefined" && pid) {
                                    AiPort.lastActiveProviderId = pid;
                                }
                            }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // Unified Provider Card: Combines Brand, Plan, Account, and Quotas
        // =====================================================================
        Rectangle {
            id: providerCard
            Layout.fillWidth: true
            radius: Theme.radiusMedium
            color: (typeof Colors !== "undefined" && Colors.isDarkMode)
                ? Qt.rgba(1.0, 1.0, 1.0, 0.05)
                : Qt.rgba(0.0, 0.0, 0.0, 0.04)
            border.color: (typeof Colors !== "undefined" && Colors.glassBorderSpecular)
                ? Qt.alpha(Colors.glassBorderSpecular, Colors.isDarkMode ? 0.25 : 0.40)
                : Qt.rgba(1.0, 1.0, 1.0, 0.15)
            border.width: 1
            visible: root.currentProvider !== null
            implicitHeight: providerCardCol.implicitHeight + 24

            ColumnLayout {
                id: providerCardCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 12

                // 1. Provider Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ThemedIcon {
                        source: (typeof Config !== "undefined" && typeof Config.providerIconUrl === "function" && root.currentProvider) ? Config.providerIconUrl(root.currentProvider.provider_id || root.currentProvider.provider) : ""
                        materialIcon: root.getProviderIcon(root.currentProvider)
                        size: 20
                        color: Colors.primary
                    }

                    Text {
                        text: root.currentProvider ? root.currentProvider.display_name : ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        color: Colors.m3onSurface
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }

                    ActionPill {
                        visible: root.currentProvider && !!root.currentProvider.plan_type
                        text: root.currentProvider ? (root.currentProvider.plan_type || "") : ""
                        variant: "active"
                        pill: true
                        interactive: false
                        fontPixelSize: 10
                        fixedHeight: 18
                        paddingHorizontal: 8
                    }
                }

                // 2. Active Account Email in CLI session
                RowLayout {
                    visible: root.currentProvider && (root.currentProvider.account_email || root.currentProvider.account_name)
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        color: "#10B981"
                    }

                    Text {
                        text: "Active in CLI: " + ((root.currentProvider && (root.currentProvider.provider_id === "gemini" || root.currentProvider.provider === "gemini") && typeof AiPort !== "undefined" && AiPort.activeGeminiEmail) ? AiPort.activeGeminiEmail : (root.currentProvider ? (root.currentProvider.account_email || root.currentProvider.account_name || "") : ""))
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: Colors.m3onSurfaceVariant
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                }

                // 3. Gemini Account Switcher & Manager
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    visible: root.currentProvider && (root.currentProvider.provider_id === "gemini" || root.currentProvider.provider === "gemini") && root.currentProvider.accounts && root.currentProvider.accounts.length >= 1

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: Theme.borderSubtle
                        opacity: 0.35
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "Configured Accounts:"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            color: Colors.m3onSurfaceVariant
                        }

                        Item { Layout.fillWidth: true }

                        // Manage in Settings button
                        ActionPill {
                            icon: "settings"
                            text: "Manage"
                            variant: "secondary"
                            fontPixelSize: 9
                            fixedHeight: 20
                            paddingHorizontal: 8
                            spacing: 3
                            onClicked: {
                                if (typeof Config !== "undefined") {
                                    Config.activeSettingsPage = "ai";
                                    Config.settingsVisible = true;
                                }
                            }
                        }
                    }

                    Repeater {
                        model: (root.currentProvider && root.currentProvider.accounts) ? root.currentProvider.accounts : []
                        delegate: Rectangle {
                            id: accRow
                            required property var modelData

                            readonly property bool isAccountActive: (typeof AiPort !== "undefined" && AiPort.activeGeminiEmail)
                                ? (modelData.identity.toLowerCase() === AiPort.activeGeminiEmail.toLowerCase() || modelData.id === AiPort.activeGeminiEmail)
                                : modelData.is_active

                            readonly property bool isSelected: root.selectedAccount
                                ? (root.selectedAccount.identity === modelData.identity || root.selectedAccount.id === modelData.id)
                                : isAccountActive

                            Layout.fillWidth: true
                            height: 28
                            radius: 6
                            color: isSelected
                                ? Qt.alpha(Colors.primary, 0.12)
                                : (accHover.containsMouse ? Qt.rgba(1.0, 1.0, 1.0, 0.08) : "transparent")
                            border.color: isSelected ? Colors.primary : (isAccountActive ? Qt.alpha(Colors.primary, 0.3) : "transparent")
                            border.width: 1

                            // Row background click area (inspect account without switching)
                            MouseArea {
                                id: accHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selectedAccountIdentity = modelData.identity || modelData.id;
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 5
                                z: 1

                                MaterialIcon {
                                    text: accRow.isAccountActive ? "check_circle" : "account_circle"
                                    size: 14
                                    color: accRow.isAccountActive ? Colors.primary : Colors.m3onSurfaceVariant
                                    Layout.preferredWidth: 14
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Text {
                                    text: modelData.identity || modelData.label
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: accRow.isAccountActive ? Font.DemiBold : Font.Normal
                                    color: isSelected ? Colors.m3onSurface : (accRow.isAccountActive ? Colors.primary : Colors.m3onSurfaceVariant)
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    elide: Text.ElideRight
                                }

                                Text {
                                    objectName: "accountQuotaText"
                                    visible: root.hasAccountQuota(modelData)
                                    text: root.accountQuotaText(modelData)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignRight
                                    Layout.preferredWidth: 116
                                    Layout.alignment: Qt.AlignVCenter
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
                                            : ((remaining <= 50) ? "#F59E0B" : Colors.primary);
                                    }
                                }

                                // Status Badge / Switch Button: Fixed width 46px container for strict tabular alignment
                                Item {
                                    Layout.preferredWidth: 46
                                    Layout.preferredHeight: 18
                                    Layout.alignment: Qt.AlignVCenter

                                    // Active pill if active
                                    ActionPill {
                                        visible: accRow.isAccountActive
                                        anchors.fill: parent
                                        text: "Active"
                                        variant: "active"
                                        fontPixelSize: 9
                                        fontWeight: Font.Bold
                                        interactive: false
                                    }

                                    // Switch button if inactive
                                    ActionPill {
                                        id: switchBtn
                                        visible: !accRow.isAccountActive
                                        anchors.fill: parent
                                        text: "Switch"
                                        variant: "secondary"
                                        fontPixelSize: 9
                                        onClicked: {
                                            root.selectedAccountIdentity = modelData.identity || modelData.id;
                                            if (typeof AiPort !== "undefined") {
                                                AiPort.switchGeminiAccount(modelData.identity || modelData.id);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 4. Subtle Hairline Divider before Quotas
                // 4b. Credential failure: the provider answered, but with no quota windows.
                // Without this the panel rendered a blank provider with nothing to act on.
                RowLayout {
                    id: providerErrorBannerItem
                    objectName: "providerErrorBanner"
                    Layout.fillWidth: true
                    spacing: 8
                    visible: root.hasProviderError

                    MaterialIcon {
                        text: "error"
                        size: 14
                        color: Colors.error
                        Layout.alignment: Qt.AlignTop
                    }

                    Text {
                        objectName: "providerErrorText"
                        Layout.fillWidth: true
                        text: root.providerErrorMessage
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Colors.error
                        wrapMode: Text.WordWrap
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.borderSubtle
                    opacity: 0.35
                    visible: root.currentWindows && root.currentWindows.length > 0
                }

                // 5. Quota Limit Progress Rows (Clean, Organic, No Black Boxes!)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    visible: root.currentWindows && root.currentWindows.length > 0

                    Repeater {
                        model: root.currentWindows
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true

                                Text {
                                    text: {
                                        switch (modelData.label) {
                                            case "5h": return "5-Hour Rolling Limit";
                                            case "weekly": return "Weekly Limit";
                                            case "monthly": return "Monthly Limit";
                                            default: return (modelData.label.charAt(0).toUpperCase() + modelData.label.slice(1)) + " Limit";
                                        }
                                    }
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: Colors.m3onSurface
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: Math.round(modelData.remaining_percent) + "% remaining"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: (modelData.remaining_percent < 20)
                                        ? "#EF4444"
                                        : ((modelData.remaining_percent <= 50) ? "#F59E0B" : Colors.primary)
                                }
                            }

                            // Sleek Level Bar Container
                            Rectangle {
                                Layout.fillWidth: true
                                height: 6
                                radius: 3
                                color: (typeof Colors !== "undefined" && Colors.isDarkMode)
                                    ? Qt.rgba(1.0, 1.0, 1.0, 0.08)
                                    : Qt.rgba(0.0, 0.0, 0.0, 0.06)

                                Rectangle {
                                    width: Math.max(6, Math.min(parent.width, parent.width * (modelData.remaining_percent / 100.0)))
                                    height: parent.height
                                    radius: 3
                                    color: (modelData.remaining_percent < 20)
                                        ? "#EF4444"
                                        : ((modelData.remaining_percent <= 50) ? "#F59E0B" : Colors.primary)

                                    Behavior on width {
                                        NumberAnimation {
                                            duration: Theme.animExpressiveDefaultSpatial
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Theme.curveExpressiveDefaultSpatial
                                        }
                                    }
                                }
                            }

                            // Humanized Reset Countdown
                            Text {
                                visible: modelData.reset_at !== null && modelData.reset_at !== ""
                                text: root.formatResetTime(modelData.reset_at)
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                color: Colors.m3onSurfaceVariant
                            }
                        }
                    }
                }

                // 6a. An inactive account is a preview: its quota has not been read.
                // Never fall back to the active account's numbers for this row.
                RowLayout {
                    id: selectedAccountHintRow
                    Layout.fillWidth: true
                    spacing: 8
                    visible: root.selectedAccountHasNoQuota

                    MaterialIcon {
                        text: "info"
                        size: 14
                        color: Colors.m3onSurfaceVariant
                    }

                    Text {
                        text: "Switch to this account to refresh its quota."
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Colors.m3onSurfaceVariant
                        Layout.fillWidth: true
                    }
                }

                // 6b. Pay-as-you-go State (only for an available provider that really
                // reports no windows; never while a provider is failing to answer)
                RowLayout {
                    id: payAsYouGoRow
                    Layout.fillWidth: true
                    spacing: 8
                    visible: root.isPayAsYouGo

                    MaterialIcon {
                        text: "verified"
                        size: 16
                        color: Colors.primary
                    }

                    Text {
                        text: "Pay-as-you-go · No quota window restrictions"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Colors.m3onSurfaceVariant
                        Layout.fillWidth: true
                    }
                }
            }
        }

        // Empty state if no providers configured
        Rectangle {
            Layout.fillWidth: true
            height: 90
            radius: Theme.radiusMedium
            color: (typeof Colors !== "undefined" && Colors.isDarkMode)
                ? Qt.rgba(1.0, 1.0, 1.0, 0.05)
                : Qt.rgba(0.0, 0.0, 0.0, 0.04)
            border.color: (typeof Colors !== "undefined" && Colors.glassBorderSpecular)
                ? Qt.alpha(Colors.glassBorderSpecular, 0.25)
                : Qt.rgba(1.0, 1.0, 1.0, 0.15)
            border.width: 1
            visible: !root.providersList || root.providersList.length === 0

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4

                MaterialIcon {
                    Layout.alignment: Qt.AlignHCenter
                    text: "cloud_off"
                    size: 24
                    color: Colors.m3onSurfaceVariant
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "No configured AI models detected"
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Colors.m3onSurface
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Run 'agy auth login' or configure OpenCode Go"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: Colors.m3onSurfaceVariant
                }
            }
        }
    }
}
