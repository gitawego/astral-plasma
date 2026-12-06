pragma Singleton

import QtQuick

// ============================================================================
// MetricsPort — the machine's telemetry a surface may render
// ============================================================================
// CPU, memory, GPU, battery and power mode live in the shell's `SystemService`,
// which owns the sampling process. This pure-Qt singleton is filled by the shell
// and injected as `metrics`, so a surface reads one model without importing the
// service. Operations are callables that default to null ("not supported").
QtObject {
    id: root

    // ---- identity / uptime --------------------------------------------------
    property string distroName: ""
    property string compositor: ""
    property string uptime: ""

    // ---- CPU / memory -------------------------------------------------------
    property real cpuUsage: 0
    property real cpuTemp: 0
    property real cpuFreqGhz: 0
    property string cpuModel: ""
    property int cpuProcesses: 0
    property int cpuThreads: 0
    property real cpuLoad1m: 0
    property var cpuHistory: []

    property real ramUsage: 0
    property real ramTotalBytes: 0
    property real ramUsedBytes: 0
    property real ramAvailableBytes: 0
    property real ramCachedBytes: 0
    property real swapUsage: 0
    property real swapTotalBytes: 0
    property real swapUsedBytes: 0
    property var ramHistory: []

    property real diskUsage: 0
    property real diskTotalBytes: 0
    property real diskUsedBytes: 0
    property real diskAvailableBytes: 0

    // ---- GPUs ---------------------------------------------------------------
    property var gpus: []
    property int selectedGpuIndex: 0
    property real gpuUsage: 0
    property real gpuTemp: 0
    property string gpuModel: ""
    property real gpuMemoryUsedBytes: 0
    property real gpuMemoryTotalBytes: 0
    property real gpuClockGhz: 0
    property var gpuHistory: []
    property var gpuHistories: ({})

    // ---- battery / power ----------------------------------------------------
    property int batteryPercentage: 0
    property bool batteryCharging: false
    property real batteryWatts: 0
    property real batteryVoltage: 0
    property int batteryHealth: 0
    property string batteryState: ""
    property string powerProfile: "balanced"
    property var batteryHistory: []

    // ---- operations (supplied by the shell) ---------------------------------
    property var gpuHistoryImpl: null
    property var getGpuHistoryImpl: null
    property var formatBytesImpl: null
    property var registerClientImpl: null
    property var unregisterClientImpl: null
    property var selectGpuImpl: null
    property var selectedGpuIndexImpl: null
    property var openSystemMonitorImpl: null

    readonly property bool canSampleGpuHistory: getGpuHistoryImpl !== null || gpuHistoryImpl !== null
    readonly property bool canRegister: registerClientImpl !== null

    signal operationFailed(string operation, string reason)

    onSelectedGpuIndexChanged: {
        if (selectedGpuIndexImpl) selectedGpuIndexImpl(selectedGpuIndex);
    }

    function call(operation, impl, args) {
        if (typeof impl !== "function") {
            root.operationFailed(operation, "not supported by this shell");
            return false;
        }
        try {
            const result = impl.apply(null, args || []);
            return result === undefined ? true : !!result;
        } catch (error) {
            root.operationFailed(operation, String(error));
            return false;
        }
    }

    function getGpuHistory(index) {
        const impl = getGpuHistoryImpl || gpuHistoryImpl;
        if (typeof impl !== "function") {
            root.operationFailed("gpuHistory", "not supported by this shell");
            return [];
        }
        try {
            return impl(Number(index) || 0) || [];
        } catch (error) {
            root.operationFailed("gpuHistory", String(error));
            return [];
        }
    }

    function formatBytes(bytes) {
        if (typeof formatBytesImpl !== "function") return "";
        try {
            return String(formatBytesImpl(bytes));
        } catch (error) {
            return "";
        }
    }

    function openSystemMonitor() {
        return call("openSystemMonitor", openSystemMonitorImpl, []);
    }

    function registerClient(client, active) {
        return call("registerClient", registerClientImpl, [client, !!active]);
    }

    function unregisterClient(client) {
        return call("unregisterClient", unregisterClientImpl, [client]);
    }

    function selectGpu(index) {
        return call("selectGpu", selectGpuImpl, [Number(index) || 0]);
    }
}
