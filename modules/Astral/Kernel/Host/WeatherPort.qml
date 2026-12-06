import QtQuick

// ============================================================================
// WeatherPort — the weather read model a surface may use
// ============================================================================
// `WeatherService` imports Quickshell (its Process/Timer fetches wttr.in), so the
// dashboard cannot import it without the shell. The shell fills this port from the
// live service and injects it through AppHost; a surface only reads the values and
// keeps its own static fallback while the first fetch is in flight.
QtObject {
    property string temp: ""
    property string condition: ""
    property string weatherIcon: ""
    property string city: ""
}
