pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../config"
import "../components"

/// The applications producing sound right now.
///
/// The daemon reads them from the sound server; the shell uses them to decide
/// which MPRIS player is *really* playing, so a browser session that merely
/// claims `Playing` cannot outrank the music the user is listening to.
///
/// Updates are event-driven: `pactl subscribe` is one long-lived child and
/// triggers a daemon query only when a sink-input appears, changes or leaves.
/// The previous 2-second timer forked `astral-plasma audio streams` + `pactl`
/// 30 times a minute even when nothing was playing.
Singleton {
    id: root

    property var streams: []
    /// False until the daemon has answered once: "no audio" and "no data" mean
    /// different things to the arbitration.
    property bool available: false

    readonly property alias matcher: matcher

    AudioStreamMatcher {
        id: matcher
        streams: root.streams
    }

    property string _lastRaw: ""

    function refreshStreams() {
        if (!streamsProc.running) streamsProc.running = true;
    }

    Process {
        id: streamsProc
        command: [Config.daemonBin, "audio", "streams"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const raw = this.text.trim();
                    if (raw === root._lastRaw && root.available) {
                        return;
                    }
                    const parsed = JSON.parse(raw);
                    if (Array.isArray(parsed)) {
                        root._lastRaw = raw;
                        root.streams = parsed;
                        root.available = true;
                    }
                } catch (e) {
                    root.available = false;
                }
            }
        }
    }

    // One persistent subscription to PipeWire/PulseAudio stream events. The
    // event line shapes are `Event 'new' on sink-input #N`, `Event 'change' on
    // sink-input #N`, `Event 'remove' on sink-input #N`; server events can
    // invalidate all ids at once, so re-read then too.
    Process {
        id: subscribeProc
        command: ["pactl", "subscribe"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (raw) => {
                const line = raw.trim();
                if (!line) return;
                if (line.indexOf("on sink-input") !== -1
                        || line.indexOf("on server") !== -1
                        || line.indexOf("on sink ") !== -1) {
                    refreshDebounce.restart();
                }
            }
        }
        onExited: retrySubscribe.restart()
    }

    Timer {
        id: refreshDebounce
        interval: 120
        repeat: false
        onTriggered: root.refreshStreams()
    }

    // Only fires if `pactl subscribe` itself exits (sound server restart or
    // missing pactl); does not create periodic idle work while it is alive.
    Timer {
        id: retrySubscribe
        interval: 5000
        repeat: false
        onTriggered: {
            if (!subscribeProc.running) subscribeProc.running = true;
            root.refreshStreams();
        }
    }

    Component.onCompleted: {
        root.refreshStreams();
        subscribeProc.running = true;
    }
}
