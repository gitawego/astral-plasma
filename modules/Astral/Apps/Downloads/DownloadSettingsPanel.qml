import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Astral.Kernel 1.0
import "DownloadSettingsMath.js" as SettingsMath

/// Transfer settings, designed as a console rather than a settings page.
///
/// One continuous sheet inside the manager window. The three numeric knobs are
/// the subject, so they lead: a live equation (parallel files × connections
/// each = total connections) sits above the controls that produce it, in the
/// shell's monospace face. There is no second page title and no stack of
/// identical cards - section eyebrows, hairline rules, and one accent.
///
/// Same Config setters and engine push as Settings > Downloads; the all-in-one
/// hub remains the canonical page.
Rectangle {
    id: sheet

    /// Design tokens from the downloads app's ThemePort.
    property var design: null
    readonly property var theme: design && design.theme ? design.theme : ({})
    readonly property var colors: design && design.colors ? design.colors : ({})

    /// Injected by the downloads app: the shell's live download service and ports.
    property var downloads: null
    property var shellState: null
    property var intents: null

    signal closeRequested()

    readonly property int pad: 22

    readonly property string dir: sheet.shellState ? sheet.shellState.downloadsDir : ""
        ? (sheet.shellState ? sheet.shellState.downloadsDir : "") : ""
    readonly property int splitParts: sheet.shellState ? sheet.shellState.downloadsSplit : 1
        ? (sheet.shellState ? sheet.shellState.downloadsSplit : false) : 4
    readonly property int parallelDownloads: sheet.shellState ? sheet.shellState.downloadsMaxConcurrent : 3
        ? (sheet.shellState ? sheet.shellState.downloadsMaxConcurrent : 3) : 5
    readonly property int speedLimitKbps: sheet.shellState ? sheet.shellState.downloadsSpeedLimit : 0
        ? (sheet.shellState ? sheet.shellState.downloadsSpeedLimit : 0) : 0
    readonly property bool borderEffect: sheet.shellState ? sheet.shellState.downloadsBorderEffect !== false : true
        ? (sheet.shellState ? sheet.shellState.downloadsBorderEffect : true) : true

    readonly property int capacity: SettingsMath.capacity(sheet.parallelDownloads, sheet.splitParts)
    readonly property string speedText: SettingsMath.formatKbps(sheet.speedLimitKbps)
    readonly property string engineVersion: (sheet.downloads !== null && sheet.downloads.ariaVersion)
        ? String(sheet.downloads.ariaVersion) : ""

    implicitWidth: 660
    implicitHeight: content.implicitHeight + sheet.pad * 2
    radius: theme.radiusGlassModal !== undefined ? theme.radiusGlassModal : 24
    color: colors.surfaceContainerHigh !== undefined ? colors.surfaceContainerHigh : "#2b2930"
    border.width: 1
    border.color: (colors.glassBorderSpecular)
        ? colors.glassBorderSpecular : Qt.rgba(1, 1, 1, 0.18)
    clip: true

    // --- The single write path (same setters as Settings > Downloads) -------

    function chooseDir(path) {
        const value = String(path || "").trim();
        sheet.intents && sheet.intents.request("downloads.dir", { value: value });
        sheet.pushToEngine();
    }

    function applyDirectory(value) {
        if (sheet.intents) sheet.intents.request("downloads.dir", { value: String(value) });
    }

    function applySplit(value) {
        if (sheet.intents) sheet.intents.request("downloads.split", { value: SettingsMath.parts(value) });
    }

    function applyParallel(value) {
        if (sheet.intents) sheet.intents.request("downloads.maxConcurrent", { value: SettingsMath.parallel(value) });
    }

    function applySpeed(value) {
        if (sheet.intents) sheet.intents.request("downloads.speedLimit", { value: SettingsMath.speedKbps(value) });
    }

    function applyBorderEffect(enabled) {
        if (sheet.intents) sheet.intents.request("downloads.borderEffect", { value: Boolean(enabled) });
    }

    function pushToEngine() {
        if (sheet.downloads !== null
                && typeof sheet.downloads.applyEngineSettings === "function") {
            sheet.downloads.applyEngineSettings();
        }
    }

    onDirChanged: {
        if (pathInput && !pathInput.activeFocus) pathInput.text = sheet.dir;
    }

    FolderDialog {
        id: folderDialog
        title: "Download folder"
        onAccepted: {
            const picked = String(selectedFolder).replace(/^file:\/\//, "");
            pathInput.text = picked;
            sheet.chooseDir(picked);
        }
    }

    SmoothFlickable {
        id: scroll
        anchors.fill: parent
        anchors.margins: sheet.pad
        contentWidth: width
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: content
            width: scroll.width
            spacing: 16

            // ---- Identity: one title, no "Download Settings" echo ----------
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        text: "Transfer settings"
                        font.family: theme.fontFamily
                        font.pixelSize: theme.fontTitleSmall
                        font.weight: Font.DemiBold
                        color: colors.textOnSurface
                    }

                    Text {
                        text: "Applies to the running aria2 engine"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.textOnSurfaceVariant
                    }
                }

            }

            // ---- The signature: the capacity equation, live -----------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: equation.implicitHeight + 24
                radius: theme.radiusMedium
                color: Qt.alpha(colors.primary, 0.09)
                border.width: 1
                border.color: Qt.alpha(colors.primary, 0.20)

                RowLayout {
                    id: equation
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    anchors.topMargin: 12
                    anchors.bottomMargin: 12
                    spacing: 14

                    ColumnLayout {
                        spacing: 0
                        Text {
                            text: String(sheet.parallelDownloads)
                            font.family: theme.fontMonospace
                            font.pixelSize: 24
                            font.weight: Font.DemiBold
                            color: colors.primary
                        }
                        Text {
                            text: "files at once"
                            font.family: theme.fontFamily
                            font.pixelSize: 10
                            color: colors.textOnSurfaceVariant
                        }
                    }

                    Text {
                        text: "×"
                        font.family: theme.fontMonospace
                        font.pixelSize: 14
                        color: colors.textOnSurfaceVariant
                    }

                    ColumnLayout {
                        spacing: 0
                        Text {
                            text: String(sheet.splitParts)
                            font.family: theme.fontMonospace
                            font.pixelSize: 24
                            font.weight: Font.DemiBold
                            color: colors.primary
                        }
                        Text {
                            text: "connections each"
                            font.family: theme.fontFamily
                            font.pixelSize: 10
                            color: colors.textOnSurfaceVariant
                        }
                    }

                    Text {
                        text: "="
                        font.family: theme.fontMonospace
                        font.pixelSize: 14
                        color: colors.textOnSurfaceVariant
                    }

                    ColumnLayout {
                        spacing: 0
                        Text {
                            text: String(sheet.capacity)
                            font.family: theme.fontMonospace
                            font.pixelSize: 24
                            font.weight: Font.Bold
                            color: colors.textOnSurface
                        }
                        Text {
                            text: "total connections"
                            font.family: theme.fontFamily
                            font.pixelSize: 10
                            color: colors.textOnSurfaceVariant
                        }
                    }

                    Item { Layout.fillWidth: true }

                    ColumnLayout {
                        spacing: 1
                        Text {
                            Layout.alignment: Qt.AlignRight
                            text: (sheet.engineVersion !== "" ? "aria2 " + sheet.engineVersion : "aria2")
                            font.family: theme.fontMonospace
                            font.pixelSize: 10
                            color: colors.textOnSurfaceVariant
                        }
                    }
                }
            }

            // ---- Destination ------------------------------------------------
            Text {
                text: "DESTINATION"
                font.family: theme.fontFamily
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.letterSpacing: 1.2
                color: colors.textOnSurfaceVariant
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 44
                radius: theme.radiusMedium
                color: colors.surfaceContainer
                border.width: 1
                border.color: pathInput.activeFocus ? colors.primary : theme.borderSubtle

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 8
                    spacing: 8

                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 20

                        TextInput {
                            id: pathInput
                            anchors.fill: parent
                            text: sheet.dir
                            color: colors.textOnSurface
                            font.family: theme.fontMonospace
                            font.pixelSize: 12
                            selectByMouse: true
                            onEditingFinished: sheet.chooseDir(text)
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            visible: pathInput.text.length === 0
                            text: "~/Downloads"
                            font.family: theme.fontMonospace
                            font.pixelSize: 12
                            color: colors.textOnSurfaceVariant
                        }
                    }

                    Rectangle {
                        implicitWidth: browseText.implicitWidth + 14
                        implicitHeight: 26
                        radius: 13
                        color: browseHover.hovered ? Qt.alpha(colors.primary, 0.16) : "transparent"

                        Text {
                            id: browseText
                            anchors.centerIn: parent
                            text: "Browse"
                            font.family: theme.fontFamily
                            font.pixelSize: 11
                            color: colors.primary
                        }

                        HoverHandler { id: browseHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: folderDialog.open()
                        }
                    }

                    Rectangle {
                        implicitWidth: defaultText.implicitWidth + 10
                        implicitHeight: 26
                        radius: 13
                        color: defaultHover.hovered ? Qt.alpha(colors.textOnSurface, 0.08) : "transparent"

                        Text {
                            id: defaultText
                            anchors.centerIn: parent
                            text: "Default"
                            font.family: theme.fontFamily
                            font.pixelSize: 11
                            color: colors.textOnSurfaceVariant
                        }

                        HoverHandler { id: defaultHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                pathInput.text = "";
                                sheet.chooseDir("");
                            }
                        }
                    }
                }
            }

            Text {
                text: "Empty uses aria2's default (~/Downloads)"
                font.family: theme.fontFamily
                font.pixelSize: 10
                color: colors.textOnSurfaceVariant
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: theme.borderSubtle
            }

            // ---- Numeric knobs: two columns, one equation -------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: 20

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "PARALLEL DOWNLOADS"
                        font.family: theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.2
                        color: colors.textOnSurfaceVariant
                    }

                    RowLayout {
                        spacing: 10

                        Rectangle {
                            implicitWidth: 30
                            implicitHeight: 30
                            radius: 15
                            color: parMinus.containsMouse && sheet.parallelDownloads > 1
                                ? Qt.alpha(colors.primary, 0.16) : "transparent"
                            border.width: 1
                            border.color: sheet.parallelDownloads > 1 ? theme.borderSubtle : "transparent"

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: "remove"
                                size: 14
                                color: colors.textOnSurfaceVariant
                                opacity: sheet.parallelDownloads > 1 ? 1 : 0.3
                            }

                            MouseArea {
                                id: parMinus
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: sheet.parallelDownloads > 1
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: sheet.applyParallel(sheet.parallelDownloads - 1)
                            }
                        }

                        Text {
                            Layout.preferredWidth: 34
                            horizontalAlignment: Text.AlignHCenter
                            text: String(sheet.parallelDownloads)
                            font.family: theme.fontMonospace
                            font.pixelSize: 24
                            font.weight: Font.DemiBold
                            color: colors.textOnSurface
                        }

                        Rectangle {
                            implicitWidth: 30
                            implicitHeight: 30
                            radius: 15
                            color: parPlus.containsMouse && sheet.parallelDownloads < 16
                                ? Qt.alpha(colors.primary, 0.16) : "transparent"
                            border.width: 1
                            border.color: sheet.parallelDownloads < 16 ? theme.borderSubtle : "transparent"

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: "add"
                                size: 14
                                color: colors.textOnSurfaceVariant
                                opacity: sheet.parallelDownloads < 16 ? 1 : 0.3
                            }

                            MouseArea {
                                id: parPlus
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: sheet.parallelDownloads < 16
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: sheet.applyParallel(sheet.parallelDownloads + 1)
                            }
                        }
                    }

                    Text {
                        text: "files at once"
                        font.family: theme.fontFamily
                        font.pixelSize: 10
                        color: colors.textOnSurfaceVariant
                    }
                }

                Rectangle {
                    implicitWidth: 1
                    Layout.fillHeight: true
                    color: theme.borderSubtle
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "CONNECTIONS PER DOWNLOAD"
                        font.family: theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.2
                        color: colors.textOnSurfaceVariant
                    }

                    RowLayout {
                        spacing: 10

                        Rectangle {
                            implicitWidth: 30
                            implicitHeight: 30
                            radius: 15
                            color: conMinus.containsMouse && sheet.splitParts > 1
                                ? Qt.alpha(colors.primary, 0.16) : "transparent"
                            border.width: 1
                            border.color: sheet.splitParts > 1 ? theme.borderSubtle : "transparent"

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: "remove"
                                size: 14
                                color: colors.textOnSurfaceVariant
                                opacity: sheet.splitParts > 1 ? 1 : 0.3
                            }

                            MouseArea {
                                id: conMinus
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: sheet.splitParts > 1
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: sheet.applySplit(sheet.splitParts - 1)
                            }
                        }

                        Text {
                            Layout.preferredWidth: 34
                            horizontalAlignment: Text.AlignHCenter
                            text: String(sheet.splitParts)
                            font.family: theme.fontMonospace
                            font.pixelSize: 24
                            font.weight: Font.DemiBold
                            color: colors.textOnSurface
                        }

                        Rectangle {
                            implicitWidth: 30
                            implicitHeight: 30
                            radius: 15
                            color: conPlus.containsMouse && sheet.splitParts < 16
                                ? Qt.alpha(colors.primary, 0.16) : "transparent"
                            border.width: 1
                            border.color: sheet.splitParts < 16 ? theme.borderSubtle : "transparent"

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: "add"
                                size: 14
                                color: colors.textOnSurfaceVariant
                                opacity: sheet.splitParts < 16 ? 1 : 0.3
                            }

                            MouseArea {
                                id: conPlus
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: sheet.splitParts < 16
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: sheet.applySplit(sheet.splitParts + 1)
                            }
                        }
                    }

                    Text {
                        text: "per file"
                        font.family: theme.fontFamily
                        font.pixelSize: 10
                        color: colors.textOnSurfaceVariant
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: theme.borderSubtle
            }

            // ---- Speed cap --------------------------------------------------
            RowLayout {
                Layout.fillWidth: true

                Text {
                    Layout.fillWidth: true
                    text: "SPEED CAP"
                    font.family: theme.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.2
                    color: colors.textOnSurfaceVariant
                }

                Text {
                    text: sheet.speedText
                    font.family: theme.fontMonospace
                    font.pixelSize: 12
                    color: sheet.speedLimitKbps > 0 ? colors.primary : colors.textOnSurface
                }
            }

            Item {
                id: speedArea
                Layout.fillWidth: true
                implicitHeight: 26

                readonly property real ratio: Math.max(0, Math.min(1, sheet.speedLimitKbps / 10000))

                Rectangle {
                    id: speedTrack
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 6
                    radius: 3
                    color: Qt.alpha(colors.textOnSurface, 0.18)
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: speedTrack.width * speedArea.ratio
                    height: 6
                    radius: 3
                    color: colors.primary
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(0, Math.min(speedTrack.width - 16, speedTrack.width * speedArea.ratio - 8))
                    width: 16
                    height: 16
                    radius: 8
                    color: colors.primary
                    border.width: 2
                    border.color: colors.surfaceContainerHigh
                }

                MouseArea {
                    anchors.fill: parent
                    function commit(x) {
                        const ratio = Math.max(0, Math.min(1, x / width));
                        sheet.applySpeed(Math.round(ratio * 10000 / 100) * 100);
                    }
                    onPressed: mouse => commit(mouse.x)
                    onPositionChanged: mouse => {
                        if (pressed) commit(mouse.x);
                    }
                }
            }

            Text {
                text: "0 = no limit · aria2 --max-overall-download-limit"
                font.family: theme.fontFamily
                font.pixelSize: 10
                color: colors.textOnSurfaceVariant
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: theme.borderSubtle
            }

            // ---- Screen-edge HUD -------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: "SCREEN-EDGE HUD"
                        font.family: theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.2
                        color: colors.textOnSurfaceVariant
                    }

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: "Progress and speed around the screen while a download is running"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.textOnSurfaceVariant
                    }
                }

                Rectangle {
                    id: hudSwitch
                    implicitWidth: 44
                    implicitHeight: 24
                    radius: 12
                    color: sheet.borderEffect ? colors.primary : colors.surfaceContainerHighest

                    Rectangle {
                        width: 20
                        height: 20
                        radius: 10
                        y: 2
                        x: sheet.borderEffect ? 22 : 2
                        color: sheet.borderEffect ? colors.textOnPrimary : colors.textOnSurfaceVariant
                        Behavior on x {
                            NumberAnimation {
                                duration: theme.animExpressiveFastSpatial
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: theme.curveExpressiveFastSpatial
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sheet.setBorder(!sheet.borderEffect)
                    }
                }
            }

            Item { Layout.preferredHeight: 4 }

            // ---- One exit ---------------------------------------------------
            RowLayout {
                Layout.fillWidth: true

                Item { Layout.fillWidth: true }

                PillButton {
                    label: "Done"
                    variant: "filled"
                    active: true
                    onClicked: sheet.closeRequested()
                }
            }
        }
    }
}
