import QtQuick
import QtQuick.Layouts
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

    implicitHeight: 38
    Layout.fillWidth: true

    signal chipClicked(string prompt)

    readonly property var chips: [
        { "label": "Diagnose Errors", "icon": "bug_report", "prompt": "Diagnose recent system errors and crash logs using journalctl and coredumpctl." },
        { "label": "Check High CPU", "icon": "speed", "prompt": "Check high CPU and memory processes and identify any runaway or zombie tasks." },
        { "label": "Fix Audio", "icon": "volume_up", "prompt": "Inspect PipeWire and WirePlumber status and diagnose any audio glitches or muted devices." },
        { "label": "Clean Cache", "icon": "delete", "prompt": "Check disk usage, orphaned packages, and package cache size to suggest cleanup." }
    ]

    SmoothFlickable {
        anchors.fill: parent
        contentWidth: row.implicitWidth + theme.padLarge * 2
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        RowLayout {
            id: row
            anchors.left: parent.left
            anchors.leftMargin: theme.padLarge
            anchors.verticalCenter: parent.verticalCenter
            spacing: theme.spaceSmall

            Repeater {
                model: root.chips
                delegate: Rectangle {
                    implicitHeight: 28
                    implicitWidth: chipContent.implicitWidth + 16
                    radius: 14
                    scale: chipMouse.pressed ? 0.94 : (chipMouse.containsMouse ? 1.03 : 1.0)
                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    color: chipMouse.containsMouse ? colors.glassCardHover : colors.glassCard
                    border.width: 1
                    border.color: chipMouse.containsMouse ? Qt.alpha(colors.primary, 0.45) : colors.glassBorderSpecular

                    RowLayout {
                        id: chipContent
                        anchors.centerIn: parent
                        spacing: 6

                        MaterialIcon {
                            iconName: modelData.icon
                            size: 14
                            color: colors.primary
                        }

                        Text {
                            text: modelData.label
                            font.family: theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: colors.m3onSurface
                        }
                    }

                    MouseArea {
                        id: chipMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (AssistantContext.assistant != null) {
                                AssistantContext.assistant.sendMessage(modelData.prompt);
                            }
                            root.chipClicked(modelData.prompt);
                        }
                    }
                }
            }
        }
    }
}
