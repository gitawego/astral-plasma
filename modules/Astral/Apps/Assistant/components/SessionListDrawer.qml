import QtQuick
import QtQuick.Layouts
import Astral.Kernel 1.0
import ".."
import Astral.Kernel.Host 1.0

Rectangle {
    id: root

    // Design tokens from the assistant context (the window fills it from ThemePort).
    readonly property var theme: (typeof AssistantContext !== "undefined" && AssistantContext.theme)
        ? AssistantContext.theme : ({})
    readonly property var colors: (typeof AssistantContext !== "undefined" && AssistantContext.colors)
        ? AssistantContext.colors : ({})

    signal sessionSelected(string sessionId)
    signal newSessionRequested()
    signal closed()

    implicitWidth: 280
    radius: 0
    color: colors.isDarkMode ? Qt.rgba(0.02, 0.03, 0.06, 0.30) : Qt.rgba(0.96, 0.97, 0.99, 0.35)
    border.width: 0
    clip: true

    readonly property var allSessions: (AssistantContext.assistant != null && AssistantContext.assistant.sessions) ? AssistantContext.assistant.sessions : []
    readonly property string activeId: (AssistantContext.assistant != null) ? AssistantContext.assistant.activeSessionId : ""

    property string searchQuery: ""

    readonly property var filteredSessions: {
        let q = searchQuery.trim().toLowerCase();
        if (!q) return allSessions;
        return allSessions.filter(s => {
            return (s.title && s.title.toLowerCase().includes(q)) ||
                   (s.last_preview && s.last_preview.toLowerCase().includes(q));
        });
    }

    function formatTime(timestamp) {
        if (!timestamp) return "";
        let diffMs = Date.now() - timestamp;
        let diffSec = Math.floor(diffMs / 1000);
        let diffMin = Math.floor(diffSec / 60);
        let diffHour = Math.floor(diffMin / 60);
        let diffDay = Math.floor(diffHour / 24);

        if (diffSec < 60) return "Just now";
        if (diffMin < 60) return diffMin + "m ago";
        if (diffHour < 24) return diffHour + "h ago";
        if (diffDay < 7) return diffDay + "d ago";
        let d = new Date(timestamp);
        return d.toLocaleDateString();
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 12

        // 1. Header Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MaterialIcon {
                iconName: "history"
                size: 20
                color: colors.primary
            }

            Text {
                text: "Chat Sessions"
                font.family: theme.fontFamily
                font.pixelSize: theme.fontTitleSmall
                font.weight: Font.DemiBold
                color: colors.m3onSurface
                Layout.fillWidth: true
            }

            // + New Chat Pill (Authentic Liquid Glass)
            Rectangle {
                id: newChatBtn
                implicitHeight: 28
                implicitWidth: newChatRow.implicitWidth + 20
                radius: 14
                color: newChatMouse.containsMouse 
                    ? Qt.alpha(colors.primary, 0.22) 
                    : Qt.alpha(colors.primary, 0.10)
                border.width: 1
                border.color: newChatMouse.containsMouse 
                    ? colors.primary 
                    : Qt.alpha(colors.primary, 0.35)
                scale: newChatMouse.pressed ? 0.95 : (newChatMouse.containsMouse ? 1.03 : 1.0)

                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                Behavior on color { ColorAnimation { duration: 150 } }
                Behavior on border.color { ColorAnimation { duration: 150 } }

                RowLayout {
                    id: newChatRow
                    anchors.centerIn: parent
                    spacing: 4

                    MaterialIcon {
                        iconName: "add"
                        size: 14
                        color: colors.primary
                    }

                    Text {
                        text: "New"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: colors.primary
                    }
                }

                MouseArea {
                    id: newChatMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (AssistantContext.assistant != null) {
                            AssistantContext.assistant.createNewSession();
                        }
                        root.newSessionRequested();
                    }
                }
            }

            // Collapse Sidebar Button
            Rectangle {
                width: 28
                height: 28
                radius: 14
                scale: closeMouse.pressed ? 0.90 : (closeMouse.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                color: closeMouse.containsMouse ? colors.glassCardHover : "transparent"
                border.width: closeMouse.containsMouse ? 1 : 0
                border.color: colors.glassBorderSpecular

                MaterialIcon {
                    anchors.centerIn: parent
                    iconName: "chevron_left"
                    size: 16
                    color: closeMouse.containsMouse ? colors.primary : colors.m3onSurfaceVariant
                }

                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closed()
                }

                // Tooltip on hover
                Rectangle {
                    z: 100
                    visible: closeMouse.containsMouse
                    anchors.top: parent.bottom
                    anchors.topMargin: 6
                    anchors.right: parent.right
                    implicitWidth: collapseTipText.implicitWidth + 14
                    implicitHeight: collapseTipText.implicitHeight + 8
                    radius: theme.radiusSmall
                    color: colors.surfaceContainerHighest
                    border.color: colors.outlineVariant
                    border.width: 1

                    Text {
                        id: collapseTipText
                        anchors.centerIn: parent
                        text: "Collapse Sidebar (Ctrl+H)"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.onSurface
                    }
                }
            }
        }

        // 2. Search Filter Box
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 32
            radius: 8
            color: (colors.isDarkMode) ? Qt.rgba(0.10, 0.11, 0.16, 0.60) : Qt.rgba(0.94, 0.95, 0.98, 0.70)
            border.width: 1
            border.color: searchInput.activeFocus ? colors.primary : colors.glassBorderSpecular

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 6

                MaterialIcon {
                    iconName: "search"
                    size: 14
                    color: colors.m3onSurfaceVariant
                }

                TextInput {
                    id: searchInput
                    Layout.fillWidth: true
                    font.family: theme.fontFamily
                    font.pixelSize: theme.fontBodySmall
                    color: colors.m3onSurface
                    clip: true
                    onTextChanged: root.searchQuery = text

                    Text {
                        anchors.fill: parent
                        text: "Search sessions..."
                        font.family: theme.fontFamily
                        font.pixelSize: theme.fontBodySmall
                        color: colors.m3onSurfaceVariant
                        opacity: 0.6
                        visible: !searchInput.text
                    }
                }

                // Clear search
                Rectangle {
                    visible: !!searchInput.text
                    width: 16
                    height: 16
                    radius: 8
                    color: "transparent"

                    MaterialIcon {
                        anchors.centerIn: parent
                        iconName: "close"
                        size: 12
                        color: colors.m3onSurfaceVariant
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            searchInput.text = "";
                            root.searchQuery = "";
                        }
                    }
                }
            }
        }

        // 3. Scrollable Session List
        SmoothFlickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: sessionListCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: sessionListCol
                width: parent.width
                spacing: 6

                // Empty State
                Item {
                    visible: root.filteredSessions.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 120

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 8

                        MaterialIcon {
                            Layout.alignment: Qt.AlignHCenter
                            iconName: "forum"
                            size: 28
                            color: colors.m3onSurfaceVariant
                            opacity: 0.5
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.searchQuery ? "No matching sessions" : "No previous sessions yet"
                            font.family: theme.fontFamily
                            font.pixelSize: 12
                            color: colors.m3onSurfaceVariant
                            opacity: 0.8
                        }
                    }
                }

                Repeater {
                    model: root.filteredSessions

                    delegate: Rectangle {
                        id: sessionCard
                        Layout.fillWidth: true
                        implicitHeight: cardContent.implicitHeight + 16
                        radius: 10

                        readonly property bool isActive: modelData.id === root.activeId

                        color: isActive
                            ? Qt.alpha(colors.primary, 0.16)
                            : (cardMouse.containsMouse ? colors.glassCardHover : colors.glassCard)
                        border.width: 1
                        border.color: isActive
                            ? Qt.alpha(colors.primary, 0.50)
                            : colors.glassBorderSpecular

                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on border.color { ColorAnimation { duration: 120 } }

                        MouseArea {
                            id: cardMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            z: 0
                            onClicked: {
                                if (AssistantContext.assistant != null) {
                                    AssistantContext.assistant.loadSession(modelData.id);
                                }
                                root.sessionSelected(modelData.id);
                            }
                        }

                        RowLayout {
                            id: cardContent
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10
                            z: 1

                            // Session Status Pill / Dot
                            Rectangle {
                                width: 4
                                implicitHeight: 28
                                radius: 2
                                color: sessionCard.isActive ? colors.primary : "transparent"
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                // Title Row
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Text {
                                        text: modelData.title || "Untitled Chat"
                                        font.family: theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: sessionCard.isActive ? Font.Bold : Font.DemiBold
                                        color: sessionCard.isActive ? colors.primary : colors.m3onSurface
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    // Message count chip
                                    Rectangle {
                                        implicitHeight: 18
                                        implicitWidth: countText.implicitWidth + 10
                                        radius: 9
                                        color: Qt.alpha(colors.m3onSurface, 0.08)

                                        Text {
                                            id: countText
                                            anchors.centerIn: parent
                                            text: (modelData.message_count || 0) + " msg"
                                            font.family: theme.fontFamily
                                            font.pixelSize: 9
                                            color: colors.m3onSurfaceVariant
                                        }
                                    }
                                }

                                // Preview snippet
                                Text {
                                    text: modelData.last_preview || "No messages"
                                    font.family: theme.fontFamily
                                    font.pixelSize: 10
                                    color: colors.m3onSurfaceVariant
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                    opacity: 0.8
                                }

                                // Timestamp
                                Text {
                                    text: root.formatTime(modelData.updated_at)
                                    font.family: theme.fontFamily
                                    font.pixelSize: 9
                                    color: colors.m3onSurfaceVariant
                                    opacity: 0.6
                                }
                            }

                            // Delete Action Button (Visible on card hover or active)
                            Rectangle {
                                id: delButtonRect
                                z: 10
                                width: 26
                                height: 26
                                radius: 13
                                scale: delMouse.pressed ? 0.90 : (delMouse.containsMouse ? 1.08 : 1.0)
                                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                                color: delMouse.containsMouse ? Qt.alpha(colors.m3error, 0.18) : "transparent"
                                border.width: delMouse.containsMouse ? 1 : 0
                                border.color: delMouse.containsMouse ? Qt.alpha(colors.m3error, 0.40) : "transparent"
                                opacity: (cardMouse.containsMouse || delMouse.containsMouse) ? 1.0 : 0.0

                                Behavior on opacity { NumberAnimation { duration: 150 } }

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    iconName: "delete"
                                    size: 14
                                    color: delMouse.containsMouse ? colors.m3error : colors.m3onSurfaceVariant
                                }

                                MouseArea {
                                    id: delMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    z: 10
                                    onClicked: mouse => {
                                        mouse.accepted = true;
                                        if (AssistantContext.assistant != null) {
                                            AssistantContext.assistant.deleteSession(modelData.id);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
