import QtQuick

// ============================================================================
// SurfaceBroker — the app-to-shell/surface intent boundary
// ============================================================================
// IntentBus knows how to dispatch. The broker knows who may dispatch: a request
// carries an app id, the app must be part of the host's load plan, and the shell
// receives the caller as `args.from`. This keeps cross-app requests from becoming
// an anonymous call into the shell's own action space.
QtObject {
    id: root

    property var intents: null
    property var host: null
    /// Optional fallback allowlist for tests and standalone hosts. When empty,
    /// the host's `loadedIds` is the allowlist.
    property var apps: []
    property var surfaces: ({})

    signal requestFailed(string appId, string name, string reason)

    function known(appId) {
        if (typeof appId !== "string" || appId.length === 0) return false;
        if (apps && apps.length > 0) return apps.indexOf(appId) >= 0;
        return host !== null && host.loadedIds.indexOf(appId) >= 0;
    }

    function surfaceFor(appId) {
        return surfaces[appId] || null;
    }

    function registerSurface(appId, surface) {
        if (!known(appId)) return false;
        // A copy, then assign: binding `surfaces` to the same object is a no-op and
        // a pane waiting on the registry would never re-evaluate (AppHost uses the
        // same pattern for `loaders`).
        const next = Object.assign({}, surfaces);
        next[appId] = surface;
        surfaces = next;
        return true;
    }

    function request(appId, name, args) {
        if (!known(appId)) {
            const reason = "app '" + String(appId) + "' is not in the load plan";
            requestFailed(appId, name, reason);
            return intents !== null ? intents.denied(reason) : ({ status: "denied", reason: reason });
        }
        if (intents === null) {
            const reason = "no intent bus is attached to the surface broker";
            requestFailed(appId, name, reason);
            return { status: "invalid", reason: reason };
        }
        const request = Object.assign({}, args || ({}), { from: appId });
        const result = intents.request(name, request);
        if (result.status !== "applied" && result.status !== "pending") {
            requestFailed(appId, name, result.reason || result.status);
        }
        return result;
    }

    function activate(appId) {
        if (!known(appId) || host === null) return null;
        return host.activate(appId);
    }

    function mount(appId, parentItem) {
        if (!known(appId) || host === null) return null;
        return host.mount(appId, parentItem);
    }
}
