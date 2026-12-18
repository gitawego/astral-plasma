import QtQuick
import QtQuick.Layouts
import Astral.Kernel 1.0

import "./DashboardTabs.js" as DashboardTabs
import "../../Kernel/services"
import Astral.Kernel.Host 1.0

Item {
    id: root

    property real dropX: (parent.width - dropW) / 2
    property real dropW: (root.shellState && root.shellState.dashboardWidth) || 980
    /// Top-border thickness the shell welds the dashboard under. slideBody
    /// starts its content clip below this line so the content can never cover
    /// the top border while it slides in.
    property real frameInset: 0
    /// Layout padding, guarded for the offscreen harness (which has no injected
    /// design port and therefore falls back to the shipped spacing).
    readonly property real padLarge: (theme.padLarge !== undefined)
        ? theme.padLarge : 16
    readonly property real targetDropH: cardLayout.implicitHeight > 0
        ? (cardLayout.implicitHeight + root.padLarge * 2)
        : 440
    // The envelope follows the content while the drawer is opening/closing or
    // a tab changes. Once settled the live binding is broken (freezeDropH): a
    // media title, clock tick, or metrics sample changing the content's
    // implicit height must not re-run the 500ms height Behavior and repaint
    // the whole glass card - that was the periodic stutter under load.
    property real dropH: targetDropH
    property bool tabSwitchHold: false
    property bool dropHFrozen: false
    /// False during component construction: the initial activeTab fallback must
    /// not look like a user tab switch (it would override a caller-set dropH).
    property bool ready: false

    Component.onCompleted: root.ready = true

    function freezeDropH() {
        if (root.dropHFrozen) return;
        root.dropH = root.dropH; // assignment removes the binding
        root.dropHFrozen = true;
    }

    function restoreDropH() {
        if (!root.dropHFrozen) return;
        root.dropH = Qt.binding(function () { return root.targetDropH; });
        root.dropHFrozen = false;
    }

    onOffsetProgressChanged: {
        if (root.isOpen && root.offsetProgress >= 0.999) root.freezeDropH();
    }

    onIsOpenChanged: {
        if (!root.isOpen) root.restoreDropH();
    }

    onTargetDropHChanged: {
        if (root.tabSwitchHold && root.isOpen) root.dropH = Math.max(1, root.targetDropH);
    }

    Timer {
        id: tabSwitchTimer
        interval: 600
        repeat: false
        onTriggered: root.tabSwitchHold = false
    }

    Behavior on dropH {
        // Animate the envelope only while the drawer is opening/closing, or for
        // the one deliberate tab-switch resize. While settled it is frozen.
        enabled: root.tabSwitchHold || !root.isOpen || root.offsetProgress < 0.999
        NumberAnimation {
            duration: (theme.animExpressiveDefaultSpatial) ? theme.animExpressiveDefaultSpatial : 500
            easing.type: Easing.BezierSpline
            easing.bezierCurve: (theme.curveExpressiveDefaultSpatial) ? theme.curveExpressiveDefaultSpatial : [0.38, 1.21, 0.22, 1.0, 1.0, 1.0]
        }
    }

    property bool isOpen: root.shellState !== null && root.shellState.dashboardVisible
    readonly property real currentDropH: root.slideBodyMotion ? dropH : dropH * offsetProgress
    property real offsetProgress: isOpen ? 1.0 : 0.0

    /// Content choreography during open/close. Both variants keep the fused
    /// card envelope morph (the frame grows and its shoulder fillets weld to
    /// the top border); only the content's own path differs:
    ///
    /// - "slide": the content slides down with the growing card. This is the
    ///   original Astral motion, now on its own y track instead of anchor
    ///   margins, so the layout is not reflowed on every frame.
    /// - "reveal": the content stays at its final position and the growing
    ///   card reveals it from the top. This is the reference shell's static-content
    ///   approach adapted to Astral's fused envelope.
    ///
    /// Neither variant animates the content's height: the content is laid out
    /// once at its final size, and only the card's clip and the content's y
    /// move. Animating height/clip layout was the measured 150% of a core.
    readonly property string motion: (root.shellState && root.shellState.dashboardMotion)
        ? root.shellState.dashboardMotion : "slide"
    readonly property bool revealMotion: motion === "reveal"
    /// Static fused header + sliding body: the frame draws the header/body via
    /// FusedEdgePanel; the content starts below frameInset and slides under it.
    readonly property bool slideBodyMotion: motion === "slideBody"

    Connections {
        target: root.shellState
        enabled: root.shellState !== null
        ignoreUnknownSignals: true
        function onDashboardVisibleChanged() {
            if (root.shellState !== null) {
                root.isOpen = root.shellState.dashboardVisible;
            }
        }
        function onActiveDashboardTabChanged() {
            if (root.shellState !== null && root.shellState.activeDashboardTab
                    && root.activeTab !== root.shellState.activeDashboardTab) {
                root.activeTab = root.shellState.activeDashboardTab;
            }
        }
    }

    /// Whether the download engine is present. Unknown (no snapshot yet, or a
    /// context without the service) counts as present: hiding a tab the user has
    /// enabled must be a statement about the engine, never about missing data.
    readonly property bool ariaAvailable: (typeof DownloadPort !== "undefined" && DownloadPort
        && DownloadPort.ariaAvailable !== undefined) ? Boolean(DownloadPort.ariaAvailable) : true

    /// The tabs this machine can render: the ones enabled in settings, minus the
    /// tabs whose dependency is missing (the Downloads tab needs the aria2
    /// engine).
    ///
    /// The *panes* keep their fixed order below - the content strip and the
    /// per-pane visibility are index-based - so a tab hidden here is simply
    /// never selected, instead of shifting every pane.
    readonly property var visibleTabs: DashboardTabs.availableTabs(root.shellState ? root.shellState.dashboardTabs : [], root.ariaAvailable)

    function tabIndex(tabId) {
        for (let i = 0; i < root.visibleTabs.length; ++i) {
            if (root.visibleTabs[i] && root.visibleTabs[i].id === tabId) {
                return i;
            }
        }
        return -1;
    }

    /// The selected tab, falling back to one that is actually rendered: the
    /// stored preference can point at a hidden tab (it was disabled, or the
    /// engine went away), and a view left on a tab with no chip is a view the
    /// user cannot leave.
    property string activeTab: DashboardTabs.fallbackActiveTab(root.visibleTabs,
        (root.shellState && root.shellState.activeDashboardTab) ? root.shellState.activeDashboardTab : "dashboard")
    onActiveTabChanged: {
        // Let the new pane measure once; the timer then freezes the envelope
        // again. This is the only live content change allowed to resize the card.
        // Not during construction: the initial fallback is not a user switch.
        if (root.ready && root.isOpen && root.offsetProgress >= 0.999) {
            root.tabSwitchHold = true;
            tabSwitchTimer.restart();
        }
        // Only a *selected* tab is worth persisting. Writing the fallback back
        // would overwrite the user's choice with the fallback and lose it as soon
        // as the tab becomes available again.
        if (root.shellState === null) return;
        if (!root.visibleTabs.some(t => t.id === root.activeTab)) return;
        if (root.shellState.activeDashboardTab !== activeTab) {
            if (root.intents) root.intents.request("dashboard.show", { tab: activeTab });
        }
    }

    property bool hoverOverrideActive: false
    property bool hoverOverride: false
    readonly property bool isHovered: hoverOverrideActive ? hoverOverride : dropdownHover.hovered

    readonly property alias layoutItem: cardLayout
    readonly property alias settingsBtnItem: settingsBtn
    readonly property alias tabRepeaterItem: tabRepeater
    readonly property alias tabSlidingIndicatorItem: tabSlidingIndicator
    // --- host access ---------------------------------------------------------
    // The dashboard reads the host through these, so a host that does not support app
    // mounting (a test stub, or a shell without the platform) yields an empty pane with
    // a reason instead of a TypeError.
    function hostTabStatus(tabId) {
        if (root.appHost && typeof root.appHost.tabStatus === "function") {
            return root.appHost.tabStatus(tabId);
        }
        return { id: "", available: false, reason: "this shell does not host apps" };
    }

    /// Whether this dashboard is on screen. There is one per monitor, and every instance
    /// owns a pane for the same app — but an app is a *single* item, so mounting from a
    /// hidden instance steals it from the visible one and leaves a blank drawer (reported as
    /// "all the tabs are gone except the first one"). Only the shown instance mounts.
    readonly property bool isShown: root.visible

    /// Mount every tab pane. Called when this dashboard is shown: that is the moment it may
    /// take an app item from a hidden instance on another screen, and the moment a stale
    /// item left behind by a disabled app must be replaced.
    /// Kept as the show hook, but it no longer mounts every pane: each pane
    /// mounts itself from `onVisibleChanged` while it is the active tab.
    function mountAllTabs() {
        if (!root.isShown) return;
        // Mount the active pane when the dashboard actually appears. The panes used
        // to rely on `onVisibleChanged` on their always-visible inner item, which
        // never fired, so a tab opened after startup stayed blank. Hidden panes stay
        // unmounted; the pane-level handlers below mount them when selected.
        switch (root.activeTab) {
        case "media": root.mountTab("media", mediaAppSurface); break;
        case "performance": root.mountTab("performance", perfAppSurface); break;
        case "ai": root.mountTab("ai", aiAppSurface); break;
        case "workspaces": root.mountTab("workspaces", wsAppSurface); break;
        case "downloads": root.mountTab("downloads", dlAppHostSurface); break;
        }
    }

    property var _mountedTabProviders: ({})

    function rememberMountedProvider(provider) {
        if (!provider) return;
        const next = Object.assign({}, root._mountedTabProviders);
        next[provider] = true;
        root._mountedTabProviders = next;
    }

    function releaseTabApps() {
        const surfaces = [mediaAppSurface, perfAppSurface, aiAppSurface, wsAppSurface, dlAppHostSurface];
        for (let i = 0; i < surfaces.length; i++) {
            const surface = surfaces[i];
            if (!surface) continue;
            for (let j = surface.children.length - 1; j >= 0; j--) {
                surface.children[j].parent = null;
            }
        }
        const providers = Object.keys(root._mountedTabProviders || {});
        root._mountedTabProviders = ({});
        if (!root.appHost || typeof root.appHost.release !== "function") return;
        for (let i = 0; i < providers.length; i++) {
            root.appHost.release(providers[i]);
        }
    }

    onIsShownChanged: {
        if (root.isShown) {
            root.mountAllTabs();
        } else {
            // Destroy tab app items once the close animation has finished;
            // opening the dashboard re-activates the selected tab lazily.
            root.releaseTabApps();
        }
    }

    function mountTab(tabId, surface) {
        if (!root.appHost || typeof root.appHost.providerForTab !== "function") {
            return null;
        }
        if (!root.isShown) {
            return null;
        }
        const provider = root.appHost.providerForTab(tabId);
        if (provider.length === 0 || typeof root.appHost.loaderFor !== "function") {
            return null;
        }
        if (root.appHost.loaderFor(provider) === null) {
            return null;
        }
        root.rememberMountedProvider(provider);
        // Mount when the pane is empty, or when it holds something else (a stale item from
        // a disabled app, or an item this instance lost to another screen). Identity, not a
        // child count: a count says "occupied" even when the occupant is dead.
        const current = typeof root.appHost.itemFor === "function" ? root.appHost.itemFor(provider) : null;
        if (surface.children.length === 1 && surface.children[0] === current && current !== null) {
            return current;
        }
        for (let index = surface.children.length - 1; index >= 0; index--) {
            surface.children[index].parent = null;
        }
        return root.appHost.mount(provider, surface);
    }

    /// Injected by UnifiedShell: the app host. Every port this app needs is reachable
    /// from it (state, intents, session, media, metrics, design), so the shell injects
    /// one object instead of nine (spec C.21).
    property var appHost: null

    /// Design tokens come from the host's ThemePort; the empty object keeps the
    /// bindings defined until the host is attached.
    readonly property var design: appHost ? appHost.design : null
    readonly property var theme: design && design.theme ? design.theme : ({})
    readonly property var colors: design && design.colors ? design.colors : ({})

    readonly property var shellState: appHost ? appHost.state : null
    readonly property var intents: appHost ? appHost.intents : null
    readonly property var session: appHost ? appHost.session : null
    readonly property var media: appHost ? appHost.media : null
    readonly property var metrics: appHost ? appHost.metrics : null
    readonly property var weather: appHost ? appHost.weather : null

    readonly property alias tabsRowItem: tabsRow
    readonly property alias tabContentContainerItem: tabContentContainer
    readonly property alias tabSliderItem: tabSlider
    /// The hosted downloads app's item, or null while it is not mounted.
    readonly property Item downloadsTabItem: dlAppHostSurface.children.length > 0
        ? dlAppHostSurface.children[0] : null
    readonly property Item workspacesTabItem: wsAppSurface.children.length > 0 ? wsAppSurface.children[0] : null

    // Keyboard contract for the shell's layer surface: while a tab captures
    // text (the Downloads add sheet, Workspaces search), UnifiedShell requests
    // compositor keyboard focus. A new text-capturing tab must OR its state in here.
    readonly property bool textInputActive: Boolean(downloadsTabItem && downloadsTabItem.addDialogOpen)
        || Boolean(workspacesTabItem && workspacesTabItem.searchActive)

    x: dropX
    // slideBody starts the whole content clip below the welded top border, so
    // the content cannot overlap the edge while it slides (unlike a translated
    // glass shape, the clip is inset without moving any welded geometry).
    y: root.slideBodyMotion ? root.frameInset : 0
    width: dropW
    height: root.slideBodyMotion ? Math.max(0, root.dropH - root.frameInset) : currentDropH
    visible: offsetProgress > 0.001
    clip: true

    Behavior on offsetProgress {
        NumberAnimation {
            duration: theme.animExpressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: theme.curveExpressiveDefaultSpatial
        }
    }

    focus: true
    Keys.onEscapePressed: {
        if (root.intents) root.intents.request("dashboard.close");
        root.isOpen = false;
    }

    HoverHandler {
        id: dropdownHover
    }

    // Shield: consume clicks within the dropdown bounds so unhandled clicks
    // never fall through to the background dismiss scrim in UnifiedShell.
    MouseArea {
        anchors.fill: parent
        onClicked: mouse.accepted = true
    }

    readonly property var tabs: root.visibleTabs

    ColumnLayout {
        id: cardLayout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: root.padLarge
        // A transform, not an anchor margin: `anchors.topMargin` takes the
        // layout path every frame and reflows the whole dashboard.
        y: root.slideBodyMotion
            ? root.padLarge - root.frameInset
                - Math.max(0, root.dropH - root.frameInset) * (1.0 - Math.max(0, Math.min(1, root.offsetProgress)))
            : root.padLarge + (root.revealMotion
                ? 0
                : Math.min(0, root.currentDropH - root.dropH))
        // Laid out once at the final content height for the whole transition.
        // The card's clip reveals it (reveal) or it slides past that clip
        // (slide); neither path re-measures the content.
        height: Math.max(0, root.dropH - root.padLarge * 2)
        spacing: theme.spaceMedium

        // Tabs Header with Fluid Sliding Indicator & Quick Settings Button
        Item {
            id: tabsHeader
            Layout.fillWidth: true
            implicitHeight: 60

            // Settings Button on the right
            LiquidGlassButton {
                id: settingsBtn
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 38
                implicitHeight: 38
                paddingHorizontal: 6
                paddingVertical: 6
                iconText: "settings"
                iconSize: 18
                elevation: 4
                onClicked: {
                    if (root.intents) {
                        root.intents.request("dashboard.close");
                        root.intents.request("settings.open", {});
                    }
                }

                // Tooltip
                Rectangle {
                    id: settingsTip
                    z: 100
                    visible: settingsBtn.hovered
                    anchors.top: parent.bottom
                    anchors.topMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: settingsTipText.implicitWidth + 16
                    implicitHeight: settingsTipText.implicitHeight + 8
                    radius: (theme.radiusExtraSmall !== undefined) ? theme.radiusExtraSmall : 6
                    color: colors.glassModalSurface
                    border.color: colors.glassBorderSubtle
                    border.width: 1

                    Text {
                        id: settingsTipText
                        anchors.centerIn: parent
                        text: "Theme Settings"
                        font.family: theme.fontFamily
                        font.pixelSize: 11
                        color: colors.isDarkMode ? "#FFFFFF" : colors.textMain
                    }
                }
            }

            // Justified row: fills the header width LEFT of the settings
            // button by construction, so a 6th tab can never slide under the
            // gear (fixed 145px centered cells overflowed by ~40px).
            Row {
                id: tabsRow
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: settingsBtn.left
                anchors.rightMargin: 8
                spacing: 8

                Repeater {
                    id: tabRepeater
                    model: root.tabs

                    delegate: Rectangle {
                        id: tabItem
                        required property var modelData
                        required property int index
                        readonly property bool isSelected: root.activeTab === modelData.id

                        // Even split of the available row width: total is
                        // exactly row width, so the last cell ends where the
                        // settings button begins. No centering overflow.
                        width: Math.max(80, Math.floor((tabsRow.width - (root.tabs.length - 1) * tabsRow.spacing) / Math.max(1, root.tabs.length)))
                        height: 50
                        radius: theme.radiusSmall
                        color: tabHover.containsMouse ? Qt.alpha(colors.textMain, 0.08) : "transparent"

                        Column {
                            anchors.centerIn: parent
                            spacing: 3

                            MaterialIcon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.icon || modelData.id || ""
                                size: 20
                                color: isSelected ? ((colors.primary) ? colors.primary : "#9bcbfb") : (tabHover.containsMouse ? ((colors.primary) ? colors.primary : "#9bcbfb") : ((colors.textMain) ? colors.textMain : "#e3e3e3"))
                                Behavior on color {
                                    ColorAnimation { duration: (theme.animExpressiveFastEffects) ? theme.animExpressiveFastEffects : 150 }
                                }
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(implicitWidth, tabItem.width - 12)
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.label || modelData.id || ""
                                font.pixelSize: 12
                                font.weight: isSelected ? Font.Bold : Font.DemiBold
                                font.family: (theme.fontFamily) ? theme.fontFamily : "sans-serif"
                                color: isSelected ? ((colors.primary) ? colors.primary : "#9bcbfb") : (tabHover.containsMouse ? ((colors.primary) ? colors.primary : "#9bcbfb") : ((colors.textMain) ? colors.textMain : "#e3e3e3"))
                                elide: Text.ElideRight
                                Behavior on color {
                                    ColorAnimation { duration: (theme.animExpressiveFastEffects) ? theme.animExpressiveFastEffects : 150 }
                                }
                            }
                        }

                        MouseArea {
                            id: tabHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.activeTab = modelData.id;
                                if (root.intents) root.intents.request("dashboard.show", { tab: modelData.id });
                            }
                        }
                    }
                }
            }

            // Fluid Sliding Underline Indicator
            Rectangle {
                id: tabSlidingIndicator
                anchors.bottom: parent.bottom
                height: 3
                radius: (theme.material && theme.material.surfaceStyle === "neon_cyber") ? 0 : 1.5
                color: colors.primary

                // Position within the *rendered* bar: the indicator has to sit
                // under the chip that is selected, and the bar is no longer the
                // fixed six-tab list.
                readonly property int activeIdx: {
                    for (let i = 0; i < root.tabs.length; ++i) {
                        if (root.tabs[i].id === root.activeTab) return i;
                    }
                    return 0;
                }

                readonly property Item activeTabItem: (tabRepeater.count > activeIdx) ? tabRepeater.itemAt(activeIdx) : null
                readonly property real targetWidth: activeTabItem ? activeTabItem.width : 0
                readonly property real targetX: activeTabItem ? (tabsRow.x + activeTabItem.x) : 0

                x: targetX
                width: targetWidth

                Behavior on x {
                    NumberAnimation {
                        duration: theme.animExpressiveDefaultSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: theme.curveExpressiveDefaultSpatial
                    }
                }

                Behavior on width {
                    NumberAnimation {
                        duration: theme.animExpressiveDefaultSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: theme.curveExpressiveDefaultSpatial
                    }
                }
            }
        }

        // Tab Content Sliding View
        Item {
            id: tabContentContainer
            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
            clip: true
            implicitHeight: {
                switch (root.activeTab) {
                    case "dashboard": return tabPaneDashboard.implicitHeight;
                    case "media": return tabPaneMedia.implicitHeight;
                    case "performance": return tabPanePerformance.implicitHeight;
                    case "ai": return tabPaneAi.implicitHeight;
                    case "workspaces": return tabPaneWorkspaces.implicitHeight;
                    case "downloads": return tabPaneDownloads.implicitHeight;
                    default: return tabPaneDashboard.implicitHeight;
                }
            }

            Behavior on implicitHeight {
                NumberAnimation {
                    duration: theme.animExpressiveDefaultSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: theme.curveExpressiveDefaultSpatial
                }
            }

            readonly property int activeTabIndex: {
                const idx = root.tabIndex(root.activeTab);
                return idx >= 0 ? idx : 0;
            }

            Item {
                id: tabSlider
                width: tabContentContainer.width * Math.max(6, root.visibleTabs.length)
                height: parent.height
                x: -tabContentContainer.activeTabIndex * tabContentContainer.width

                Behavior on x {
                    NumberAnimation {
                        duration: theme.animExpressiveDefaultSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: theme.curveExpressiveDefaultSpatial
                    }
                }

                readonly property bool isAnimating: Math.abs(tabSlider.x - (-tabContentContainer.activeTabIndex * tabContentContainer.width)) > 1

                Item {
                    id: tabPaneDashboard
                    readonly property int myIndex: root.tabIndex("dashboard")
                    x: myIndex >= 0 ? myIndex * tabContentContainer.width : 0
                    width: tabContentContainer.width
                    height: implicitHeight
                    implicitHeight: dashTab.implicitHeight
                    clip: true
                    visible: (myIndex >= 0 ? tabContentContainer.activeTabIndex === myIndex : tabContentContainer.activeTabIndex === 0) || tabSlider.isAnimating

                    DashboardTab {
                        id: dashTab
                        width: parent.width
                        height: parent.height
                        session: root.session
                        media: root.media
                        metrics: root.metrics
                        shellState: root.shellState
                        intents: root.intents
                        design: root.design
                        weather: root.weather
                    }
                }

                Item {
                    id: tabPaneMedia
                    readonly property int myIndex: root.tabIndex("media")
                    x: myIndex >= 0 ? myIndex * tabContentContainer.width : tabContentContainer.width
                    width: tabContentContainer.width
                    height: implicitHeight
                    implicitHeight: mediaAppSurface.children.length > 0
                        ? Math.max(mediaAppSurface.children[0].implicitHeight, 320) : 320
                    clip: true
                    visible: (myIndex >= 0 ? tabContentContainer.activeTabIndex === myIndex : tabContentContainer.activeTabIndex === 1) || tabSlider.isAnimating
                    onVisibleChanged: if (visible && root.isShown) mediaApp.mountApp()

                    Item {
                        id: mediaApp
                        width: parent.width
                        height: parent.height

                        /// The app's item lives here, so the pane can also hold a hint.
                        Item {
                            id: mediaAppSurface
                            anchors.fill: parent
                        }

                        AppUnavailableHint {
                            id: mediaAppHint
                            anchors.fill: parent
                            appName: "Media"
                            readonly property var status: root.hostTabStatus("media")
                            visible: !status.available
                            reason: status.reason
                        }

                        readonly property int hostReadiness: {
                            if (!root.appHost) return 0;
                            return root.appHost.loaderCount * 1000
                                + Object.keys(root.appHost.tabProviders).length;
                        }
                        // Lazy: an app pane mounts only while it is the visible
                        // tab. Mounting every pane eagerly let hidden apps keep
                        // processing live window/media data and repaint the glass
                        // surface on a ~1s cadence (the reference shell loads only the
                        // current/visible pane for the same reason).
                        onHostReadinessChanged: if (visible) mountApp()
                        onVisibleChanged: if (visible) mountApp()
                        Component.onCompleted: if (visible) mountApp()

                        function mountApp() {
                            if (!root.appHost) return;
                            root.mountTab("media", mediaAppSurface);
                        }
                    }
                }

                Item {
                    id: tabPanePerformance
                    readonly property int myIndex: root.tabIndex("performance")
                    x: myIndex >= 0 ? myIndex * tabContentContainer.width : tabContentContainer.width * 2
                    width: tabContentContainer.width
                    height: implicitHeight
                    implicitHeight: perfAppSurface.children.length > 0
                        ? Math.max(perfAppSurface.children[0].implicitHeight, 320) : 320
                    clip: true
                    visible: (myIndex >= 0 ? tabContentContainer.activeTabIndex === myIndex : tabContentContainer.activeTabIndex === 2) || tabSlider.isAnimating
                    onVisibleChanged: if (visible && root.isShown) perfApp.mountApp()

                    Item {
                        id: perfApp
                        width: parent.width
                        height: parent.height

                        /// The app's item lives here, so the pane can also hold a hint.
                        Item {
                            id: perfAppSurface
                            anchors.fill: parent
                        }

                        AppUnavailableHint {
                            id: perfAppHint
                            anchors.fill: parent
                            appName: "Performance"
                            readonly property var status: root.hostTabStatus("performance")
                            visible: !status.available
                            reason: status.reason
                        }

                        readonly property int hostReadiness: {
                            if (!root.appHost) return 0;
                            return root.appHost.loaderCount * 1000
                                + Object.keys(root.appHost.tabProviders).length;
                        }
                        // Lazy: an app pane mounts only while it is the visible
                        // tab. Mounting every pane eagerly let hidden apps keep
                        // processing live window/media data and repaint the glass
                        // surface on a ~1s cadence (the reference shell loads only the
                        // current/visible pane for the same reason).
                        onHostReadinessChanged: if (visible) mountApp()
                        onVisibleChanged: if (visible) mountApp()
                        Component.onCompleted: if (visible) mountApp()

                        function mountApp() {
                            if (!root.appHost) return;
                            root.mountTab("performance", perfAppSurface);
                        }
                    }
                }

                Item {
                    id: tabPaneAi
                    readonly property int myIndex: root.tabIndex("ai")
                    x: myIndex >= 0 ? myIndex * tabContentContainer.width : tabContentContainer.width * 3
                    width: tabContentContainer.width
                    height: implicitHeight
                    implicitHeight: aiAppSurface.children.length > 0
                        ? Math.max(aiAppSurface.children[0].implicitHeight, 320) : 320
                    clip: true
                    visible: (myIndex >= 0 ? tabContentContainer.activeTabIndex === myIndex : tabContentContainer.activeTabIndex === 3) || tabSlider.isAnimating
                    onVisibleChanged: if (visible && root.isShown) aiApp.mountApp()

                    Item {
                        id: aiApp
                        width: parent.width
                        height: parent.height

                        /// The app's item lives here, so the pane can also hold a hint.
                        Item {
                            id: aiAppSurface
                            anchors.fill: parent
                        }

                        AppUnavailableHint {
                            id: aiAppHint
                            anchors.fill: parent
                            appName: "AI Quotas"
                            readonly property var status: root.hostTabStatus("ai")
                            visible: !status.available
                            reason: status.reason
                        }

                        readonly property int hostReadiness: {
                            if (!root.appHost) return 0;
                            return root.appHost.loaderCount * 1000
                                + Object.keys(root.appHost.tabProviders).length;
                        }
                        // Lazy: an app pane mounts only while it is the visible
                        // tab. Mounting every pane eagerly let hidden apps keep
                        // processing live window/media data and repaint the glass
                        // surface on a ~1s cadence (the reference shell loads only the
                        // current/visible pane for the same reason).
                        onHostReadinessChanged: if (visible) mountApp()
                        onVisibleChanged: if (visible) mountApp()
                        Component.onCompleted: if (visible) mountApp()

                        function mountApp() {
                            if (!root.appHost) return;
                            root.mountTab("ai", aiAppSurface);
                        }
                    }
                }

                Item {
                    id: tabPaneWorkspaces
                    readonly property int myIndex: root.tabIndex("workspaces")
                    x: myIndex >= 0 ? myIndex * tabContentContainer.width : tabContentContainer.width * 4
                    width: tabContentContainer.width
                    height: implicitHeight
                    implicitHeight: wsAppSurface.children.length > 0
                        ? Math.max(wsAppSurface.children[0].implicitHeight, 320) : 320
                    clip: true
                    visible: (myIndex >= 0 ? tabContentContainer.activeTabIndex === myIndex : tabContentContainer.activeTabIndex === 4) || tabSlider.isAnimating
                    onVisibleChanged: if (visible && root.isShown) wsApp.mountApp()

                    Item {
                        id: wsApp
                        width: parent.width
                        height: parent.height

                        /// The app's item lives here, so the pane can also hold a hint.
                        Item {
                            id: wsAppSurface
                            anchors.fill: parent
                        }

                        AppUnavailableHint {
                            id: wsAppHint
                            anchors.fill: parent
                            appName: "Workspaces"
                            readonly property var status: root.hostTabStatus("workspaces")
                            visible: !status.available
                            reason: status.reason
                        }

                        readonly property int hostReadiness: {
                            if (!root.appHost) return 0;
                            return root.appHost.loaderCount * 1000
                                + Object.keys(root.appHost.tabProviders).length;
                        }
                        // Lazy: an app pane mounts only while it is the visible
                        // tab. Mounting every pane eagerly let hidden apps keep
                        // processing live window/media data and repaint the glass
                        // surface on a ~1s cadence (the reference shell loads only the
                        // current/visible pane for the same reason).
                        onHostReadinessChanged: if (visible) mountApp()
                        onVisibleChanged: if (visible) mountApp()
                        Component.onCompleted: if (visible) mountApp()

                        function mountApp() {
                            root.mountTab("workspaces", wsAppSurface);
                        }
                    }
                }

                Item {
                    id: tabPaneDownloads
                    readonly property int myIndex: root.tabIndex("downloads")
                    x: myIndex >= 0 ? myIndex * tabContentContainer.width : tabContentContainer.width * 5
                    width: tabContentContainer.width
                    height: implicitHeight
                    implicitHeight: dlAppHostSurface.children.length > 0
                        ? Math.max(dlAppHostSurface.children[0].implicitHeight, 320) : 320
                    clip: true
                    visible: (myIndex >= 0 ? tabContentContainer.activeTabIndex === myIndex : tabContentContainer.activeTabIndex === 5) || tabSlider.isAnimating
                    // Mount when the pane becomes the visible tab: the pane itself
                    // changes visibility, not the item that hosts the app.
                    onVisibleChanged: if (visible && root.isShown) dlAppHost.mountApp()

                    Item {
                        id: dlAppHost
                        width: parent.width
                        height: parent.height

                        /// The app's item lives here, so the pane can also hold a hint.
                        Item {
                            id: dlAppHostSurface
                            anchors.fill: parent
                        }

                        AppUnavailableHint {
                            id: dlAppHostHint
                            anchors.fill: parent
                            appName: "Downloads"
                            readonly property var status: root.hostTabStatus("downloads")
                            visible: !status.available
                            reason: status.reason
                        }

                        readonly property int hostReadiness: {
                            if (!root.appHost) return 0;
                            return root.appHost.loaderCount * 1000
                                + Object.keys(root.appHost.tabProviders).length;
                        }
                        // Lazy: an app pane mounts only while it is the visible
                        // tab. Mounting every pane eagerly let hidden apps keep
                        // processing live window/media data and repaint the glass
                        // surface on a ~1s cadence (the reference shell loads only the
                        // current/visible pane for the same reason).
                        onHostReadinessChanged: if (visible) mountApp()
                        onVisibleChanged: if (visible) mountApp()
                        Component.onCompleted: if (visible) mountApp()

                        function mountApp() {
                            if (!root.appHost) return;
                            root.mountTab("downloads", dlAppHostSurface);
                        }
                    }
                }
            }
        }
    }
}
