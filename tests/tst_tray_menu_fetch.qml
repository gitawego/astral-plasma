import QtQuick
import "../modules/Astral/Kernel/services/TrayMenuFetch.js" as TrayMenuFetch

/// Latest-wins tray-menu fetch correlation.
///
/// The bug this pins: hover (drawer) and right-click (context card) fetches
/// shared ONE daemon Process and ONE callback slot in WindowService. Starting
/// a fetch killed the previous process; its late collector finish then read
/// the *new* request's state, hit the service-mismatch guard, and dropped
/// the response with the new callback already consumed — the menu card
/// opened empty (live log: "Tray menu service mismatch: expected :1.68 got
/// org.kde.StatusNotifierItem-5901-1"). The correlation now lives in the
/// pure `TrayMenuFetch` tracker: one token per request, supersede fires the
/// old callback once with [], a late completion for a superseded token is
/// dropped without touching the current callback, and channels (drawer vs
/// context card) never supersede each other. This suite drives the tracker
/// in the same order WindowService's per-request processes complete.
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

    Timer {
        interval: 50
        running: true
        repeat: false
        onTriggered: runTests()
    }

    function menuJson(service, labels) {
        return JSON.stringify({
            service: service,
            items: labels.map((label, i) => ({ id: i + 1, label: label, service: service }))
        });
    }

    function runTests() {
        // 1. Single fetch completes with its items, exactly once.
        {
            const tr = TrayMenuFetch.createTracker();
            let got = null, calls = 0;
            const tok = TrayMenuFetch.begin(tr, "drawer", "svc-a", (items) => { got = items; calls++; });
            TrayMenuFetch.complete(tr, tok, menuJson("svc-a", ["Open", "Quit"]));
            assert(calls === 1 && got.length === 2 && got[1].label === "Quit",
                "single fetch delivers its items once");
            TrayMenuFetch.complete(tr, tok, menuJson("svc-a", ["Open", "Quit"]));
            assert(calls === 1, "double completion does not re-fire the callback");
        }

        // 2. THE regression: hover A, then B supersedes; A's late completion
        //    arrives first and must not consume or cancel B's callback.
        {
            const tr = TrayMenuFetch.createTracker();
            let gotA = null, callsA = 0, gotB = null, callsB = 0;
            const tokA = TrayMenuFetch.begin(tr, "contextMenu", "svc-a", (items) => { gotA = items; callsA++; });
            const tokB = TrayMenuFetch.begin(tr, "contextMenu", "svc-b", (items) => { gotB = items; callsB++; });
            assert(callsA === 1 && gotA.length === 0,
                "superseded callback fires once with [] (never hangs)");
            TrayMenuFetch.complete(tr, tokA, menuJson("svc-a", ["Stale"]));
            assert(callsA === 1 && callsB === 0,
                "late completion for a superseded token is dropped silently");
            TrayMenuFetch.complete(tr, tokB, menuJson("svc-b", ["250 updates available", "Exit"]));
            assert(callsB === 1 && gotB.length === 2 && gotB[0].label === "250 updates available",
                "current request still receives its menu after the kill-restart race");
        }

        // 3. Channels are independent: drawer hover fetch must not supersede
        //    the context card's fetch (and vice versa).
        {
            const tr = TrayMenuFetch.createTracker();
            let gotDrawer = null, gotCard = null;
            const tokDrawer = TrayMenuFetch.begin(tr, "drawer", "svc-a", (items) => { gotDrawer = items; });
            const tokCard = TrayMenuFetch.begin(tr, "contextMenu", "svc-b", (items) => { gotCard = items; });
            TrayMenuFetch.complete(tr, tokDrawer, menuJson("svc-a", ["Drawer item"]));
            TrayMenuFetch.complete(tr, tokCard, menuJson("svc-b", ["Card item"]));
            assert(gotDrawer && gotDrawer[0].label === "Drawer item", "drawer channel delivers independently");
            assert(gotCard && gotCard[0].label === "Card item", "contextMenu channel delivers independently");
        }

        // 4. A response stamped with another service for the CURRENT token
        //    resolves the callback with [] instead of dropping it (no hang).
        {
            const tr = TrayMenuFetch.createTracker();
            let got = null, calls = 0;
            const tok = TrayMenuFetch.begin(tr, "drawer", "svc-a", (items) => { got = items; calls++; });
            TrayMenuFetch.complete(tr, tok, menuJson("svc-other", ["Wrong"]));
            assert(calls === 1 && got.length === 0, "service mismatch resolves current callback with []");
        }

        // 5. Malformed output and process death both resolve with [] once.
        {
            const tr = TrayMenuFetch.createTracker();
            let got = null, calls = 0;
            const tok = TrayMenuFetch.begin(tr, "drawer", "svc-a", (items) => { got = items; calls++; });
            TrayMenuFetch.complete(tr, tok, "{not json");
            assert(calls === 1 && got.length === 0, "malformed output resolves with []");

            const tok2 = TrayMenuFetch.begin(tr, "drawer", "svc-a", (items) => { got = items; calls++; });
            TrayMenuFetch.fail(tr, tok2);
            assert(calls === 2 && got.length === 0, "process death resolves with []");
            TrayMenuFetch.complete(tr, tok2, menuJson("svc-a", ["Late"]));
            assert(calls === 2, "completion after fail is dropped");
        }

        // 6. Source contract: WindowService must not regress to one shared
        //    tray process whose collector reads live root state.
        {
            const src = readLocalFile("../modules/Astral/Kernel/services/WindowService.qml");
            assert(src.indexOf("id: trayMenuProc") === -1,
                "no shared trayMenuProc singleton (per-request processes instead)");
            assert(src.indexOf("TrayMenuFetch") >= 0,
                "WindowService must route tray fetches through TrayMenuFetch");
            assert(src.indexOf("createObject") >= 0,
                "WindowService must create one Process per tray fetch");
        }

        console.log("PASS: Tray menu fetch correlation (latest-wins, per-channel)");
        Qt.exit(0);
    }
}
