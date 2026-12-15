import QtQuick

/// The tray popout's root layer must keep following its live source.
///
/// Reported: hovering a tray icon showed the app header but no menu rows
/// ("no more menu items on system tray"). Live state proved the fetch was
/// healthy (`portItems=12 current=12`) while the rendering layer stayed at
/// `layerA=0`: `layerA.items` is declared with a binding to
/// `WindowPort.activeTrayMenuItems`, and `resetToRoot()` ASSIGNED to it on
/// every icon switch, destroying the binding for the rest of the session.
/// The only remaining update path read the `WindowPort` mirror inside the
/// property-change handler, which could still hold the just-cleared array.
///
/// The invariant this pins: the root layer's items are always a binding to
/// the live source, never an imperative snapshot, and every return to root
/// re-establishes that binding with `Qt.binding` instead of assigning.
Item {
    id: testRoot
    width: 600
    height: 600

    function assert(cond, msg) {
        if (!cond) {
            console.log("FAIL: " + msg);
            console.error("FAIL: " + msg);
            Qt.exit(1);
            throw new Error(msg);
        }
    }

    function readLocalFile(relUrl) {
        const xhr = new XMLHttpRequest();
        const bust = (relUrl.indexOf("?") < 0 ? "?v=" : "&v=") + Date.now() + Math.random();
        xhr.open("GET", Qt.resolvedUrl(relUrl) + bust, false);
        xhr.send();
        return xhr.responseText || "";
    }

    // A source of truth whose changes must reach a bound consumer even after
    // the consumer's holder ran its reset path.
    property var liveItems: []
    property var mirror: []

    Item {
        id: holder
        property var items: testRoot.liveItems
        function resetKeepingBinding() { /* must NOT assign items */ }
        function resetClobbering() { items = []; }
    }

    Timer {
        interval: 50
        running: true
        repeat: false
        onTriggered: runTests()
    }

    function runTests() {
        // 1. The behaviour itself: an assigned reset kills the binding, a
        //    non-assigning reset preserves it. This is the failure mode the
        //    popout hit; the assertion names it so a regression is legible.
        testRoot.liveItems = [1, 2, 3];
        assert(holder.items.length === 3, "binding delivers the initial items");

        holder.resetKeepingBinding();
        testRoot.liveItems = [4, 5, 6, 7];
        assert(holder.items.length === 4 && holder.items[0] === 4,
            "a reset that does not assign keeps the binding live");

        holder.resetClobbering();
        testRoot.liveItems = [8, 9];
        assert(holder.items.length === 0,
            "an assigning reset destroys the binding (the old failure mode)");

        // 2. The popout source contract.
        const src = readLocalFile("../dock/popouts/FusedBottomPopout.qml");
        assert(src !== "", "FusedBottomPopout source is readable");

        const traySectionAt = src.indexOf("id: traySection");
        assert(traySectionAt >= 0, "the popout declares its tray section");
        const resetAt = src.indexOf("function resetToRoot()", traySectionAt);
        assert(resetAt >= 0, "the tray section has resetToRoot()");
        const resetBody = src.substring(resetAt, resetAt + 900);
        assert(/layerA\.items\s*=/.test(resetBody) === false,
            "resetToRoot() must not assign layerA.items (it would destroy the live binding)");
        assert(/restoreRootBinding\s*\(/.test(resetBody),
            "resetToRoot() must re-establish the root binding explicitly");

        assert(/function restoreRootBinding\s*\(/.test(src),
            "the section declares one helper that owns the root binding");
        const restoreAt = src.indexOf("function restoreRootBinding");
        const restoreBody = src.substring(restoreAt, restoreAt + 900);
        assert(/Qt\.binding\s*\(/.test(restoreBody),
            "restoreRootBinding() must use Qt.binding to bind layerA.items to the live source");
        assert(/WindowPort\.activeTrayMenuItems/.test(restoreBody),
            "the root binding reads the live tray model");

        // 3. Returning to root from a submenu must restore, not snapshot.
        const popAt = src.indexOf("function popSubmenu()", traySectionAt);
        assert(popAt >= 0, "the tray section has popSubmenu()");
        const popBody = src.substring(popAt, popAt + 1400);
        assert(/restoreRootBinding\s*\(/.test(popBody),
            "popping back to root must restore the root binding");

        console.log("PASS: tray popout root layer stays bound to the live menu model");
        Qt.exit(0);
    }
}
