import QtQuick
import "../modules/Astral/Kernel/services/TrayActivation.js" as TrayActivation

// Open-like tray menu actions get a generic raise fallback: find the tray
// item's window and activate it after the app's dbusmenu click. Quit/Disable
// actions must never pull a window forward, and matching must not hard-code an
// application identity.
Item {
    id: testRoot

    Timer {
        interval: 50
        running: true
        repeat: false
        onTriggered: runTests()
    }

    function assert(cond, msg) {
        if (!cond) {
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

    function runTests() {
        console.log("RUNNING: Tray Activation Fallback Tests");

        assert(TrayActivation.opensWindow("Open Telegram") === true, "Open is an open-like action");
        assert(TrayActivation.opensWindow("Show window") === true, "Show is an open-like action");
        assert(TrayActivation.opensWindow("Bring to Front") === true, "Bring is an open-like action");
        assert(TrayActivation.opensWindow("Quit Telegram") === false, "Quit must not raise a window");
        assert(TrayActivation.opensWindow("Disable notifications") === false, "Disable must not raise a window");

        const windows = [
            { id: "t1", appId: "org.telegram.desktop", appName: "Telegram", desktopFile: "org.telegram.desktop", title: "Telegram (275270)" },
            { id: "v1", appId: "com.microsoft.VSCode", appName: "Code", desktopFile: "code", title: "README.md - Visual Studio Code" }
        ];
        const telegramTray = { id: "TelegramDesktop", title: "TelegramDesktop", service: ":1.327512" };
        const match = TrayActivation.windowForTray(telegramTray, windows);
        assert(match !== null && match.id === "t1", "TelegramDesktop tray item maps to the Telegram window");

        const musicTray = { id: "cloudmusic", title: "NetEase", service: ":1.323" };
        assert(TrayActivation.windowForTray(musicTray, windows) === null,
            "unrelated tray items do not steal another app's window");

        assert(TrayActivation.windowForTray({ id: "TelegramDesktop" }, []) === null,
            "no windows means no activation");
        assert(TrayActivation.windowForTray(null, windows) === null,
            "no tray item means no activation");

        // Regression guard: commit 28a794c removed `_pendingTrayActivation`
        // while refactoring tray menu fetches. Assigning to it in QML threw
        // `Error: Cannot assign to non-existent property "_pendingTrayActivation"`,
        // aborting every tray menu click before trayClickProc could run.
        const wsSrc = readLocalFile("../modules/Astral/Kernel/services/WindowService.qml");
        assert(wsSrc.length > 500, "WindowService.qml must be readable");
        assert(/^\s*property\s+\w+\s+_pendingTrayActivation\s*:/m.test(wsSrc),
            "WindowService.qml must declare _pendingTrayActivation");

        const declared = {};
        const declRe = /^\s*(?:readonly\s+)?property\s+\S+(?:\s*<\S+>)?\s+(\w+)\s*[:=]/gm;
        let m;
        while ((m = declRe.exec(wsSrc)) !== null) declared[m[1]] = true;
        const fnRe = /^\s*(?:function|signal)\s+(\w+)/gm;
        while ((m = fnRe.exec(wsSrc)) !== null) declared[m[1]] = true;

        const assignRe = /\broot\.(\w+)\s*(?:=(?!=)|\+\+|--)/g;
        while ((m = assignRe.exec(wsSrc)) !== null) {
            assert(Boolean(declared[m[1]]),
                "WindowService.qml assigns undeclared property root." + m[1]);
        }

        const triggerIdx = wsSrc.indexOf("function triggerTrayMenuItem(");
        assert(triggerIdx >= 0, "WindowService.qml must define triggerTrayMenuItem()");
        const triggerEnd = wsSrc.indexOf("\n    }", triggerIdx);
        assert(triggerEnd > triggerIdx, "triggerTrayMenuItem() body must terminate cleanly");
        const triggerBody = wsSrc.substring(triggerIdx, triggerEnd);
        assert(triggerBody.indexOf("root._pendingTrayActivation") >= 0
            && triggerBody.indexOf("trayClickProc.running = true") >= 0,
            "triggerTrayMenuItem() must set _pendingTrayActivation and start trayClickProc");

        console.log("PASS: Tray Activation Fallback Tests");
        Qt.exit(0);
    }
}
