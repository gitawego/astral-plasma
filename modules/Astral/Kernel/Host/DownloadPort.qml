pragma Singleton

import QtQuick

// ============================================================================
// DownloadPort — the transfer model and actions a surface may use
// ============================================================================
// `DownloadService` owns the aria2 watch process and the daemon calls. This pure-Qt
// singleton is filled by the shell and injected as `downloads`, so the downloads
// app, settings pages and the shell summary read one model without importing the
// service. Operations default to null ("this host cannot do that").
QtObject {
    id: root

    // ---- data ---------------------------------------------------------------
    property var activeTasks: []
    property var waitingTasks: []
    property var stoppedTasks: []
    property real totalProgress: 0
    property real totalCompletedBytes: 0
    property real totalBytes: 0
    property real totalSpeed: 0
    property real sessionMaxSpeed: 0
    property real sessionMinSpeed: 0
    property int activeCount: 0
    property bool indeterminate: false
    property bool isPaused: false

    /// Unknown (no shell snapshot yet) counts as present; hiding the tab is a
    /// statement about the engine, never about missing data.
    property bool ariaAvailable: true
    property string ariaInstallCommand: ""
    property string ariaVersion: ""
    property bool ariaInstallable: false
    property string lastError: ""
    property string installState: "idle"
    property string installMessage: ""
    property string hudText: ""

    property string defaultDir: ""
    property int defaultSplit: 4
    property int maxConcurrent: 3
    property int speedLimitKbps: 0

    // ---- operations (supplied by the shell) ---------------------------------
    property var installEngineImpl: null
    property var applyEngineSettingsImpl: null
    property var setPartsImpl: null
    property var addUrlsImpl: null
    property var pauseImpl: null
    property var resumeImpl: null
    property var cancelImpl: null
    property var removeResultImpl: null
    property var retryImpl: null
    property var purgeImpl: null
    property var expandPathImpl: null
    property var openFileImpl: null
    property var openFolderImpl: null
    property var copyToClipboardImpl: null
    property var formatBytesImpl: null
    property var formatSpeedImpl: null
    property var formatEtaImpl: null

    signal operationFailed(string operation, string reason)
    signal downloadFinished(string gid, string name)
    signal downloadFailed(string gid, string name)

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

    function installEngine() { return call("installEngine", installEngineImpl, []); }
    function applyEngineSettings() { return call("applyEngineSettings", applyEngineSettingsImpl, []); }
    function setParts(gid, parts) { return call("setParts", setPartsImpl, [gid, parts]); }
    function addUrls(urlText, opts) { return call("addUrls", addUrlsImpl, [urlText, opts]); }
    function pause(gid) { return call("pause", pauseImpl, [gid]); }
    function resume(gid) { return call("resume", resumeImpl, [gid]); }
    function cancel(gid, deletePartial) { return call("cancel", cancelImpl, [gid, !!deletePartial]); }
    function removeResult(gid) { return call("removeResult", removeResultImpl, [gid]); }
    function retry(gid) { return call("retry", retryImpl, [gid]); }
    function purge() { return call("purge", purgeImpl, []); }

    function expandPath(path) {
        return expandPathImpl ? String(expandPathImpl(path)) : "";
    }
    function openFile(dir, name) { return call("openFile", openFileImpl, [dir, name]); }
    function openFolder(dir) { return call("openFolder", openFolderImpl, [dir]); }
    function copyToClipboard(text) { return call("copyToClipboard", copyToClipboardImpl, [text]); }

    function humanBytes(bytes) {
        if (!bytes || bytes <= 0) return "0 B";
        const units = ["B", "KiB", "MiB", "GiB", "TiB"];
        const i = Math.floor(Math.log(bytes) / Math.log(1024));
        const p = Math.min(Math.max(0, i), units.length - 1);
        return (bytes / Math.pow(1024, p)).toFixed(1) + " " + units[p];
    }

    function formatBytes(bytes) {
        return formatBytesImpl ? String(formatBytesImpl(bytes)) : humanBytes(bytes);
    }

    function formatSpeed(bytesPerSec) {
        if (formatSpeedImpl) return String(formatSpeedImpl(bytesPerSec));
        if (root.isPaused) return "PAUSED";
        if (!bytesPerSec || bytesPerSec <= 0) return "stalled";
        return humanBytes(bytesPerSec) + "/s";
    }

    function formatEta() {
        if (formatEtaImpl) return String(formatEtaImpl());
        if (root.isPaused || !root.totalSpeed || root.totalSpeed <= 0) return "--";
        const remain = Math.max(0, root.totalBytes - root.totalCompletedBytes);
        if (remain <= 0) return "0s";
        const s = Math.floor(remain / root.totalSpeed);
        if (s < 60) return s + "s";
        if (s < 3600) return Math.floor(s / 60) + "m";
        return Math.floor(s / 3600) + "h " + Math.floor((s % 3600) / 60) + "m";
    }
}
