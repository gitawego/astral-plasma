import QtQuick
import "../modules/Astral/Kernel/Host"

// The broker is the caller check in front of IntentBus: a known app's request is
// tagged with `from`, an unknown app is denied, and no failure is silent.
Item {
    id: testRoot
    width: 400
    height: 300

    function assert(condition, message) {
        if (!condition) {
            console.error("FAIL: " + message);
            Qt.exit(1);
            throw new Error(message);
        }
    }

    function run() {
        const intents = Qt.createQmlObject(
            'import QtQuick; import "../modules/Astral/Kernel/Host"; IntentBus { }',
            testRoot, "intents");
        const broker = Qt.createQmlObject(
            'import QtQuick; import "../modules/Astral/Kernel/Host"; SurfaceBroker { apps: ["org.astralplasma.overview"] }',
            testRoot, "broker");
        broker.intents = intents;
        const failures = [];
        broker.requestFailed.connect(function (app, name, reason) {
            failures.push({ app: app, name: name, reason: reason });
        });

        let seen = null;
        intents.register("overview.close", function (args) {
            seen = args;
            return intents.applied();
        });
        const ok = broker.request("org.astralplasma.overview", "overview.close", { reason: "escape" });
        assert(ok.status === "applied", "a loaded app's intent is applied");
        assert(seen.reason === "escape", "arguments survive routing");
        assert(seen.from === "org.astralplasma.overview", "the broker names the caller");

        const denied = broker.request("org.example.unknown", "overview.close");
        assert(denied.status === "denied", "an app outside the load plan is denied");
        assert(failures.some(function (failure) { return failure.app === "org.example.unknown"; }),
            "the denial is reported");

        const unsupported = broker.request("org.astralplasma.overview", "not.installed");
        assert(unsupported.status === "unsupported", "absent intents remain unsupported");
        assert(failures.some(function (failure) { return failure.name === "not.installed"; }),
            "the unsupported intent is reported");

        const surface = Qt.createQmlObject("import QtQuick; Item { }", testRoot, "surface");
        let surfaceSignals = 0;
        broker.surfacesChanged.connect(function () { surfaceSignals++; });
        assert(broker.registerSurface("org.astralplasma.overview", surface), "a known surface registers");
        assert(surfaceSignals === 1, "registering notifies surfaces bindings exactly once");
        assert(broker.surfaceFor("org.astralplasma.overview") === surface, "the surface is addressable");
        assert(!broker.registerSurface("org.example.unknown", surface), "unknown surfaces are refused");

        // Delegation: the broker is the only door to the host's mount/activate, so
        // an unknown caller must not reach either, and a known one must.
        const parent = Qt.createQmlObject("import QtQuick; Item { }", testRoot, "mountParent");
        const host = {
            loadedIds: ["org.astralplasma.overview"],
            activated: [],
            mounted: [],
            activate: function (id) { host.activated.push(id); return { id: id }; },
            mount: function (id, item) { host.mounted.push({ id: id, item: item }); return { id: id }; }
        };
        broker.host = host;
        broker.apps = [];
        const mounted = broker.mount("org.astralplasma.overview", parent);
        assert(mounted && mounted.id === "org.astralplasma.overview", "a known app can be mounted");
        assert(host.mounted.length === 1 && host.mounted[0].item === parent,
            "the broker delegates mount with the parent it was given");
        const activated = broker.activate("org.astralplasma.overview");
        assert(activated && activated.id === "org.astralplasma.overview", "a known app can be activated");
        assert(host.activated.length === 1, "activate reached the host once");
        assert(broker.mount("org.example.unknown", parent) === null,
            "an unknown app cannot be mounted");
        assert(broker.activate("org.example.unknown") === null,
            "an unknown app cannot be activated");
        assert(host.activated.length === 1 && host.mounted.length === 1,
            "denied delegation never reaches the host");

        intents.destroy();
        broker.destroy();
        console.log("PASS: Surface broker tests passed!");
        Qt.exit(0);
    }

    Component.onCompleted: run()
}
