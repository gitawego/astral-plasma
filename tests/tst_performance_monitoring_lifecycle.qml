import QtQuick
import QtQuick.Layouts
import "../modules/Astral/Apps/Dashboard"
import "../modules/Astral/Apps/Performance"
import "../modules/Astral/Kernel/theme"
import "../modules/Astral/Kernel/config"

Item {
    id: testRoot
    width: 680
    height: 360

    function readLocalFile(relUrl) {
        const xhr = new XMLHttpRequest();
        const bust = (relUrl.indexOf("?") < 0 ? "?v=" : "&v=") + Date.now() + Math.random();
        xhr.open("GET", Qt.resolvedUrl(relUrl) + bust, false);
        xhr.send();
        return xhr.responseText || "";
    }

    PerformanceApp {
        id: hiddenPerfTab
        visible: false
        testMode: false
    }

    PerformanceApp {
        id: activePerfTab
        visible: true
        testMode: true
    }

    // Mirror of SystemService.qml telemetry lifecycle: one long-lived
    // `metrics watch` stream starts on demand and stops after the 400ms grace
    // window; there is no per-second process spawn.
    QtObject {
        id: serviceMachine

        property bool manualMonitoringOverride: false
        property var activeClients: []

        function registerClient(client, isActive) {
            let list = (serviceMachine.activeClients || []).filter(c => c !== client);
            if (isActive) list.push(client);
            serviceMachine.activeClients = list;
        }

        function unregisterClient(client) {
            serviceMachine.activeClients = (serviceMachine.activeClients || []).filter(c => c !== client);
        }

        readonly property bool hasActiveClients: Boolean(serviceMachine.activeClients && serviceMachine.activeClients.length > 0)
        property bool mockDashboardVisible: false
        property string mockDashboardTab: "dashboard"
        readonly property bool isPerfTabVisibleInConfig: Boolean(mockDashboardVisible) && (mockDashboardTab === "performance")
        readonly property bool rawMonitoringTarget: Boolean(
            serviceMachine.manualMonitoringOverride ||
            serviceMachine.hasActiveClients ||
            serviceMachine.isPerfTabVisibleInConfig
        )
        readonly property int monitoringIntervalMs: 1000

        property bool isMonitoringActive: false
        property bool streamRunning: false
        property int streamStartCount: 0
        property int streamStopCount: 0

        function startMonitoringStream() {
            deactivationGraceTimer.stop();
            serviceMachine.isMonitoringActive = true;
            if (serviceMachine.streamRunning) return;
            serviceMachine.streamRunning = true;
            serviceMachine.streamStartCount += 1;
        }

        function stopMonitoringStream() {
            serviceMachine.isMonitoringActive = false;
            if (serviceMachine.streamRunning) {
                serviceMachine.streamRunning = false;
                serviceMachine.streamStopCount += 1;
            }
        }

        onRawMonitoringTargetChanged: {
            if (rawMonitoringTarget) {
                deactivationGraceTimer.stop();
                serviceMachine.startMonitoringStream();
            } else {
                deactivationGraceTimer.restart();
            }
        }
    }

    Timer {
        id: deactivationGraceTimer
        interval: 400
        repeat: false
        onTriggered: {
            if (!serviceMachine.rawMonitoringTarget) serviceMachine.stopMonitoringStream();
        }
    }

    Timer {
        interval: 50
        running: true
        repeat: false
        onTriggered: runLifecycleTests()
    }

    function assert(condition, message) {
        if (!condition) {
            console.error("FAIL: " + message);
            Qt.exit(1);
            throw new Error(message);
        }
    }

    function runLifecycleTests() {
        console.log("Starting Performance Monitoring Lifecycle & Anti-Thrashing Unit Tests...");

        // 1. Verify PerformanceTab visibility contracts
        assert(hiddenPerfTab !== null, "hiddenPerfTab must instantiate");
        assert(hiddenPerfTab.isTargetVisible === false, "hiddenPerfTab.isTargetVisible must be false when visible: false");
        assert(activePerfTab !== null, "activePerfTab must instantiate");
        assert(activePerfTab.isTargetVisible === true, "activePerfTab.isTargetVisible must be true when testMode: true and visible: true");

        // 2. Static source contract inspection of SystemService.qml
        let serviceSrc = readLocalFile("../modules/Astral/Kernel/services/SystemService.qml");
        assert(serviceSrc.indexOf("property bool isMonitoringActive") !== -1, "SystemService must declare isMonitoringActive");
        assert(serviceSrc.indexOf("property bool rawMonitoringTarget") !== -1, "SystemService must declare rawMonitoringTarget");
        assert(serviceSrc.indexOf("deactivationGraceTimer") !== -1, "SystemService must declare deactivationGraceTimer for anti-thrashing hysteresis");
        assert(serviceSrc.indexOf("interval: 400") !== -1, "deactivationGraceTimer must use 400ms interval");
        assert(serviceSrc.indexOf("function registerClient") !== -1, "SystemService must declare registerClient");
        assert(serviceSrc.indexOf("function unregisterClient") !== -1, "SystemService must declare unregisterClient");
        assert(serviceSrc.indexOf("function startMonitoringStream") !== -1, "SystemService must declare startMonitoringStream");
        assert(serviceSrc.indexOf("function stopMonitoringStream") !== -1, "SystemService must declare stopMonitoringStream");
        assert(serviceSrc.indexOf("\"metrics\", \"watch\"") !== -1, "SystemService must spawn one long-lived metrics watch stream");
        assert(serviceSrc.indexOf("monitoringIntervalMs: 1000") !== -1, "Telemetry stream runs at 1s cadence without tab-switch restarts");
        assert(serviceSrc.indexOf("SplitParser") !== -1, "SystemService must parse streamed JSON lines with SplitParser");
        assert(serviceSrc.indexOf("monitoringTimer") === -1, "SystemService must not own the old per-tick monitoringTimer");
        assert(serviceSrc.indexOf("if (!sysInfoProc.running) sysInfoProc.running = true;") === -1,
            "Unconditional sysInfoProc startup in Component.onCompleted must be removed to avoid background wakeups");

        // 3. Initial state: no stream before a monitoring client exists
        assert(serviceMachine.isMonitoringActive === false, "Monitoring must be inactive by default");
        assert(serviceMachine.streamRunning === false, "No metrics stream must exist at boot");
        assert(serviceMachine.streamStartCount === 0, "No metrics process launch must have occurred");

        // 4. Tab activation starts exactly one streaming process
        serviceMachine.mockDashboardVisible = true;
        serviceMachine.mockDashboardTab = "performance";
        assert(serviceMachine.rawMonitoringTarget === true, "rawMonitoringTarget must become true");
        assert(serviceMachine.isMonitoringActive === true, "isMonitoringActive must become true");
        assert(serviceMachine.streamRunning === true, "metrics watch must be running");
        assert(serviceMachine.streamStartCount === 1, "Opening the tab must start the stream once");
        assert(serviceMachine.monitoringIntervalMs === 1000, "Performance tab must stream at 1s cadence");

        // 5. Anti-thrashing hysteresis: switch away retains stream during 400ms grace
        serviceMachine.mockDashboardTab = "media";
        assert(serviceMachine.rawMonitoringTarget === false, "rawMonitoringTarget must become false on leaving tab");
        assert(serviceMachine.isMonitoringActive === true, "isMonitoringActive must remain true during 400ms grace window");
        assert(deactivationGraceTimer.running === true, "Grace timer must be running");

        // Rapid return within grace must not spawn a second stream
        serviceMachine.mockDashboardTab = "performance";
        assert(serviceMachine.rawMonitoringTarget === true, "rawMonitoringTarget must become true on rapid return");
        assert(deactivationGraceTimer.running === false, "Grace timer must be stopped immediately upon return");
        assert(serviceMachine.isMonitoringActive === true, "isMonitoringActive must have remained continuously true");
        assert(serviceMachine.streamStartCount === 1, "Rapid tab flicker must not spawn extra metrics processes");

        // 6. Leaving Performance removes the config client and arms the grace timer
        serviceMachine.mockDashboardTab = "media";
        assert(serviceMachine.monitoringIntervalMs === 1000, "Active telemetry streams at 1s cadence without restarting");
        assert(serviceMachine.rawMonitoringTarget === false, "Leaving Performance removes the config client");
        assert(deactivationGraceTimer.running === true, "Grace timer must be armed after leaving");

        // 7. True deactivation after the grace period stops the stream once
        serviceMachine.manualMonitoringOverride = false;
        deactivationGraceTimer.restart();
        graceExpiryTimer.start();
    }

    Timer {
        id: graceExpiryTimer
        interval: 500
        repeat: false
        onTriggered: {
            console.log("Verifying clean shutdown after grace period expiry...");
            assert(serviceMachine.isMonitoringActive === false,
                "isMonitoringActive must cleanly transition to false after 400ms grace period expires");
            assert(serviceMachine.streamRunning === false,
                "metrics watch must stop when monitoring is deactivated");
            assert(serviceMachine.streamStopCount === 1,
                "Stream stop must happen exactly once");
            console.log("PASS: Performance Monitoring Lifecycle & Anti-Thrashing Unit Tests");
            Qt.exit(0);
        }
    }
}
