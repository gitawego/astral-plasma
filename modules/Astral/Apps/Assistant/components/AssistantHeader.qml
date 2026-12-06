import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Astral.Kernel 1.0
import ".."
import Astral.Kernel.Host 1.0

Item {
    id: root

    // Design tokens from the assistant context (the window fills it from ThemePort).
    readonly property var theme: (typeof AssistantContext !== "undefined" && AssistantContext.theme)
        ? AssistantContext.theme : ({})
    readonly property var colors: (typeof AssistantContext !== "undefined" && AssistantContext.colors)
        ? AssistantContext.colors : ({})

    implicitHeight: 52
    Layout.fillWidth: true

    property bool testMode: false
    property string testHarness: "pi"
    property string testProvider: "gemini"
    // The Quickshell window this header belongs to. Dragging the header starts a
    // compositor-native window move instead of writing item coordinates.
    property var windowHandle: null

    property bool sessionsOpen: false

    signal sessionsRequested()
    signal newChatRequested()
    signal closeRequested()
    signal minimizeRequested()
    signal addProviderRequested()

    property bool providerMenuOpen: false

    readonly property string activeHarness: testMode ? testHarness : ((AssistantContext.assistant != null && AssistantContext.assistant.selectedHarness) ? AssistantContext.assistant.selectedHarness : testHarness)
    readonly property string activeProvider: testMode ? testProvider : ((AssistantContext.assistant != null && AssistantContext.assistant.selectedProviderId) ? AssistantContext.assistant.selectedProviderId : "opencode-go")
    readonly property string activeModel: testMode ? "mimo-v2.6-flash" : ((AssistantContext.assistant != null && AssistantContext.assistant.selectedModelId) ? AssistantContext.assistant.selectedModelId : "mimo-v2.6-flash")
    readonly property string activeProviderName: (AssistantContext.assistant != null && typeof AssistantContext.assistant.getProviderDisplayName === "function") ? AssistantContext.assistant.getProviderDisplayName(root.activeProvider) : root.activeProvider

    // Header Background Drag Area: Enables dragging from title/spacer while NEVER covering action buttons
    MouseArea {
        id: headerBackgroundDragArea
        anchors.fill: parent
        z: 0
        hoverEnabled: true
        cursorShape: containsMouse ? Qt.OpenHandCursor : Qt.ArrowCursor

        onPressed: {
            if (root.windowHandle && typeof root.windowHandle.startSystemMove === "function") {
                root.windowHandle.startSystemMove();
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: theme.padLarge
        anchors.rightMargin: theme.padLarge
        spacing: theme.spaceMedium
        z: 1

        // Left Branding & Liquid Glass Badge (Interactive toggle for sessions list)
        Rectangle {
            width: 34
            height: 34
            radius: 10
            scale: logoMouse.pressed ? 0.94 : (logoMouse.containsMouse ? 1.05 : 1.0)
            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
            color: (root.sessionsOpen || logoMouse.containsMouse)
                ? Qt.rgba(colors.primary.r, colors.primary.g, colors.primary.b, 0.22)
                : ((colors.isDarkMode)
                    ? Qt.rgba(colors.primary.r, colors.primary.g, colors.primary.b, 0.14)
                    : Qt.rgba(colors.primary.r, colors.primary.g, colors.primary.b, 0.20))
            border.width: 1
            border.color: (root.sessionsOpen || logoMouse.containsMouse)
                ? colors.primary
                : ((colors.primary)
                    ? Qt.alpha(colors.primary, 0.35)
                    : colors.glassBorderSpecular)

            BotMessageSquareIcon {
                anchors.centerIn: parent
                size: 18
                strokeWidth: 2.0
                color: (colors.primary) ? colors.primary : "#CFBCFF"
            }

            MouseArea {
                id: logoMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                z: 10
                onClicked: root.sessionsRequested()
            }

            // Tooltip on hover
            Rectangle {
                z: 100
                visible: logoMouse.containsMouse
                anchors.top: parent.bottom
                anchors.topMargin: 8
                anchors.left: parent.left
                implicitWidth: logoTipText.implicitWidth + 16
                implicitHeight: logoTipText.implicitHeight + 8
                radius: theme.radiusSmall
                color: colors.surfaceContainerHighest
                border.color: colors.outlineVariant
                border.width: 1

                Text {
                    id: logoTipText
                    anchors.centerIn: parent
                    text: root.sessionsOpen ? "Hide Sessions (Ctrl+H)" : "Show Sessions (Ctrl+H)"
                    font.family: theme.fontFamily
                    font.pixelSize: 11
                    color: colors.onSurface
                }
            }
        }

        ColumnLayout {
            spacing: 0
            Layout.alignment: Qt.AlignVCenter
            Layout.fillWidth: true

            Text {
                text: "Astral Copilot"
                font.family: theme.fontFamily
                font.pixelSize: theme.fontTitleSmall
                font.weight: Font.DemiBold
                color: colors.m3onSurface
            }

            Text {
                text: (root.activeHarness === "pi" ? "Pi Engine" : "Hermes Engine") + " • " + root.activeProviderName + (root.activeModel ? (" / " + root.activeModel) : "")
                font.family: theme.fontFamily
                font.pixelSize: theme.fontLabelSmall
                color: colors.m3onSurfaceVariant
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }

        Item { Layout.fillWidth: true }

        // Action Buttons Row with explicit high-priority z: 10
        RowLayout {
            id: actionButtonsRow
            z: 10
            spacing: theme.spaceMedium
            Layout.alignment: Qt.AlignVCenter

            // Harness Switcher Pill
            Rectangle {
                implicitHeight: 30
                implicitWidth: harnessRow.implicitWidth + 14
                radius: 15
                scale: harnessMouse.pressed ? 0.94 : (harnessMouse.containsMouse ? 1.04 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: harnessMouse.containsMouse ? colors.glassCardHover : colors.glassCard
                border.width: 1
                border.color: colors.glassBorderSpecular

                RowLayout {
                    id: harnessRow
                    anchors.centerIn: parent
                    spacing: 4

                    Text {
                        text: root.activeHarness.toUpperCase()
                        font.family: theme.fontMonospace
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: colors.m3primary
                    }
                }

                MouseArea {
                    id: harnessMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 10
                    onClicked: {
                        let next = (root.activeHarness === "pi") ? "hermes" : "pi";
                        if (AssistantContext.assistant != null) {
                            AssistantContext.assistant.selectedHarness = next;
                        }
                        root.testHarness = next;
                    }
                }
            }

            // New Chat Button
            Rectangle {
                width: 30
                height: 30
                radius: 15
                scale: newChatMouse.pressed ? 0.92 : (newChatMouse.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: newChatMouse.containsMouse ? colors.glassCardHover : "transparent"
                border.width: newChatMouse.containsMouse ? 1 : 0
                border.color: colors.glassBorderSpecular

                MaterialIcon {
                    anchors.centerIn: parent
                    iconName: "add"
                    size: 18
                    color: newChatMouse.containsMouse ? colors.primary : colors.m3onSurfaceVariant
                }

                MouseArea {
                    id: newChatMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 10
                    onClicked: root.newChatRequested()
                }

                // Tooltip on hover
                Rectangle {
                    z: 100
                    visible: newChatMouse.containsMouse
                    anchors.top: parent.bottom
                    anchors.topMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: newChatTipText.implicitWidth + 16
                    implicitHeight: newChatTipText.implicitHeight + 8
                    radius: theme.radiusSmall
                    color: colors.surfaceContainerHighest
                    border.color: colors.outlineVariant
                    border.width: 1

                    Text {
                        id: newChatTipText
                        anchors.centerIn: parent
                        text: "New Chat (Ctrl+N)"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.onSurface
                    }
                }
            }

            // Sessions List Button
            Rectangle {
                width: 30
                height: 30
                radius: 15
                scale: sessionsMouse.pressed ? 0.92 : (sessionsMouse.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: (root.sessionsOpen || sessionsMouse.containsMouse) ? colors.glassCardHover : "transparent"
                border.width: (root.sessionsOpen || sessionsMouse.containsMouse) ? 1 : 0
                border.color: root.sessionsOpen ? colors.primary : colors.glassBorderSpecular

                MaterialIcon {
                    anchors.centerIn: parent
                    iconName: "history"
                    size: 16
                    color: root.sessionsOpen ? colors.primary : (sessionsMouse.containsMouse ? colors.primary : colors.m3onSurfaceVariant)
                }

                MouseArea {
                    id: sessionsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 10
                    onClicked: root.sessionsRequested()
                }

                // Tooltip on hover
                Rectangle {
                    z: 100
                    visible: sessionsMouse.containsMouse
                    anchors.top: parent.bottom
                    anchors.topMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: sessionsTipText.implicitWidth + 16
                    implicitHeight: sessionsTipText.implicitHeight + 8
                    radius: theme.radiusSmall
                    color: colors.surfaceContainerHighest
                    border.color: colors.outlineVariant
                    border.width: 1

                    Text {
                        id: sessionsTipText
                        anchors.centerIn: parent
                        text: root.sessionsOpen ? "Hide Sessions List (Ctrl+H)" : "Chat Sessions (Ctrl+H)"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.onSurface
                    }
                }
            }

            // Clear Chat Button
            Rectangle {
                width: 30
                height: 30
                radius: 15
                scale: clearMouse.pressed ? 0.92 : (clearMouse.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: clearMouse.containsMouse ? colors.glassCardHover : "transparent"
                border.width: clearMouse.containsMouse ? 1 : 0
                border.color: colors.glassBorderSpecular

                MaterialIcon {
                    anchors.centerIn: parent
                    iconName: "refresh"
                    size: 16
                    color: colors.m3onSurfaceVariant
                }

                MouseArea {
                    id: clearMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 10
                    onClicked: {
                        if (AssistantContext.assistant != null) {
                            AssistantContext.assistant.clearChat();
                        }
                    }
                }

                // Tooltip on hover
                Rectangle {
                    z: 100
                    visible: clearMouse.containsMouse
                    anchors.top: parent.bottom
                    anchors.topMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: clearTipText.implicitWidth + 16
                    implicitHeight: clearTipText.implicitHeight + 8
                    radius: theme.radiusSmall
                    color: colors.surfaceContainerHighest
                    border.color: colors.outlineVariant
                    border.width: 1

                    Text {
                        id: clearTipText
                        anchors.centerIn: parent
                        text: "Clear Messages"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.onSurface
                    }
                }
            }

            // Settings Button
            Rectangle {
                width: 30
                height: 30
                radius: 15
                scale: settingsMouse.pressed ? 0.92 : (settingsMouse.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: settingsMouse.containsMouse ? colors.glassCardHover : "transparent"
                border.width: settingsMouse.containsMouse ? 1 : 0
                border.color: colors.glassBorderSpecular

                MaterialIcon {
                    anchors.centerIn: parent
                    iconName: "settings"
                    size: 16
                    color: colors.m3onSurfaceVariant
                }

                MouseArea {
                    id: settingsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 10
                    onClicked: {
                        if (true) {
                            AssistantContext.intents && AssistantContext.intents.request("settings.open", { page: "ai" });
                        }
                    }
                }

                // Tooltip on hover
                Rectangle {
                    z: 100
                    visible: settingsMouse.containsMouse
                    anchors.top: parent.bottom
                    anchors.topMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: settingsTipText.implicitWidth + 16
                    implicitHeight: settingsTipText.implicitHeight + 8
                    radius: theme.radiusSmall
                    color: colors.surfaceContainerHighest
                    border.color: colors.outlineVariant
                    border.width: 1

                    Text {
                        id: settingsTipText
                        anchors.centerIn: parent
                        text: "AI Settings"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.onSurface
                    }
                }
            }

            // Minimize Button
            Rectangle {
                id: minimizeButton
                width: 30
                height: 30
                radius: 15
                scale: minMouse.pressed ? 0.92 : (minMouse.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: minMouse.containsMouse ? colors.glassCardHover : "transparent"
                border.width: minMouse.containsMouse ? 1 : 0
                border.color: colors.glassBorderSpecular

                Rectangle {
                    anchors.centerIn: parent
                    width: 12
                    height: 2
                    radius: 1
                    color: minMouse.containsMouse ? colors.primary : colors.m3onSurfaceVariant
                }

                MouseArea {
                    id: minMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 10
                    onClicked: root.minimizeRequested()
                }

                // Tooltip on hover
                Rectangle {
                    z: 100
                    visible: minMouse.containsMouse
                    anchors.top: parent.bottom
                    anchors.topMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: minTipText.implicitWidth + 16
                    implicitHeight: minTipText.implicitHeight + 8
                    radius: theme.radiusSmall
                    color: colors.surfaceContainerHighest
                    border.color: colors.outlineVariant
                    border.width: 1

                    Text {
                        id: minTipText
                        anchors.centerIn: parent
                        text: "Minimize"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.onSurface
                    }
                }
            }

            // Close Button
            Rectangle {
                width: 30
                height: 30
                radius: 15
                scale: closeMouse.pressed ? 0.92 : (closeMouse.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: closeMouse.containsMouse ? Qt.alpha(colors.m3error, 0.18) : "transparent"
                border.width: closeMouse.containsMouse ? 1 : 0
                border.color: closeMouse.containsMouse ? Qt.alpha(colors.m3error, 0.40) : "transparent"

                MaterialIcon {
                    anchors.centerIn: parent
                    iconName: "close"
                    size: 16
                    color: closeMouse.containsMouse ? colors.m3error : colors.m3onSurfaceVariant
                }

                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 10
                    onClicked: root.closeRequested()
                }

                // Tooltip on hover
                Rectangle {
                    z: 100
                    visible: closeMouse.containsMouse
                    anchors.top: parent.bottom
                    anchors.topMargin: 8
                    anchors.right: parent.right
                    implicitWidth: closeTipText.implicitWidth + 16
                    implicitHeight: closeTipText.implicitHeight + 8
                    radius: theme.radiusSmall
                    color: colors.surfaceContainerHighest
                    border.color: colors.outlineVariant
                    border.width: 1

                    Text {
                        id: closeTipText
                        anchors.centerIn: parent
                        text: "Close (Esc)"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.onSurface
                    }
                }
            }
        }
    }

    // Interactive button mouse aliases for E2E and automated testing
    property alias logoMouseItem: logoMouse
    property alias harnessMouseItem: harnessMouse
    property alias newChatMouseItem: newChatMouse
    property alias sessionsMouseItem: sessionsMouse
    property alias clearMouseItem: clearMouse
    property alias settingsMouseItem: settingsMouse
    property alias minMouseItem: minMouse
    property alias closeMouseItem: closeMouse
}

