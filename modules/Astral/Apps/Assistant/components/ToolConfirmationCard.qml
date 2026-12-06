import QtQuick
import QtQuick.Layouts
import Astral.Kernel 1.0
import ".."

Rectangle {
    id: root

    // Design tokens from the assistant context (the window fills it from ThemePort).
    readonly property var theme: (typeof AssistantContext !== "undefined" && AssistantContext.theme)
        ? AssistantContext.theme : ({})
    readonly property var colors: (typeof AssistantContext !== "undefined" && AssistantContext.colors)
        ? AssistantContext.colors : ({})

    property var toolProposal: null
    signal approved()
    signal denied()

    implicitWidth: 380
    implicitHeight: col.implicitHeight + 20
    radius: 12
    color: (colors.isDarkMode) ? Qt.rgba(0.12, 0.14, 0.20, 0.85) : colors.glassCard
    border.width: 1
    border.color: (toolProposal && toolProposal.requires_sudo) ? Qt.alpha(colors.m3error, 0.60) : Qt.alpha(colors.primary, 0.50)

    readonly property string detectedImagePath: {
        if (!toolProposal) return "";
        const name = (toolProposal.tool_name || "").toLowerCase();
        const cmd = (toolProposal.command || "");
        if (name === "read" || name === "read_file" || name === "image") {
            if (/\.(png|jpg|jpeg|webp|svg|gif|bmp)$/i.test(cmd.trim())) {
                return cmd.trim();
            }
        }
        const match = cmd.match(/(?:^|\s)([\/\w\.-]+\.(png|jpg|jpeg|webp|svg|gif|bmp))/i);
        if (match && match[1]) {
            return match[1];
        }
        return "";
    }
    readonly property bool isImageRead: detectedImagePath.length > 0

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        // Warning Header
        RowLayout {
            spacing: 6
            Layout.fillWidth: true

            MaterialIcon {
                iconName: root.isImageRead ? "image" : ((toolProposal && toolProposal.requires_sudo) ? "lock" : "terminal")
                size: 16
                color: (toolProposal && toolProposal.requires_sudo) ? colors.m3error : colors.primary
            }

            Text {
                text: root.isImageRead
                    ? "AI Inspecting Image"
                    : ((toolProposal && toolProposal.requires_sudo) ? "Elevated Action Required (Sudo)" : "Command Execution Request")
                font.family: theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.Bold
                color: (toolProposal && toolProposal.requires_sudo) ? colors.m3error : colors.primary
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                implicitHeight: 18
                implicitWidth: labelTxt.implicitWidth + 8
                radius: 4
                color: Qt.rgba(1, 1, 1, 0.08)

                Text {
                    id: labelTxt
                    anchors.centerIn: parent
                    text: root.isImageRead ? "VISION" : ((toolProposal && toolProposal.tool_name) ? toolProposal.tool_name.toUpperCase() : "BASH")
                    font.family: theme.fontMonospace
                    font.pixelSize: 10
                    color: colors.m3onSurfaceVariant
                }
            }
        }

        // Image Preview Container (when reading image)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.min(180, Math.max(100, previewImg.implicitHeight))
            radius: 8
            visible: root.isImageRead
            color: colors.isDarkMode ? Qt.rgba(0.06, 0.07, 0.10, 0.70) : Qt.rgba(0.94, 0.95, 0.98, 0.75)
            border.width: 1
            border.color: colors.glassBorderSpecular
            clip: true

            Image {
                id: previewImg
                anchors.centerIn: parent
                width: parent.width - 8
                height: parent.height - 8
                source: root.detectedImagePath ? (root.detectedImagePath.startsWith("file://") ? root.detectedImagePath : ("file://" + root.detectedImagePath)) : ""
                fillMode: Image.PreserveAspectFit
                smooth: true
            }
        }

        // Monospace Command Box
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.max(34, cmdText.implicitHeight + 12)
            radius: 6
            color: colors.isDarkMode ? Qt.rgba(0.04, 0.05, 0.08, 0.60) : Qt.rgba(0.92, 0.94, 0.98, 0.60)
            border.width: 1
            border.color: colors.glassBorderSpecular

            Text {
                id: cmdText
                anchors.fill: parent
                anchors.margins: 6
                text: toolProposal ? toolProposal.command : ""
                font.family: theme.fontMonospace
                font.pixelSize: 11
                color: colors.m3onSurface
                wrapMode: Text.WrapAnywhere
            }
        }

        // Actions
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Item { Layout.fillWidth: true }

            // Deny Button
            Rectangle {
                implicitHeight: 28
                implicitWidth: 70
                radius: 14
                scale: denyMouse.pressed ? 0.94 : (denyMouse.containsMouse ? 1.04 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: denyMouse.containsMouse ? Qt.alpha(colors.m3error, 0.18) : "transparent"
                border.width: 1
                border.color: denyMouse.containsMouse ? Qt.alpha(colors.m3error, 0.40) : colors.glassBorderSpecular

                Text {
                    anchors.centerIn: parent
                    text: "Deny"
                    font.family: theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: colors.m3error
                }

                MouseArea {
                    id: denyMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.denied()
                }
            }

            // Approve Button
            Rectangle {
                implicitHeight: 28
                implicitWidth: 90
                radius: 14
                readonly property bool isSudo: root.toolProposal && root.toolProposal.requires_sudo
                scale: approveMouse.pressed ? 0.94 : (approveMouse.containsMouse ? 1.04 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }

                color: isSudo 
                    ? (approveMouse.containsMouse ? Qt.alpha(colors.m3error, 0.32) : Qt.alpha(colors.m3error, 0.20))
                    : (approveMouse.containsMouse ? Qt.alpha(colors.primary, 0.32) : Qt.alpha(colors.primary, 0.18))

                border.width: 1
                border.color: isSudo ? colors.m3error : colors.primary

                Behavior on color { ColorAnimation { duration: 150 } }
                Behavior on border.color { ColorAnimation { duration: 150 } }

                Text {
                    anchors.centerIn: parent
                    text: parent.isSudo ? "Run Sudo" : "Approve"
                    font.family: theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: parent.isSudo ? colors.m3error : colors.primary
                }

                MouseArea {
                    id: approveMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.approved()
                }
            }
        }
    }
}
