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

    implicitHeight: 44
    Layout.fillWidth: true
    z: (providerMenuOpen || modelMenuOpen) ? 200 : 1

    signal addProviderRequested()

    property bool testMode: false
    property string testProvider: "opencode-go"
    property string testModel: "mimo-v2.6-flash"

    property bool providerMenuOpen: false
    property bool modelMenuOpen: false
    property string modelSearchFilter: ""

    /// True while any dropdown is open: the drawer and the outside-click
    /// catcher key off this instead of either flag.
    readonly property bool menusOpen: providerMenuOpen || modelMenuOpen

    readonly property string currentProvider: testMode ? testProvider : ((AssistantContext.assistant != null && AssistantContext.assistant.selectedProviderId) ? AssistantContext.assistant.selectedProviderId : testProvider)
    readonly property string currentModel: testMode ? testModel : ((AssistantContext.assistant != null && AssistantContext.assistant.selectedModelId) ? AssistantContext.assistant.selectedModelId : testModel)
    readonly property string providerName: (AssistantContext.assistant != null && typeof AssistantContext.assistant.getProviderDisplayName === "function") ? AssistantContext.assistant.getProviderDisplayName(currentProvider) : (currentProvider === "opencode-go" ? "OpenCode Go" : currentProvider.toUpperCase())
    readonly property var availableModels: (AssistantContext.assistant != null && typeof AssistantContext.assistant.getModelsForProvider === "function") ? AssistantContext.assistant.getModelsForProvider(currentProvider) : ["mimo-v2.6-flash", "mimo-v2.6-pro", "deepseek-v4-flash", "qwen3.8-flash"]

    // Liquid Glass Container
    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: theme.padLarge
        anchors.rightMargin: theme.padLarge
        radius: 10
        color: (colors.isDarkMode) ? Qt.rgba(0.12, 0.13, 0.18, 0.75) : ((colors.glassCard) ? colors.glassCard : Qt.rgba(1, 1, 1, 0.5))
        border.width: 1
        border.color: (providerMenuOpen || modelMenuOpen) ? colors.primary : colors.glassBorderSpecular

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 8

            // 1. Provider Selector Button
            Rectangle {
                id: providerBtn
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 34
                radius: 8
                scale: providerHover.pressed ? 0.96 : (providerHover.containsMouse ? 1.02 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: providerHover.containsMouse ? colors.glassCardHover : (root.providerMenuOpen ? colors.m3surfaceContainerHighest : "transparent")

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 8

                    MaterialIcon {
                        iconName: "psychology"
                        size: 16
                        color: colors.primary
                    }

                    ColumnLayout {
                        spacing: 0
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                            text: "PROVIDER"
                            font.family: theme.fontMonospace
                            font.pixelSize: 8
                            font.weight: Font.Bold
                            color: colors.m3onSurfaceVariant
                        }

                        Text {
                            text: root.providerName
                            font.family: theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: colors.m3onSurface
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    MaterialIcon {
                        iconName: "expand_more"
                        size: 16
                        color: colors.m3onSurfaceVariant
                        rotation: root.providerMenuOpen ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: 150 } }
                    }
                }

                MouseArea {
                    id: providerHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.modelMenuOpen = false;
                        root.providerMenuOpen = !root.providerMenuOpen;
                    }
                }
            }

            // Hairline Divider
            Rectangle {
                width: 1
                implicitHeight: 22
                color: colors.glassBorderSpecular
            }

            // 2. Model Selector Button
            Rectangle {
                id: modelBtn
                Layout.fillWidth: true
                Layout.preferredWidth: 1.2
                implicitHeight: 34
                radius: 8
                scale: modelHover.pressed ? 0.96 : (modelHover.containsMouse ? 1.02 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: modelHover.containsMouse ? colors.glassCardHover : (root.modelMenuOpen ? colors.m3surfaceContainerHighest : "transparent")

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 8

                    MaterialIcon {
                        iconName: "auto_awesome"
                        size: 16
                        color: colors.secondary
                    }

                    ColumnLayout {
                        spacing: 0
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                            text: "MODEL"
                            font.family: theme.fontMonospace
                            font.pixelSize: 8
                            font.weight: Font.Bold
                            color: colors.m3onSurfaceVariant
                        }

                        Text {
                            text: root.currentModel || "Select Model..."
                            font.family: theme.fontMonospace
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: colors.m3onSurface
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    MaterialIcon {
                        iconName: "expand_more"
                        size: 16
                        color: colors.m3onSurfaceVariant
                        rotation: root.modelMenuOpen ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: 150 } }
                    }
                }

                MouseArea {
                    id: modelHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.providerMenuOpen = false;
                        root.modelSearchFilter = "";
                        root.modelMenuOpen = !root.modelMenuOpen;
                    }
                }
            }

            // 3. Settings shortcut
            Rectangle {
                implicitWidth: 30
                implicitHeight: 30
                radius: 15
                scale: settingsBtnHover.pressed ? 0.92 : (settingsBtnHover.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: settingsBtnHover.containsMouse ? colors.glassCardHover : "transparent"
                border.width: settingsBtnHover.containsMouse ? 1 : 0
                border.color: colors.glassBorderSpecular

                MaterialIcon {
                    anchors.centerIn: parent
                    iconName: "tune"
                    size: 16
                    color: colors.m3onSurfaceVariant
                }

                MouseArea {
                    id: settingsBtnHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.providerMenuOpen = false;
                        root.modelMenuOpen = false;
                        if (true) {
                            AssistantContext.intents && AssistantContext.intents.request("settings.open", { page: "ai" });
                        }
                    }
                }
            }
        }
    }

    // Outside-click dismissal.
    //
    // A dropdown belongs to the window, not to the 44px strip that opens it: any
    // click that misses the popup closes it. The catcher sits below the popups
    // (z: 150) and above everything else, and it is sized to the window because
    // the bar itself is only one row tall.
    MouseArea {
        id: popupDismissCatcher
        visible: root.menusOpen
        enabled: root.menusOpen
        z: 100
        readonly property point windowOrigin: root.mapToItem(null, 0, 0)
        x: -windowOrigin.x
        y: -windowOrigin.y
        width: (typeof Window !== "undefined" && Window.window) ? Window.window.width : 0
        height: (typeof Window !== "undefined" && Window.window) ? Window.window.height : 0
        onClicked: {
            root.providerMenuOpen = false;
            root.modelMenuOpen = false;
        }
    }

    // Provider Dropdown Popup
    Rectangle {
        id: providerPopup
        visible: root.providerMenuOpen
        z: 150
        anchors.top: parent.bottom
        anchors.topMargin: 4
        anchors.left: parent.left
        anchors.leftMargin: theme.padLarge
        width: 230
        height: Math.min(320, providerCol.implicitHeight + 16)
        radius: 12
        color: (colors.isDarkMode) ? Qt.rgba(0.10, 0.12, 0.17, 0.90) : Qt.rgba(0.96, 0.97, 1.0, 0.90)
        border.width: 1
        border.color: colors.glassBorderSpecular

        SmoothFlickable {
            anchors.fill: parent
            anchors.margins: 8
            contentHeight: providerCol.implicitHeight
            clip: true

            ColumnLayout {
                id: providerCol
                width: parent.width
                spacing: 2

                Text {
                    text: "SELECT PROVIDER"
                    font.family: theme.fontMonospace
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    color: colors.m3onSurfaceVariant
                    Layout.leftMargin: 6
                    Layout.bottomMargin: 2
                }

                Repeater {
                    model: (AssistantContext.assistant != null && AssistantContext.assistant.availableProviders) ? AssistantContext.assistant.availableProviders : []
                    delegate: Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: 6
                        color: provItemHover.containsMouse ? colors.glassCardHover : (root.currentProvider === modelData.id ? colors.m3primaryContainer : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 6

                            MaterialIcon {
                                iconName: "psychology"
                                size: 14
                                color: root.currentProvider === modelData.id ? colors.m3onPrimaryContainer : colors.primary
                            }

                            Text {
                                text: modelData.name || modelData.id
                                font.family: theme.fontFamily
                                font.pixelSize: 11
                                font.weight: root.currentProvider === modelData.id ? Font.Bold : Font.Normal
                                color: root.currentProvider === modelData.id ? colors.m3onPrimaryContainer : colors.m3onSurface
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                width: 6
                                height: 6
                                radius: 3
                                color: root.currentProvider === modelData.id ? colors.primary : "transparent"
                            }
                        }

                        MouseArea {
                            id: provItemHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (AssistantContext.assistant != null) {
                                    AssistantContext.assistant.selectProvider(modelData.id);
                                }
                                root.providerMenuOpen = false;
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: colors.m3outlineVariant
                    Layout.topMargin: 4
                    Layout.bottomMargin: 4
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 28
                    radius: 6
                    color: addProvHover.containsMouse ? colors.glassCardHover : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        spacing: 6

                        MaterialIcon {
                            iconName: "add"
                            size: 14
                            color: colors.primary
                        }

                        Text {
                            text: "Add Custom Provider..."
                            font.family: theme.fontFamily
                            font.pixelSize: 11
                            color: colors.primary
                        }
                    }

                    MouseArea {
                        id: addProvHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.providerMenuOpen = false;
                            root.addProviderRequested();
                        }
                    }
                }
            }
        }
    }

    // Model Dropdown Popup
    Rectangle {
        id: modelPopup
        visible: root.modelMenuOpen
        z: 150
        anchors.top: parent.bottom
        anchors.topMargin: 4
        anchors.right: parent.right
        anchors.rightMargin: theme.padLarge
        width: 280
        height: Math.min(340, modelMainCol.implicitHeight + 16)
        radius: 12
        color: (colors.isDarkMode) ? Qt.rgba(0.10, 0.12, 0.17, 0.90) : Qt.rgba(0.96, 0.97, 1.0, 0.90)
        border.width: 1
        border.color: colors.glassBorderSpecular

        ColumnLayout {
            id: modelMainCol
            anchors.fill: parent
            anchors.margins: 8
            spacing: 4

            Text {
                text: "SELECT MODEL (" + root.providerName.toUpperCase() + ")"
                font.family: theme.fontMonospace
                font.pixelSize: 9
                font.weight: Font.Bold
                color: colors.m3onSurfaceVariant
                Layout.leftMargin: 6
            }

            // Quick Search / Filter Input
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 28
                radius: 6
                color: (colors.isDarkMode) ? Qt.rgba(0.05, 0.06, 0.09, 0.60) : Qt.rgba(0.92, 0.93, 0.96, 0.60)
                border.width: 1
                border.color: modelSearchInput.activeFocus ? colors.primary : colors.glassBorderSpecular

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 6
                    spacing: 4

                    MaterialIcon {
                        iconName: "search"
                        size: 14
                        color: colors.m3onSurfaceVariant
                    }

                    TextInput {
                        id: modelSearchInput
                        Layout.fillWidth: true
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.m3onSurface
                        text: root.modelSearchFilter
                        onTextChanged: root.modelSearchFilter = text.toLowerCase().trim()

                        Text {
                            anchors.fill: parent
                            visible: !modelSearchInput.text && !modelSearchInput.activeFocus
                            text: "Filter models..."
                            font.family: theme.fontFamily
                            font.pixelSize: 11
                            color: colors.m3onSurfaceVariant
                        }

                        Keys.onReturnPressed: {
                            if (text.trim().length > 0) {
                                if (AssistantContext.assistant != null) {
                                    AssistantContext.assistant.selectModel(text.trim());
                                }
                                root.modelMenuOpen = false;
                            }
                        }
                    }
                }
            }

            // Models List
            SmoothFlickable {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(200, modelListCol.implicitHeight)
                contentHeight: modelListCol.implicitHeight
                clip: true

                ColumnLayout {
                    id: modelListCol
                    width: parent.width
                    spacing: 2

                    Repeater {
                        model: {
                            let list = root.availableModels || [];
                            if (!root.modelSearchFilter) return list;
                            return list.filter(function(m) { return m.toLowerCase().includes(root.modelSearchFilter); });
                        }
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 28
                            radius: 6
                            color: modelItemHover.containsMouse ? colors.glassCardHover : (root.currentModel === modelData ? colors.m3secondaryContainer : "transparent")

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 6

                                MaterialIcon {
                                    iconName: "memory"
                                    size: 13
                                    color: root.currentModel === modelData ? colors.m3onSecondaryContainer : colors.secondary
                                }

                                Text {
                                    text: modelData
                                    font.family: theme.fontMonospace
                                    font.pixelSize: 11
                                    font.weight: root.currentModel === modelData ? Font.Bold : Font.Normal
                                    color: root.currentModel === modelData ? colors.m3onSecondaryContainer : colors.m3onSurface
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    width: 6
                                    height: 6
                                    radius: 3
                                    color: root.currentModel === modelData ? colors.secondary : "transparent"
                                }
                            }

                            MouseArea {
                                id: modelItemHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (AssistantContext.assistant != null) {
                                        AssistantContext.assistant.selectModel(modelData);
                                    }
                                    root.modelMenuOpen = false;
                                }
                            }
                        }
                    }

                    // Empty filter notice
                    Text {
                        visible: modelListCol.children.length <= 1
                        text: "No matching models. Press Enter in search to use as custom ID."
                        font.family: theme.fontFamily
                        font.pixelSize: 10
                        color: colors.m3onSurfaceVariant
                        Layout.margins: 8
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
            }
        }
    }

    property alias dismissCatcherItem: popupDismissCatcher
}
