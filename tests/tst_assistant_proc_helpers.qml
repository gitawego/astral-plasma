import QtQuick

/// The AssistantService process helpers are load-bearing for every probe.
///
/// `cancelProc`/`runProc` arm and cancel the one-shot daemon probes
/// (sessions, streaming, model switching). They sat between the voice
/// use-case functions in the file, so removing the voice feature by range
/// excision swallowed the helpers with it -- every remaining caller then
/// threw `ReferenceError: runProc is not defined` at live startup, which the
/// offscreen suites could not see because they stub the service behind a
/// port. This suite pins the helpers' existence at the source level, the
/// same way `tst_gpu_usage_is_measured.qml` pins the daemon contract.
Item {
    id: testRoot
    width: 600
    height: 600

    function readLocalFile(relUrl) {
        const xhr = new XMLHttpRequest();
        const bust = (relUrl.indexOf("?") < 0 ? "?v=" : "&v=") + Date.now() + Math.random();
        xhr.open("GET", Qt.resolvedUrl(relUrl) + bust, false);
        xhr.send();
        return xhr.responseText || "";
    }

    function assert(cond, msg) {
        if (!cond) {
            console.log("FAIL: " + msg);
            console.error("FAIL: " + msg);
            Qt.exit(1);
            throw new Error(msg);
        }
    }

    Timer {
        interval: 50
        running: true
        repeat: false
        onTriggered: {
            const src = testRoot.readLocalFile("../modules/Astral/Kernel/services/AssistantService.qml");
            assert(src !== "", "AssistantService source is readable");
            assert(/function cancelProc\(proc\)\s*\{/.test(src),
                "AssistantService must define cancelProc(proc): session/stream callers depend on it");
            assert(/function runProc\(proc, command\)\s*\{/.test(src),
                "AssistantService must define runProc(proc, command): session/stream callers depend on it");
            assert(src.indexOf("cancelProc(activeSessionProc)") >= 0,
                "loadActiveSession must arm through the helpers");
            assert(src.indexOf("voice session") === -1 && src.indexOf("VoiceEventCodec") === -1,
                "the removed voice transport must not creep back into AssistantService");

            console.log("PASS: AssistantService proc helpers survive the voice removal");
            Qt.exit(0);
        }
    }
}
