pragma Singleton

import QtQuick

// ============================================================================
// KernelSettings — the pure-Qt settings read port
// ============================================================================
// Theme, Colors and the kernel components need a handful of settings values.
// Importing `Kernel/config` couples them to Config's persistence (Quickshell
// FileView/Process), which keeps the kernel's design layer from loading without
// the Quickshell plugin. The shell mirrors the live values here through bindings;
// this object is intentionally read-only from the consumer side.
QtObject {
    property bool isDarkMode: true
    property bool dynamicColors: false
    property string themePreset: "iris"
    property string themeArchetype: "liquid_glass"
    property real themeBlurStrength: 0.85
    property int themeCornerRadius: 20

    property string activeDashboardTab: "dashboard"
    property bool dashboardVisible: false
    /// `Config.keepBottomPopout()` is an action, not a state; the shell supplies it.
    property var keepBottomPopoutImpl: null

    function keepBottomPopout() {
        if (keepBottomPopoutImpl) keepBottomPopoutImpl();
    }
    property int borderRounding: 20
    property int borderThickness: 14
    property string mediaAvatar: ""

    /// Shell-side object exposing `iconUrl(name)` (the settings adapter, which
    /// owns Quickshell.iconPath). An object rather than a bare function so the
    /// shell can install it with a QML Binding before surfaces are created.
    property var iconResolver: null

    function iconUrl(name) {
        if (!iconResolver) return "";
        if (typeof iconResolver.iconUrl === "function") return iconResolver.iconUrl(name);
        if (typeof iconResolver === "function") return iconResolver(name);
        return "";
    }
}
