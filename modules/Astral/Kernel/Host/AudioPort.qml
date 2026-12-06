pragma Singleton

import QtQuick

// ============================================================================
// AudioPort — output volume and the live visualiser spectrum
// ============================================================================
// `PipewireAudio` (volume/mute) and `AudioVisualizer` (ground-truth DSP bands)
// own the audio watch processes. This pure-Qt singleton is filled by the shell and
// read by the volume surfaces and the visualiser components. Actions default to
// null; formatting/icon fallbacks are local so a headless context still renders.
QtObject {
    id: root

    // ---- output -------------------------------------------------------------
    property bool ready: false
    property real volume: 0
    property bool muted: false
    property string sinkName: ""

    // ---- visualiser (ground truth PCM / DSP) --------------------------------
    property real energy: 0
    property real bass: 0
    property real mid: 0
    property real treble: 0
    property real beat: 0
    property var bands: []
    property bool active: false
    property bool isStreaming: false

    property var displayBands: []
    property real displayEnergy: 0
    property real displayBass: 0
    property real displayMid: 0
    property real displayTreble: 0
    property real displayBeat: 0
    property int arbitrationTick: 0

    // ---- operations ---------------------------------------------------------
    property var setVolumeImpl: null
    property var toggleMuteImpl: null
    property var getVolumeIconImpl: null
    property var getHeatmapColorImpl: null

    signal operationFailed(string operation, string reason)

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

    function setVolume(value) { return call("setVolume", setVolumeImpl, [Number(value) || 0]); }
    function toggleMute() { return call("toggleMute", toggleMuteImpl, []); }

    function getVolumeIcon() {
        if (getVolumeIconImpl) return String(getVolumeIconImpl());
        if (root.muted || root.volume <= 0) return "volume_off";
        if (root.volume < 0.34) return "volume_mute";
        if (root.volume < 0.67) return "volume_down";
        return "volume_up";
    }

    function getHeatmapColor(value, alpha) {
        if (getHeatmapColorImpl) return getHeatmapColorImpl(value, alpha);
        const v = Math.max(0, Math.min(1, Number(value) || 0));
        const hue = (1.0 - v) * 0.66;
        return Qt.hsla(hue, 0.78, 0.55, alpha === undefined ? 1.0 : alpha);
    }
}
