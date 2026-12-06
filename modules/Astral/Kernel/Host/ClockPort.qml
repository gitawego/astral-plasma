pragma Singleton

import QtQuick

// ============================================================================
// ClockPort — the shell clock's time-zone model
// ============================================================================
// `ClockZoneService` owns the zoneinfo scan and the batched offset probe. This
// pure-Qt singleton is filled by the shell and read by the clock drawer and the
// Settings > Time page. Operations default to null; clockDate falls back to the
// local Date so a headless context still renders a wall clock.
QtObject {
    id: root

    property string systemZone: ""
    property string referenceZone: ""
    property int systemOffsetMinutes: 0
    property int referenceOffsetMinutes: 0
    property string referenceAbbr: ""
    property int referenceDeltaMinutes: 0

    property var allZones: []
    property bool zonesLoaded: false
    property var zoneDescriptions: ({})
    property var countryNames: ({})
    property var zones: []
    property bool canAdd: false
    property int maxZones: 3
    property var availableZones: []
    property bool active: false
    property bool pageOpen: false
    property bool observed: false
    property var rows: []
    property var zoneOffsets: ({})
    property bool referenceKnown: false
    property string localTime: ""

    property var clockDateImpl: null
    property var ensureZonesLoadedImpl: null
    property var ensureSystemZoneImpl: null
    property var refreshSystemZoneImpl: null
    property var refreshImpl: null
    property var subtitleImpl: null
    property var matchesImpl: null
    property var openSystemTimeSettingsImpl: null
    property var addZoneImpl: null
    property var removeZoneImpl: null
    property var pageOpenImpl: null

    signal operationFailed(string operation, string reason)

    onPageOpenChanged: {
        if (pageOpenImpl) pageOpenImpl(pageOpen);
    }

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

    function clockDate(base) {
        if (clockDateImpl) return clockDateImpl(base || new Date());
        return base || new Date();
    }
    function ensureZonesLoaded() { return call("ensureZonesLoaded", ensureZonesLoadedImpl, []); }
    function ensureSystemZone() { return call("ensureSystemZone", ensureSystemZoneImpl, []); }
    function refreshSystemZone() { return call("refreshSystemZone", refreshSystemZoneImpl, []); }
    function refresh() { return call("refresh", refreshImpl, []); }
    function addZone(id) { return call("addZone", addZoneImpl, [id]); }
    function removeZone(id) { return call("removeZone", removeZoneImpl, [id]); }
    function openSystemTimeSettings() { return call("openSystemTimeSettings", openSystemTimeSettingsImpl, []); }

    function subtitle(zone) {
        return subtitleImpl ? String(subtitleImpl(zone)) : String(zone || "");
    }
    function matches(list, query) {
        if (matchesImpl) return matchesImpl(list, query);
        const q = String(query || "").toLowerCase();
        if (!q) return list || [];
        return (list || []).filter(function (zone) {
            return String(zone).toLowerCase().indexOf(q) !== -1;
        });
    }
}
