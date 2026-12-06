pragma Singleton

import QtQuick

// ============================================================================
// NetworkPort — Wi-Fi and Bluetooth state/actions
// ============================================================================
// `NetworkService` and `BluetoothService` own the daemon/bus polling. This pure-Qt
// singleton is filled by the shell and read by the dock status icons, the Wi-Fi /
// Bluetooth popouts, the fused popout and the settings pages. Actions default to
// null; icons have local fallbacks.
QtObject {
    id: root

    // ---- Wi-Fi --------------------------------------------------------------
    property bool wifiEnabled: false
    property string activeSsid: ""
    property string ssid: ""
    property int signalStrength: 0
    property bool connected: false
    property var scannedNetworks: []
    property var wifiNetworks: []
    property bool isUiActive: false

    // ---- Bluetooth ----------------------------------------------------------
    property var adapter: null
    property bool available: false
    property bool sysPowered: false
    property bool sysAvailable: false
    property var sysDevices: []
    property bool powered: false
    property var devices: []

    // ---- operations ---------------------------------------------------------
    property var toggleWifiImpl: null
    property var connectToNetworkImpl: null
    property var rescanImpl: null
    property var wifiIconImpl: null
    property var toggleBluetoothImpl: null
    property var connectDeviceImpl: null
    property var disconnectDeviceImpl: null
    property var bluetoothIconImpl: null
    property var refreshBluetoothImpl: null

    signal operationFailed(string operation, string reason)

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

    function toggleWifi() { return call("toggleWifi", toggleWifiImpl, []); }
    function connectToNetwork(targetSsid) { return call("connectToNetwork", connectToNetworkImpl, [targetSsid]); }
    function rescan() { return call("rescan", rescanImpl, []); }
    function togglePower() { return call("togglePower", toggleBluetoothImpl, []); }
    function connectDevice(mac) { return call("connectDevice", connectDeviceImpl, [mac]); }
    function disconnectDevice(mac) { return call("disconnectDevice", disconnectDeviceImpl, [mac]); }
    function refresh() { return call("refresh", refreshBluetoothImpl, []); }

    function wifiIcon() {
        if (wifiIconImpl) return String(wifiIconImpl());
        return root.connected ? "wifi" : "wifi_off";
    }

    function bluetoothIcon() {
        if (bluetoothIconImpl) return String(bluetoothIconImpl());
        return root.powered ? "bluetooth" : "bluetooth_disabled";
    }
}
