.pragma library

// Latest-wins correlation for one-shot tray-menu daemon fetches.
//
// A tray menu fetch spawns `astral-plasma tray menu <service> <path>`, a
// process that prints one JSON document and exits. Fetches overlap in normal
// use: hovering sweeps the drawer across tray icons, and a right-click
// starts a second fetch for the same item. The correlation rules are:
//
//   * One token per request, keyed by consumer channel ("drawer" for the
//     hover popout, "contextMenu" for the right-click card). Channels never
//     supersede each other.
//   * `begin` supersedes the channel's pending token and fires its callback
//     exactly once with [] — a superseded consumer is settled, never left
//     hanging on a response that will never be applied.
//   * `complete`/`fail` settle the current token exactly once. A completion
//     arriving for a superseded or settled token is dropped without touching
//     the current callback. A malformed body, a response stamped with a
//     different service, or a dead process all resolve with [] — the
//     callback always fires, so no consumer can wait forever.
//
// WindowService owns one short-lived Process per token and forwards its
// collector output here; this module is pure so the interleavings are
// unit-testable offscreen (tests/tst_tray_menu_fetch.qml).

function createTracker() {
    return { seq: 0, current: {} };
}

function begin(tracker, channel, service, callback) {
    const prev = tracker.current[channel] || null;
    if (prev && !prev.done) {
        prev.done = true;
        tracker.current[channel] = null;
        if (prev.callback) prev.callback([]);
    }
    const token = {
        id: ++tracker.seq,
        channel: channel,
        service: service,
        callback: callback || null,
        done: false
    };
    tracker.current[channel] = token;
    return token;
}

function settle(tracker, token, items) {
    token.done = true;
    if (tracker.current[token.channel] !== token)
        return false;
    tracker.current[token.channel] = null;
    if (token.callback) token.callback(items);
    return true;
}

function complete(tracker, token, rawText) {
    if (!token || token.done)
        return false;
    let items = [];
    const raw = String(rawText || "").trim();
    if (raw) {
        try {
            const parsed = JSON.parse(raw);
            let respService = "";
            if (Array.isArray(parsed)) {
                items = parsed;
            } else if (parsed && Array.isArray(parsed.items)) {
                items = parsed.items;
                respService = parsed.service || "";
            }
            if (respService && token.service && respService !== token.service) {
                console.warn("Tray menu service mismatch: expected", token.service, "got", respService);
                items = [];
            }
        } catch (e) {
            console.warn("Tray menu fetch parse error:", e);
            items = [];
        }
    }
    return settle(tracker, token, items);
}

function fail(tracker, token) {
    if (!token || token.done)
        return false;
    return settle(tracker, token, []);
}
