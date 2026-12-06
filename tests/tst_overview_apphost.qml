import QtQuick
import "../modules/Astral/Kernel/Host"

// Structural contract for the Overview migration: the shell declares a Component,
// AppHost owns the instance, SurfaceBroker owns its cross-app intent path, and the
// app is present in the bundled index with a valid manifest.
Item {
    id: testRoot
    width: 400
    height: 300

    function read(relUrl) {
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
        onTriggered: run()
    }

    function assert(condition, message) {
        if (!condition) {
            console.error("FAIL: " + message);
            Qt.exit(1);
            throw new Error(message);
        }
    }

    function run() {
        const shell = read("../shell.qml");
        assert(shell.indexOf('import "./modules/Astral/Apps/Overview"') >= 0,
            "shell.qml imports the Overview app");
        assert(!/ActiveAppsOverview\s*\{/.test(shell),
            "the shell no longer instantiates ActiveAppsOverview directly");
        assert(/overviewAppComponent/.test(shell), "the shell declares the Overview Component");
        assert(/"org\.astralplasma\.overview":\s*overviewAppComponent/.test(shell),
            "AppHost's component map owns the Overview app");
        assert(/eager:\s*\["org\.astralplasma\.overview"\]/.test(shell),
            "the overview is eager so its window exists for IPC");
        assert(/surfaceBroker/.test(shell), "the shell wires a SurfaceBroker");
        assert(/itemFor\("org\.astralplasma\.overview"\)/.test(shell),
            "the search IPC reaches the AppHost instance");

        const manifest = JSON.parse(read("../modules/Astral/Apps/Overview/manifest.json"));
        assert(manifest.id === "org.astralplasma.overview", "the manifest id is stable");
        assert(manifest.entry.root === "OverviewApp.qml", "the manifest points at the app root");
        assert(manifest.runtime === "embedded", "Overview is an embedded app");

        const index = JSON.parse(read("../modules/Astral/Apps/index.json"));
        assert(index.apps.some(function (app) { return app.id === "org.astralplasma.overview"; }),
            "the bundled app index includes Overview");

        const app = read("../modules/Astral/Apps/Overview/OverviewApp.qml");
        assert(app.indexOf("surfaces.request(\"org.astralplasma.overview\", name") >= 0,
            "Overview dispatches every action through the SurfaceBroker");
        assert(app.indexOf("dispatchIntent(\"overview.close\"") >= 0,
            "Overview closes through the broker-first dispatcher");
        assert(app.indexOf("Config.") < 0,
            "Overview has no stale Config fallback");
        assert(!/WindowService\.(windows|activateWindow|overviewThumbnails)/.test(app),
            "Overview reads windows through the injected SessionPort, not an import");
        assert(!/import\s+"\.\.\/\.\.\/Kernel\/services"/.test(app),
            "Overview no longer imports the kernel services at all");
        assert(/sessionWindows/.test(app) && /session\.startThumbnails\(\)/.test(app),
            "Overview uses the SessionPort for windows and thumbnails");
        const shellText = read("../shell.qml");
        assert(/SessionPort\s*\{[\s\S]{0,400}windows:\s*WindowService\.windows/.test(shellText),
            "the shell fills the SessionPort from the live WindowService");

        const host = read("../modules/Astral/Kernel/Host/AppHost.qml");
        assert(/property var surfaces/.test(host), "AppHost exposes the broker injection");
        assert(/item\.surfaces = root\.surfaces/.test(host), "AppHost injects the broker");

        const qmldir = read("../modules/Astral/Kernel/Host/qmldir");
        assert(/SurfaceBroker 1\.0 SurfaceBroker\.qml/.test(qmldir),
            "SurfaceBroker is exported by the Host module");

        console.log("PASS: Overview AppHost migration tests passed!");
        Qt.exit(0);
    }

}
