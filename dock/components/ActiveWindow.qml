import QtQuick
import "../../modules/Astral/Kernel/theme"
import "../../modules/Astral/Kernel/components"
import "../../modules/Astral/Kernel/services"
import "../../modules/Astral/Kernel/config"
import Astral.Kernel.Host 1.0

Item {
    id: root

    readonly property string displayTitle: WindowPort.title
    readonly property bool hasWindow: WindowPort.activeWindow !== null

    implicitWidth: 44
    implicitHeight: Math.min(220, Math.max(60, titleText.implicitWidth + 36))

    Column {
        anchors.centerIn: parent
        spacing: Theme.spaceSmall

        // App Icon
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 18
            height: 18

            MaterialIcon {
                anchors.centerIn: parent
                iconName: WindowPort.activeIconName
                text: WindowPort.materialIcon || "desktop_windows"
                size: 18
                color: Colors.primary
            }
        }

        // Rotated Vertical Title matching Screenshot 2 & 3
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 20
            height: titleText.implicitWidth

            Text {
                id: titleText
                anchors.centerIn: parent
                text: root.displayTitle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBodySmall
                color: Colors.m3onSurfaceVariant
                rotation: 90
                elide: Text.ElideRight
                width: 160
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: Config.togglePopout("activewindow")
    }
}
