import QtQuick

// ============================================================================
// ThemePort — the design tokens a surface may read
// ============================================================================
// A migrated app no longer imports `Kernel/theme`: the palette and the motion /
// spacing tokens are injected as this object, so the shell owns the live theme
// (including a light/dark or archetype switch) and an app can be tested with a
// stub theme instead of the kernel's Config.
//
// The two fields are the kernel's `Theme` and `Colors` objects. They stay objects
// (not 85 copied properties) so a theme change notifies the app's bindings without
// rebuilding the port; a surface reads `design.theme.spaceMedium` and
// `design.colors.primary`, exactly the names it used before.
QtObject {
    property var theme: null
    property var colors: null

    /// False until the shell fills both halves. A surface can render a static
    /// placeholder instead of binding to null.
    readonly property bool available: theme !== null && colors !== null
}
