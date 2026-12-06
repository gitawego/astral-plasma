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

    signal closed()

    color: Qt.rgba(0, 0, 0, 0.65)
    anchors.fill: parent
    z: 200

    MouseArea {
        anchors.fill: parent
        onClicked: root.closed()
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 380)
        implicitHeight: dialogCol.implicitHeight + 32
        radius: 16
        color: (colors.isDarkMode) ? Qt.rgba(0.12, 0.14, 0.20, 0.90) : Qt.rgba(0.96, 0.97, 1.0, 0.90)
        border.width: 1
        border.color: colors.glassBorderSpecular

        MouseArea {
            anchors.fill: parent
            // prevent closing when clicking inside dialog
        }

        ColumnLayout {
            id: dialogCol
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            Text {
                text: "Add AI Provider"
                font.family: theme.fontFamily
                font.pixelSize: theme.fontTitleSmall
                font.weight: Font.Bold
                color: colors.m3onSurface
            }

            // Provider Type Selector
            ColumnLayout {
                spacing: 4
                Layout.fillWidth: true

                Text {
                    text: "Provider Type"
                    font.family: theme.fontFamily
                    font.pixelSize: 11
                    color: colors.m3onSurfaceVariant
                }

                RowLayout {
                    spacing: 6
                    Repeater {
                        model: ["Ollama", "OpenAI", "Anthropic"]
                        delegate: Rectangle {
                            implicitHeight: 28
                            implicitWidth: typeTxt.implicitWidth + 16
                            radius: 6
                            color: typeMouse.containsMouse ? colors.glassCardHover : (root.selectedType === modelData ? colors.m3primaryContainer : colors.glassCard)
                            border.width: 1
                            border.color: root.selectedType === modelData ? colors.primary : colors.glassBorderSpecular

                            Text {
                                id: typeTxt
                                anchors.centerIn: parent
                                text: modelData
                                font.family: theme.fontFamily
                                font.pixelSize: 11
                                font.weight: root.selectedType === modelData ? Font.Bold : Font.Normal
                                color: root.selectedType === modelData ? colors.m3onPrimaryContainer : colors.m3onSurface
                            }

                            MouseArea {
                                id: typeMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selectedType = modelData;
                                    if (modelData === "Ollama") {
                                        endpointInput.text = "http://localhost:11434/v1";
                                        modelInput.text = "llama3.2";
                                    } else if (modelData === "OpenAI") {
                                        endpointInput.text = "https://api.openai.com/v1";
                                        modelInput.text = "gpt-4o-mini";
                                    } else {
                                        endpointInput.text = "https://api.anthropic.com/v1";
                                        modelInput.text = "claude-3-5-haiku-20241022";
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Endpoint Input
            ColumnLayout {
                spacing: 4
                Layout.fillWidth: true

                Text {
                    text: "Base URL Endpoint"
                    font.family: theme.fontFamily
                    font.pixelSize: 11
                    color: colors.m3onSurfaceVariant
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 32
                    radius: 6
                    color: (colors.isDarkMode) ? Qt.rgba(0.06, 0.07, 0.10, 0.60) : Qt.rgba(0.92, 0.93, 0.96, 0.60)
                    border.width: 1
                    border.color: colors.glassBorderSpecular

                    TextInput {
                        id: endpointInput
                        anchors.fill: parent
                        anchors.margins: 6
                        text: "http://localhost:11434/v1"
                        font.family: theme.fontMonospace
                        font.pixelSize: 11
                        color: colors.m3onSurface
                    }
                }
            }

            // API Key Input
            ColumnLayout {
                spacing: 4
                Layout.fillWidth: true

                Text {
                    text: "API Key (optional for Ollama)"
                    font.family: theme.fontFamily
                    font.pixelSize: 11
                    color: colors.m3onSurfaceVariant
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 32
                    radius: 6
                    color: (colors.isDarkMode) ? Qt.rgba(0.06, 0.07, 0.10, 0.60) : Qt.rgba(0.92, 0.93, 0.96, 0.60)
                    border.width: 1
                    border.color: colors.glassBorderSpecular

                    TextInput {
                        id: keyInput
                        anchors.fill: parent
                        anchors.margins: 6
                        echoMode: TextInput.Password
                        font.family: theme.fontMonospace
                        font.pixelSize: 11
                        color: colors.m3onSurface
                    }
                }
            }

            // Model ID
            ColumnLayout {
                spacing: 4
                Layout.fillWidth: true

                Text {
                    text: "Model Identifier"
                    font.family: theme.fontFamily
                    font.pixelSize: 11
                    color: colors.m3onSurfaceVariant
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 32
                    radius: 6
                    color: (colors.isDarkMode) ? Qt.rgba(0.06, 0.07, 0.10, 0.60) : Qt.rgba(0.92, 0.93, 0.96, 0.60)
                    border.width: 1
                    border.color: colors.glassBorderSpecular

                    TextInput {
                        id: modelInput
                        anchors.fill: parent
                        anchors.margins: 6
                        text: "llama3.2"
                        font.family: theme.fontMonospace
                        font.pixelSize: 11
                        color: colors.m3onSurface
                    }
                }
            }

            // Actions
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }

                Rectangle {
                    implicitHeight: 30
                    implicitWidth: 70
                    radius: 15
                    scale: cancelMouse.pressed ? 0.94 : (cancelMouse.containsMouse ? 1.04 : 1.0)
                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                    color: cancelMouse.containsMouse ? colors.glassCardHover : "transparent"
                    border.width: 1
                    border.color: cancelMouse.containsMouse ? colors.primary : colors.glassBorderSpecular

                    Text {
                        anchors.centerIn: parent
                        text: "Cancel"
                        font.family: theme.fontFamily
                        font.pixelSize: 12
                        color: colors.m3onSurface
                    }

                    MouseArea {
                        id: cancelMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closed()
                    }
                }

                Rectangle {
                    implicitHeight: 30
                    implicitWidth: 80
                    radius: 15
                    scale: saveMouse.pressed ? 0.94 : (saveMouse.containsMouse ? 1.04 : 1.0)
                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                    color: saveMouse.containsMouse ? Qt.alpha(colors.primary, 0.32) : Qt.alpha(colors.primary, 0.18)
                    border.width: 1
                    border.color: colors.primary

                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: "Save"
                        font.family: theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: colors.primary
                    }

                    MouseArea {
                        id: saveMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            let pId = root.selectedType.toLowerCase();
                            AssistantContext.assistant.selectedProviderId = pId;
                            AssistantContext.assistant.selectedModelId = modelInput.text;
                            root.closed();
                        }
                    }
                }
            }
        }
    }

    property string selectedType: "Ollama"
}
