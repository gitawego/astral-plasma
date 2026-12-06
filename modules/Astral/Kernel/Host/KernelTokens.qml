pragma Singleton

import QtQuick

// ============================================================================
// KernelTokens — the shell-filled source behind the app-facing token shims
// ============================================================================
// Kernel components are registered in the `Astral.Kernel` module. A component
// inside a qmldir module cannot rely on a sibling directory's implicit singleton
// registration (the import resolves to an uninstantiated type), and the real
// Theme/Colors import Quickshell, which the offscreen runner does not have.
//
// The module therefore registers pure-Qt shims in `tokens/` that read this store.
// The shell fills both fields from the live singletons, so a dock card loaded by
// the shell and the same card loaded by an app both see the live palette.
QtObject {
    property var theme: null
    property var colors: null
}
