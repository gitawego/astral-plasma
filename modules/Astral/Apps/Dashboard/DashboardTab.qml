import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Astral.Kernel 1.0

Item {
    id: root

    /// Injected by the dashboard app.
    property var media: null
    property var metrics: null
    property var session: null
    property var shellState: null
    property var intents: null
    /// Injected list-model port; empty until the first shell fetch lands.
    property var weather: null
    /// Design tokens from the app's ThemePort (`design.theme` / `design.colors`).
    property var design: null
    readonly property var theme: design && design.theme ? design.theme : ({})
    readonly property var colors: design && design.colors ? design.colors : ({})

    implicitWidth: 940
    implicitHeight: 312

    readonly property alias mediaCardItem: mediaCard
    readonly property alias vizSwitcherItem: vizSwitchBtn
    readonly property alias mediaPrevBtnItem: mediaPrevBtn
    readonly property alias mediaPlayBtnItem: mediaPlayBtn
    readonly property alias mediaNextBtnItem: mediaNextBtn
    readonly property alias calendarCardItem: calendarCard
    readonly property alias calWidgetItem: calWidget
    readonly property alias telemetryCardItem: telemetryCard
    readonly property alias cpuBarItem: cpuMeter
    readonly property alias ramBarItem: ramMeter
    readonly property alias diskBarItem: diskMeter

    /// Configurable mascot / companion for the media card ("" = default bongocat.gif).
    readonly property string mascotSource: root.resolveMascotSource(
        root.shellState ? (root.shellState.bongoCatAvatar || "") : "")
    property alias mascotItem: mascotImg

    function resolveMascotSource(configured) {
        const p = (configured || "").trim();
        if (p === "") return "../../Kernel/theme/assets/bongocat.gif";
        if (p.startsWith("file://")) return p;
        return "file://" + p;
    }

    /// Durable avatar for the system-host card ("" = bundled default art).
    readonly property string hostAvatarSource: root.resolveAvatarSource(root.shellState ? root.shellState.hostAvatar : "")
    property alias hostAvatarImageItem: hostAvatarImg
    property alias hostAvatarCircle: avatarCircle
    property alias hostAvatarMaskItem: avatarMask
    property alias hostAvatarArtItem: avatarArt
    property alias hostAvatarBorderItem: avatarBorder

    // Circle background: configurable color + transparency (Config defaults
    // are white @ 0.2; literals keep the inert-harness case identical).
    readonly property string hostAvatarBgColor: (root.shellState && root.shellState.hostAvatarBg) ? root.shellState.hostAvatarBg : "#ffffff"
    readonly property real hostAvatarBgOpacity: (root.shellState && !isNaN(Number(root.shellState.hostAvatarBgOpacity)))
        ? Number(root.shellState.hostAvatarBgOpacity) : 0.2
    readonly property color hostAvatarBackgroundColor: root.resolveAvatarBg(hostAvatarBgColor, hostAvatarBgOpacity)
    readonly property bool hostAvatarBorderVisible: root.shellState ? Boolean(root.shellState.hostAvatarBorder !== false) : true

    /// "" -> bundled default art (relative to this file, so it resolves in
    /// the shell and in the offscreen test harness alike); absolute path ->
    /// file:// URL; an existing file:// URL passes through unchanged.
    function resolveAvatarSource(configured) {
        const p = (configured || "").trim();
        if (p !== "") {
            if (p.startsWith("file://")) return p;
            return "file://" + p;
        }
        if (theme.defaultHostAvatar && theme.defaultHostAvatar !== "") {
            return theme.defaultHostAvatar;
        }
        return "../../Kernel/theme/assets/dino.png";
    }

    /// Avatar-circle background from a configurable hex color + transparency.
    /// Invalid colors fall back to white; opacity clamps to 0..1 and falls
    /// back to the shipped default 0.2 (white @ 20%).
    function resolveAvatarBg(colorStr, opacity) {
        let a = Number(opacity);
        if (isNaN(a)) a = 0.2;
        a = Math.max(0, Math.min(1, a));
        const digits = String(colorStr === undefined || colorStr === null ? "" : colorStr)
            .trim().toLowerCase().replace(/^#/, "");
        if (!/^[0-9a-f]{6}$/.test(digits)) {
            return Qt.rgba(1, 1, 1, a);
        }
        const n = parseInt(digits, 16);
        return Qt.rgba(((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255, a);
    }

    // Suppresses the real calendar launch in offscreen tests; the pure date
    // computation and the dateClicked signal remain fully testable.
    property bool testMode: false

    readonly property bool isTargetVisible: testMode || (root.shellState !== null && visible)

    property var currentDate: new Date()
    Timer {
        interval: 1000
        running: root.isTargetVisible
        repeat: true
        triggeredOnStart: true
        onRunningChanged: {
            if (running) {
                root.currentDate = new Date();
            }
        }
        onTriggered: {
            const now = new Date();
            // The clock shows HH:mm and the calendar/day label only changes at
            // midnight. Reassigning currentDate every second invalidated all 42
            // day cells (and the layered cards around them) on a 1s cadence -
            // the measured periodic 140% spike while the dashboard was open.
            // Reassign only when the displayed minute (or day) actually changes.
            if (Qt.formatDateTime(now, "yyyy-MM-dd HH:mm") !== Qt.formatDateTime(root.currentDate, "yyyy-MM-dd HH:mm")) {
                root.currentDate = now;
            }
        }
    }

    Component.onCompleted: {
        if (!testMode && root.metrics !== null && root.metrics.registerClient) {
            root.metrics.registerClient(root, root.isTargetVisible);
        }
    }
    Component.onDestruction: {
        if (!testMode && root.metrics !== null && root.metrics.unregisterClient) {
            root.metrics.unregisterClient(root);
        }
    }
    onIsTargetVisibleChanged: {
        if (!testMode && root.metrics !== null && root.metrics.registerClient) {
            root.metrics.registerClient(root, root.isTargetVisible);
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: theme.spaceMedium

        // ========================================================
        // LEFT SECTION (2 rows: Row 0 has Weather + Host Card; Row 1 has Clock + Calendar + Sliders)
        // ========================================================
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: theme.spaceMedium

            // ROW 0: Weather + Host Profile
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 104
                Layout.minimumHeight: 104
                Layout.maximumHeight: 104
                Layout.fillHeight: false
                spacing: theme.spaceMedium

                // Card 1: Weather Widget (~260px)
                Card {
                    Layout.preferredWidth: 260
                    Layout.fillHeight: true
                    radius: theme.radiusGlassCard

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 16

                        MaterialIcon {
                            text: (root.weather && root.weather.weatherIcon) ? root.weather.weatherIcon : "wb_sunny"
                            size: 46
                            color: colors.primary
                        }

                        Column {
                            Layout.fillWidth: true
                            spacing: 3

                            Text {
                                text: (root.weather && root.weather.temp) ? root.weather.temp : "18°C"
                                font.family: theme.fontFamily
                                font.pixelSize: 26
                                font.weight: Font.DemiBold
                                color: colors.textMain
                                style: Text.Outline
                                styleColor: colors.glassTextHalo
                            }

                            Text {
                                text: (root.weather && root.weather.condition) ? root.weather.condition : "Clear"
                                font.family: theme.fontFamily
                                font.pixelSize: theme.fontBodyMedium
                                color: colors.textMuted
                                style: Text.Outline
                                styleColor: colors.glassTextHalo
                            }
                        }
                    }
                }

                // Card 2: User Profile & System Host Card (~430px)
                Card {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: theme.radiusGlassCard

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 18

                        // Avatar (durable, configurable via Settings > Dashboard)
                        Rectangle {
                            id: avatarCircle
                            width: 64
                            height: 64
                            radius: (theme.material && theme.material.surfaceStyle === "neon_cyber") ? 0 : 32
                            color: root.hostAvatarBackgroundColor
                            clip: true

                            // True-circle mask (repo album-cover pattern):
                            // Rectangle.clip only clips children to the bounding
                            // box, which let square image corners leak over the
                            // card - the mask clips the artwork to the radius.
                            Rectangle {
                                id: avatarMask
                                anchors.fill: parent
                                radius: (theme.material && theme.material.surfaceStyle === "neon_cyber") ? 0 : width / 2
                                color: "white"
                                visible: false
                                layer.enabled: true
                            }

                            Item {
                                id: avatarArt
                                anchors.fill: parent
                                layer.enabled: true
                                layer.effect: MultiEffect {
                                    maskEnabled: true
                                    maskSource: avatarMask
                                }

                                Image {
                                    id: hostAvatarImg
                                    anchors.fill: parent
                                    source: root.hostAvatarSource
                                    // CONTAIN + CENTER: the full image is always
                                    // visible, letterboxed and centered inside the
                                    // circle - the shell never crops or reframes;
                                    // choosing a correctly sized image is the
                                    // user's call. Transparent art shows the circle
                                    // tint underneath.
                                    fillMode: Image.PreserveAspectFit
                                }
                            }

                            // Inner border for crisp circle definition (stacked
                            // above the artwork, matching the album cover).
                            Rectangle {
                                id: avatarBorder
                                anchors.fill: parent
                                radius: (theme.material && theme.material.surfaceStyle === "neon_cyber") ? 0 : width / 2
                                color: "transparent"
                                visible: root.hostAvatarBorderVisible
                                border.color: (theme.material && theme.material.surfaceStyle === "neon_cyber") ? colors.primary : theme.borderSubtle
                                border.width: root.hostAvatarBorderVisible ? 1 : 0
                            }
                        }

                        // System info details
                        Column {
                            Layout.fillWidth: true
                            spacing: 4

                            Row {
                                spacing: 8
                                Text { text: "󰣇"; font.family: "JetBrainsMono Nerd Font"; color: colors.primary; font.pixelSize: 14 }
                                Text { text: ": " + ((root.metrics && root.metrics.distroName) || "CachyOS Linux"); font.family: theme.fontFamily; font.pixelSize: 13; font.weight: Font.Medium; color: colors.textOnSurface }
                            }
                            Row {
                                spacing: 8
                                Text { text: "󰨇"; font.family: "JetBrainsMono Nerd Font"; color: colors.primary; font.pixelSize: 14 }
                                Text { text: ": " + ((root.metrics && root.metrics.compositor) || "KDE Plasma 6 (KWin)"); font.family: theme.fontFamily; font.pixelSize: 12; color: colors.textOnSurfaceVariant }
                            }
                            Row {
                                spacing: 8
                                Text { text: "󰥔"; font.family: "JetBrainsMono Nerd Font"; color: colors.primary; font.pixelSize: 14 }
                                Text { text: ": " + (root.metrics.uptime || "up 2 hours, 15 minutes"); font.family: theme.fontFamily; font.pixelSize: 12; color: colors.textOnSurfaceVariant }
                            }
                        }
                    }
                }
            }

            // ROW 1: DateTime Clock + Monthly Calendar + Hardware Telemetry
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 196
                Layout.minimumHeight: 196
                Layout.maximumHeight: 196
                Layout.fillHeight: false
                spacing: theme.spaceMedium

                // Card 3: DateTime Clock (~104px)
                Card {
                    Layout.preferredWidth: 104
                    Layout.fillHeight: true
                    radius: theme.radiusGlassCard

                    Column {
                        anchors.centerIn: parent
                        spacing: 1

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Qt.formatDateTime(root.currentDate, "HH")
                            font.family: theme.fontFamily
                            font.pixelSize: 26
                            font.weight: Font.DemiBold
                            color: colors.textMain
                            style: Text.Outline
                            styleColor: colors.glassTextHalo
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "•••"
                            font.pixelSize: 10
                            color: colors.primary
                            style: Text.Outline
                            styleColor: colors.glassTextHalo
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Qt.formatDateTime(root.currentDate, "mm")
                            font.family: theme.fontFamily
                            font.pixelSize: 26
                            font.weight: Font.DemiBold
                            color: colors.textMain
                            style: Text.Outline
                            styleColor: colors.glassTextHalo
                        }
                        Item { width: 1; height: 6 }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Qt.formatDateTime(root.currentDate, "ddd, d MMM")
                            font.family: theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: colors.textMuted
                            style: Text.Outline
                            styleColor: colors.glassTextHalo
                        }
                    }
                }

                // Card 4: Month Calendar Grid (Enlarged, Aligned, Uncropped)
                Card {
                    id: calendarCard
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: theme.radiusGlassCard

                    Item {
                        id: calWidget
                        anchors.fill: parent
                        anchors.margins: 10

                        signal dateClicked(string isoDate)
                        property string lastClickedDate: ""

                        readonly property var today: new Date()
                        readonly property int currYear: today.getFullYear()
                        readonly property int currMonth: today.getMonth()
                        readonly property int currDay: today.getDate()

                        readonly property int daysInMonth: new Date(currYear, currMonth + 1, 0).getDate()
                        readonly property int daysInPrevMonth: new Date(currYear, currMonth, 0).getDate()
                        readonly property int startOffset: (new Date(currYear, currMonth, 1).getDay() + 6) % 7
                        readonly property int totalCells: (startOffset + daysInMonth > 35) ? 42 : 35

                        readonly property real cellWidth: 42
                        readonly property real cellHeight: 26
                        readonly property real colSpacing: 6
                        readonly property real headerColSpacing: colSpacing
                        readonly property real rowSpacing: 4
                        readonly property int fontSize: 13

                        /// Calendar date for a grid cell, accounting for the
                        /// leading/trailing overflow days with year rollover.
                        /// Returns { year, month (1-12), day }.
                        function dateForCell(cellIndex) {
                            var y = calWidget.currYear;
                            var m = calWidget.currMonth;
                            var d;
                            if (cellIndex < calWidget.startOffset) {
                                d = calWidget.daysInPrevMonth - calWidget.startOffset + cellIndex + 1;
                                m -= 1;
                                if (m < 0) {
                                    m = 11;
                                    y -= 1;
                                }
                            } else if (cellIndex >= calWidget.startOffset + calWidget.daysInMonth) {
                                d = cellIndex - calWidget.startOffset - calWidget.daysInMonth + 1;
                                m += 1;
                                if (m > 11) {
                                    m = 0;
                                    y += 1;
                                }
                            } else {
                                d = cellIndex - calWidget.startOffset + 1;
                            }
                            return { "year": y, "month": m + 1, "day": d };
                        }

                        /// Clicked day in YYYY-MM-DD form for the daemon's
                        /// `calendar open` command.
                        function isoForCell(cellIndex) {
                            var p = calWidget.dateForCell(cellIndex);
                            function pad(n) {
                                return (n < 10 ? "0" : "") + n;
                            }
                            return p.year + "-" + pad(p.month) + "-" + pad(p.day);
                        }

                        /// Open the system's default calendar application for
                        /// the clicked cell (data-driven via XDG MIME).
                        function openDateForCell(cellIndex) {
                            var iso = calWidget.isoForCell(cellIndex);
                            calWidget.lastClickedDate = iso;
                            calWidget.dateClicked(iso);
                            if (!root.testMode && root.session !== null && root.session.openCalendar) {
                                root.session.openCalendar(iso);
                            }
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: 6

                            // Weekday headers - identical colSpacing & cellWidth
                            Row {
                                spacing: calWidget.colSpacing
                                Repeater {
                                    model: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                                    Text {
                                        width: calWidget.cellWidth
                                        text: modelData
                                        font.family: theme.fontFamily
                                        font.pixelSize: calWidget.fontSize
                                        font.weight: Font.DemiBold
                                        color: colors.onSurfaceVariant
                                        style: Text.Outline
                                        styleColor: colors.glassTextHalo
                                        horizontalAlignment: Text.AlignHCenter
                                    }
                                }
                            }

                            // Calendar Days Grid (columns: 7, identical cellWidth & colSpacing)
                            Grid {
                                columns: 7
                                columnSpacing: calWidget.colSpacing
                                rowSpacing: calWidget.rowSpacing

                                Repeater {
                                    model: calWidget.totalCells

                                    delegate: Item {
                                        width: calWidget.cellWidth
                                        height: calWidget.cellHeight

                                        readonly property bool isPrevMonth: index < calWidget.startOffset
                                        readonly property bool isNextMonth: index >= (calWidget.startOffset + calWidget.daysInMonth)
                                        readonly property bool isCurrMonth: !isPrevMonth && !isNextMonth

                                        readonly property int dayNum: {
                                            if (isPrevMonth) {
                                                return calWidget.daysInPrevMonth - calWidget.startOffset + index + 1;
                                            } else if (isCurrMonth) {
                                                return index - calWidget.startOffset + 1;
                                            } else {
                                                return index - calWidget.startOffset - calWidget.daysInMonth + 1;
                                            }
                                        }

                                        readonly property bool isToday: isCurrMonth && (dayNum === calWidget.currDay)

                                        // Today highlight pill/circle
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 32
                                            height: 26
                                            radius: (theme.material && theme.material.surfaceStyle === "neon_cyber") ? 0 : 13
                                            visible: isToday
                                            color: colors.primary
                                        }

                                        // Hover halo for the interactive date cell.
                                        // Hidden on today's pill (zero-overlap partitioning:
                                        // two translucent fills would leave a dark seam).
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 32
                                            height: 26
                                            radius: (theme.material && theme.material.surfaceStyle === "neon_cyber") ? 0 : 13
                                            visible: dayHover.containsMouse && !isToday
                                            color: dayHover.pressed ? Qt.alpha(colors.primary, 0.32)
                                                                   : Qt.alpha(colors.primary, 0.18)
                                            opacity: dayHover.containsMouse ? 1.0 : 0.0
                                            Behavior on opacity {
                                                NumberAnimation {
                                                    duration: theme.animExpressiveFastEffects
                                                    easing.type: Easing.BezierSpline
                                                    easing.bezierCurve: theme.curveExpressiveFastEffects
                                                }
                                            }
                                        }

                                        Text {
                                            anchors.centerIn: parent
                                            text: dayNum
                                            font.family: theme.fontFamily
                                            font.pixelSize: calWidget.fontSize
                                            font.weight: isToday ? Font.Bold : (isCurrMonth ? Font.DemiBold : Font.Normal)
                                            color: isToday ? colors.textOnPrimary : (isCurrMonth ? colors.textOnSurface : Qt.alpha(colors.textOnSurfaceVariant, 0.45))
                                        }

                                        MouseArea {
                                            id: dayHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            Accessible.role: Accessible.Button
                                            Accessible.name: "Open calendar for " + calWidget.isoForCell(index)
                                            onClicked: calWidget.openDateForCell(index)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Card 5: Hardware Resource Telemetry Meters (~100px)
                Card {
                    id: telemetryCard
                    Layout.preferredWidth: 100
                    Layout.fillHeight: true
                    radius: theme.radiusGlassCard
                    interactive: true
                    hovered: teleHover.containsMouse

                    MouseArea {
                        id: teleHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.intents) {
                                root.intents.request("dashboard.show", { tab: "performance" });
                            }
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.topMargin: 12
                        anchors.bottomMargin: 14
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 0

                        // Hover stat badge
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: teleHover.containsMouse
                                ? (Math.round(root.metrics.cpuUsage * 100) + "% · " + Math.round(root.metrics.ramUsage * 100) + "% · " + Math.round(root.metrics.diskUsage * 100) + "%")
                                : ""
                            opacity: teleHover.containsMouse ? 1.0 : 0.0
                            font.family: theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Medium
                            color: colors.primary
                            style: Text.Outline
                            styleColor: colors.glassTextHalo
                            horizontalAlignment: Text.AlignHCenter

                            Behavior on opacity {
                                NumberAnimation { duration: theme.animExpressiveFastEffects }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                        }

                        // 3 Telemetry Pill Gauges (CPU, RAM, Disk)
                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 8

                            TelemetryBar {
                                id: cpuMeter
                                value: root.metrics.cpuUsage
                                barWidth: 12
                                nerdGlyph: "󰻠"
                                iconText: "cpu"
                                fillColor: root.metrics.cpuUsage > 0.85 ? colors.error : colors.primary
                                tooltipText: "CPU: " + Math.round(root.metrics.cpuUsage * 100) + "%"
                                height: 130
                            }

                            TelemetryBar {
                                id: ramMeter
                                value: root.metrics.ramUsage
                                barWidth: 12
                                nerdGlyph: "󰍛"
                                iconText: "memory"
                                fillColor: root.metrics.ramUsage > 0.85 ? colors.error : colors.secondary
                                tooltipText: "RAM: " + Math.round(root.metrics.ramUsage * 100) + "%"
                                height: 130
                            }

                            TelemetryBar {
                                id: diskMeter
                                value: root.metrics.diskUsage
                                barWidth: 12
                                nerdGlyph: "󰋊"
                                iconText: "hard_drive"
                                fillColor: root.metrics.diskUsage > 0.85 ? colors.error : (typeof colors.tertiary !== "undefined" ? colors.tertiary : colors.primary)
                                tooltipText: "Disk: " + Math.round(root.metrics.diskUsage * 100) + "%"
                                height: 130
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                        }
                    }
                }
            }
        }

        // ========================================================
        // RIGHT SECTION: Card 6 Tall Media Player (Spanning full height ~315px, width ~215px)
        // ========================================================
        Card {
            id: mediaCard
            Layout.preferredWidth: 220
            Layout.fillHeight: true
            radius: theme.radiusGlassCard
            clip: true

            readonly property string style: root.shellState ? root.shellState.mediaVisualizerStyle : "radial"
            readonly property bool isSpeakerStyle: style === "speaker" || style === "heatmap"
            readonly property bool isCyberpunk: (theme.isCyberpunk)
            readonly property bool showOrbitalRing: (true ? theme.mediaOrbitalRing : true)
            readonly property bool isCircularCover: (true ? theme.mediaCircularCover : true)

            // Visualizer Switcher Pill Button (Top-Right of Media Card - Hidden in Cyberpunk)
            LiquidGlassButton {
                id: vizSwitchBtn
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 8
                anchors.rightMargin: 8
                z: 50
                implicitWidth: 28
                implicitHeight: 28
                paddingHorizontal: 6
                paddingVertical: 6
                iconText: "equalizer"
                iconSize: 14
                elevation: 4
                visible: mediaCard.showOrbitalRing && !mediaCard.isCyberpunk
                onClicked: {
                    if (root.intents) {
                        root.intents.request("media.visualizerStyle", {
                            style: mediaCard.isSpeakerStyle ? "radial" : "speaker"
                        });
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: 12
                anchors.bottomMargin: 8
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 0

                // Album artwork container with dynamic visualizer / progress
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: mediaCard.isCircularCover ? 104 : 96
                    Layout.preferredHeight: mediaCard.isCircularCover ? 104 : 96

                    // 1. Dynamic Audio Heatmap Wave Ring & Thermal Aura (Speaker / Heatmap Style - Non-Cyberpunk)
                    HeatmapCoverRing {
                        anchors.centerIn: parent
                        innerRadius: 38
                        outerRadius: 46
                        visible: mediaCard.showOrbitalRing && mediaCard.isSpeakerStyle && !mediaCard.isCyberpunk
                        isTargetVisible: root.isTargetVisible && visible
                    }

                    // 2. Radial Audio Spectrum Halo Ring (Radial Style or Cyberpunk)
                    RadialCoverRing {
                        anchors.centerIn: parent
                        innerRadius: 42
                        visible: mediaCard.showOrbitalRing && (!mediaCard.isSpeakerStyle || mediaCard.isCyberpunk)
                        isTargetVisible: root.isTargetVisible && visible
                    }

                    // Circular Progress ring (Only in non-cyberpunk orbital ring mode)
                    Canvas {
                        id: mediaProgRing
                        anchors.fill: parent
                        visible: mediaCard.showOrbitalRing && !mediaCard.isCyberpunk
                        property real prog: root.media.progress

                        onProgChanged: if (root.isTargetVisible && visible) requestPaint()
                        onVisibleChanged: if (visible && root.isTargetVisible) requestPaint()
                        Connections {
                            target: root
                            function onIsTargetVisibleChanged() {
                                if (root.isTargetVisible && mediaProgRing.visible) mediaProgRing.requestPaint();
                            }
                        }
                        onPaint: {
                            var ctx = getContext("2d");
                            ctx.reset();
                            var cx = width / 2;
                            var cy = height / 2;
                            var r = (width - 8) / 2;

                            // Background arc track
                            ctx.beginPath();
                            ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                            ctx.strokeStyle = Qt.alpha(colors.outline, 0.22);
                            ctx.lineWidth = 3.5;
                            ctx.stroke();

                            // Active progress arc
                            if (prog > 0) {
                                ctx.beginPath();
                                ctx.arc(cx, cy, r, -0.5 * Math.PI, -0.5 * Math.PI + Math.min(1.0, prog) * 2 * Math.PI);
                                ctx.strokeStyle = colors.primary;
                                ctx.lineWidth = 3.5;
                                ctx.lineCap = "round";
                                ctx.stroke();
                            }
                        }
                    }

                    // Cyber HUD Corner Brackets framing the artwork container
                    Item {
                        anchors.fill: parent
                        visible: mediaCard.isCyberpunk

                        // Top-Left Bracket
                        Item {
                            anchors.top: parent.top; anchors.left: parent.left
                            width: 8; height: 8
                            Rectangle { anchors.top: parent.top; anchors.left: parent.left; width: 8; height: 1; color: colors.primary }
                            Rectangle { anchors.top: parent.top; anchors.left: parent.left; width: 1; height: 8; color: colors.primary }
                        }
                        // Top-Right Bracket
                        Item {
                            anchors.top: parent.top; anchors.right: parent.right
                            width: 8; height: 8
                            Rectangle { anchors.top: parent.top; anchors.right: parent.right; width: 8; height: 1; color: colors.primary }
                            Rectangle { anchors.top: parent.top; anchors.right: parent.right; width: 1; height: 8; color: colors.primary }
                        }
                        // Bottom-Left Bracket
                        Item {
                            anchors.bottom: parent.bottom; anchors.left: parent.left
                            width: 8; height: 8
                            Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; width: 8; height: 1; color: colors.primary }
                            Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; width: 1; height: 8; color: colors.primary }
                        }
                        // Bottom-Right Bracket
                        Item {
                            anchors.bottom: parent.bottom; anchors.right: parent.right
                            width: 8; height: 8
                            Rectangle { anchors.bottom: parent.bottom; anchors.right: parent.right; width: 8; height: 1; color: colors.primary }
                            Rectangle { anchors.bottom: parent.bottom; anchors.right: parent.right; width: 1; height: 8; color: colors.primary }
                        }
                    }

                    // Album artwork tile in center with audio beat bounce
                    Item {
                        id: albumCenterCircle
                        anchors.centerIn: parent
                        width: mediaCard.isCircularCover ? 74 : 88
                        height: width
                        scale: beatBounce.value

                        MotionValue {
                            id: beatBounce
                            // The beat comes from the media port, not from the kernel
                            // singleton: an app cannot import `AudioVisualizer`, and the
                            // `typeof` guard made this silently `undefined` (spec C.31).
                            readonly property bool audioLive: root.media !== null
                                && root.media.audioActive === true
                                && Number(root.media.audioBeat || 0) > 0.05
                            animated: root.isTargetVisible && audioLive
                            duration: 80
                            bezier: theme.curveExpressiveFastEffects
                            target: audioLive && root.isTargetVisible
                                ? (1.0 + Math.min(mediaCard.isCyberpunk ? 0.04 : 0.12,
                                                 Number(root.media.audioBeat || 0) * (mediaCard.isCyberpunk ? 0.04 : 0.10)))
                                : 1.0
                        }

                        // Mask geometry (circle in liquid/nordic, square in cyberpunk)
                        Rectangle {
                            id: dashCircleMask
                            anchors.fill: parent
                            radius: mediaCard.isCircularCover ? width / 2 : 0
                            color: "white"
                            visible: false
                            layer.enabled: true
                        }

                        // Fallback placeholder (drawn underneath)
                        Rectangle {
                            anchors.fill: parent
                            radius: mediaCard.isCircularCover ? width / 2 : 0
                            color: mediaCard.isCyberpunk ? Qt.rgba(0.04, 0.04, 0.08, 0.95) : colors.primaryContainer

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: "music_note"
                                size: mediaCard.isCircularCover ? 32 : 36
                                color: mediaCard.isCyberpunk ? colors.primary : colors.onPrimaryContainer
                            }
                        }

                        // Cover Image masked strictly to the boundary
                        Item {
                            anchors.fill: parent
                            visible: root.media.artUrl.length > 0 && dashCoverImg.status === Image.Ready
                            rotation: (!theme.mediaVinylSpin) ? 0 : (coverPacer.phase * 360)

                            Item {
                                anchors.centerIn: parent
                                width: mediaCard.isCircularCover ? (parent.width * 1.45) : parent.width
                                height: width

                                MotionPacer {
                                    id: coverPacer
                                    running: (true ? theme.mediaVinylSpin : true) && root.isTargetVisible && root.media.isPlaying
                                    period: 22000
                                }

                                Image {
                                    id: dashCoverImg
                                    anchors.fill: parent
                                    source: root.media.artUrl || ""
                                    fillMode: Image.PreserveAspectCrop
                                    // Serve the cover at the shared artwork budget, not at
                                    // whatever resolution the provider gave us.
                                    sourceSize.width: theme.mediaArtPreviewEdge
                                    sourceSize.height: theme.mediaArtPreviewEdge
                                }
                            }

                            layer.enabled: true
                            layer.effect: MultiEffect {
                                maskEnabled: true
                                maskSource: dashCircleMask
                            }
                        }

                        // Inner border for crisp definition
                        Rectangle {
                            anchors.fill: parent
                            radius: mediaCard.isCircularCover ? width / 2 : 0
                            color: "transparent"
                            border.color: mediaCard.isCyberpunk ? colors.primary : Qt.rgba(1, 1, 1, 0.15)
                            border.width: 1
                        }
                    }


                }


                // Spacer between Cover and Title
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 10
                }

                // Track Title
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: parent.width - 16
                    text: root.media.title || "No Media Playing"
                    font.family: theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: colors.onSurface
                    style: Text.Outline
                    styleColor: colors.glassTextHalo
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                Item { Layout.preferredHeight: 2 }

                // Album
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: parent.width - 16
                    visible: (root.media !== null) && root.media.album && root.media.album.length > 0
                    text: (root.media !== null) ? (root.media.album || "") : ""
                    font.family: theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: colors.onSurfaceVariant
                    style: Text.Outline
                    styleColor: colors.glassTextHalo
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                Item {
                    visible: (root.media !== null) && root.media.album && root.media.album.length > 0
                    Layout.preferredHeight: 2
                }

                // Artist
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: parent.width - 16
                    text: root.media.artist || "Unknown Artist"
                    font.family: theme.fontFamily
                    font.pixelSize: 11
                    color: Qt.alpha(colors.onSurfaceVariant, 0.75)
                    style: Text.Outline
                    styleColor: colors.glassTextHalo
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                // Spacer between Text and Controls
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: mediaCard.isCyberpunk ? 4 : 8
                }

                // Cyberpunk Linear Progress Bar with HUD Seek Track
                Item {
                    id: cyberProgressBar
                    visible: mediaCard.isCyberpunk
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: parent.width - 24
                    Layout.preferredHeight: 12

                    readonly property real effectiveProgress: (dashSeekMouse.isDragging)
                        ? dashSeekMouse.dragRatio
                        : Math.min(1.0, Math.max(0.0, root.media.progress || 0.0))

                    // Progress Track Background
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 3
                        color: Qt.alpha(colors.primary, 0.15)
                        border.color: Qt.alpha(colors.primary, 0.30)
                        border.width: 1
                    }

                    // Progress Fill (Laser Cyan)
                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        height: 3
                        width: Math.max(0, Math.min(parent.width, parent.width * cyberProgressBar.effectiveProgress))
                        color: colors.primary
                    }

                    // Playhead Indicator (Magenta tick)
                    Rectangle {
                        visible: cyberProgressBar.effectiveProgress > 0.0
                        x: Math.max(0, Math.min(parent.width - 3, parent.width * cyberProgressBar.effectiveProgress - 1.5))
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3
                        height: 9
                        color: colors.secondary
                        opacity: ((root.media !== null) && root.media.canSeek) ? 1.0 : 0.60
                    }

                    // Interactive Seek MouseArea
                    MouseArea {
                        id: dashSeekMouse
                        anchors.fill: parent
                        anchors.margins: -4
                        enabled: (root.media !== null) && root.media.canSeek && root.media.length > 0
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

                        property bool isDragging: false
                        property real dragRatio: 0.0

                        onPressed: function(mouse) {
                            if (!enabled) return;
                            isDragging = true;
                            dragRatio = Math.max(0.0, Math.min(1.0, mouse.x / width));
                        }
                        onPositionChanged: function(mouse) {
                            if (isDragging) {
                                dragRatio = Math.max(0.0, Math.min(1.0, mouse.x / width));
                            }
                        }
                        onReleased: function(mouse) {
                            if (isDragging) {
                                isDragging = false;
                                var ratio = Math.max(0.0, Math.min(1.0, mouse.x / width));
                                root.media.seekTo(ratio);
                            }
                        }
                        onCanceled: function() {
                            isDragging = false;
                        }
                        onClicked: function(mouse) {
                            if (!enabled) return;
                            var ratio = Math.max(0.0, Math.min(1.0, mouse.x / width));
                            root.media.seekTo(ratio);
                        }
                    }
                }


                // Spacer before Controls
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: mediaCard.isCyberpunk ? 6 : 8
                }


                // Playback Controls Row
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 8

                    LiquidGlassButton {
                        id: mediaPrevBtn
                        iconText: "skip_previous"
                        iconSize: 15
                        implicitWidth: 32
                        implicitHeight: 32
                        paddingHorizontal: 6
                        paddingVertical: 6
                        elevation: 4
                        interactive: (root.media !== null) ? root.media.canGoPrevious : true
                        opacity: ((root.media !== null) ? root.media.canGoPrevious : true) ? 1.0 : 0.45
                        onClicked: root.media.previous()
                    }
                    LiquidGlassButton {
                        id: mediaPlayBtn
                        iconText: (root.media !== null && root.media.isPlaying) ? "pause" : "play_arrow"
                        iconSize: 18
                        isPrimary: true
                        implicitWidth: 38
                        implicitHeight: 38
                        paddingHorizontal: 8
                        paddingVertical: 8
                        elevation: 6
                        onClicked: root.media.toggle()
                    }
                    LiquidGlassButton {
                        id: mediaNextBtn
                        iconText: "skip_next"
                        iconSize: 15
                        implicitWidth: 32
                        implicitHeight: 32
                        paddingHorizontal: 6
                        paddingVertical: 6
                        elevation: 4
                        interactive: (root.media !== null) ? root.media.canGoNext : true
                        opacity: ((root.media !== null) ? root.media.canGoNext : true) ? 1.0 : 0.45
                        onClicked: root.media.next()
                    }
                }

                // Flexible spacer absorbing remaining height
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 4
                }

                // Animated Mascot / Companion (Configurable Bongo Cat)
                AnimatedImage {
                    id: mascotImg
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 76
                    Layout.preferredHeight: 44
                    source: root.mascotSource
                    playing: root.isTargetVisible && ((root.media !== null) ? root.media.isPlaying : false)
                    fillMode: Image.PreserveAspectFit
                }
            }
        }
    }
}
