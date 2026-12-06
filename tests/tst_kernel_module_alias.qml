import QtQuick

// The `Astral.Kernel` module URI is the app-facing alias for design primitives, and
// `ThemePort` is the injected token source. This suite pins the contract at the
// source level: the qmldir exists and exports theme + components, the host injects a
// design port, and the reference app reads tokens through it instead of importing
// `Kernel/theme`.
Item {
    id: testRoot
    width: 400
    height: 300

    function read(relUrl) {
        const xhr = new XMLHttpRequest();
        // Cache-buster: Qt caches file:// reads, so a stale pass is possible.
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
        const qmldir = read("../modules/Astral/Kernel/qmldir");
        assert(/^module Astral\.Kernel$/m.test(qmldir), "the module URI is declared");
        assert(!/services\/|theme\/|config\/|Host\//.test(qmldir),
            "the app-facing module excludes kernel internals that need Quickshell");
        assert(/^MaterialIcon 1\.0 components\/MaterialIcon\.qml$/m.test(qmldir),
            "design primitives are exported by the module");
        assert(/^(?:singleton )?MotionClock 1\.0 components\/motion\/MotionClock\.qml$/m.test(qmldir),
            "motion primitives are exported by the module");

        const hostQmldir = read("../modules/Astral/Kernel/Host/qmldir");
        assert(/ThemePort 1\.0 ThemePort\.qml/.test(hostQmldir),
            "ThemePort is part of the host module");

        const port = read("../modules/Astral/Kernel/Host/ThemePort.qml");
        assert(/property var theme/.test(port) && /property var colors/.test(port),
            "ThemePort carries the theme and colour token sources");
        assert(/readonly property bool available/.test(port),
            "ThemePort reports when the shell has filled it");

        const host = read("../modules/Astral/Kernel/Host/AppHost.qml");
        assert(/property var design/.test(host), "AppHost exposes the design injection");
        assert(/item\.design = root\.design/.test(host), "AppHost injects the design port");

        const colors = read("../modules/Astral/Kernel/theme/Colors.qml");
        assert(/property var aiActivity/.test(colors),
            "Colors takes the AI activity source instead of importing services");
        assert(!/import "..\/services"/.test(colors),
            "Colors does not import the services that import it back");

        const shell = read("../shell.qml");
        assert(/ThemePort\s*\{[\s\S]{0,200}theme:\s*Theme[\s\S]{0,80}colors:\s*Colors/.test(shell),
            "the shell fills ThemePort from the live Theme/Colors");
        assert(/design:\s*themePort/.test(shell), "the shell passes the port to AppHost");
        assert(/Colors\.aiActivity = AiActivityService/.test(shell),
            "the shell supplies the live AI activity source");

        const app = read("../modules/Astral/Apps/Overview/OverviewApp.qml");
        assert(app.indexOf('import Astral.Kernel 1.0') >= 0,
            "the reference app imports the module URI");
        assert(!/import\s+"[^"]*Kernel\/(theme|components)"/.test(app),
            "the reference app no longer imports the kernel's relative paths");
        assert(/property var design/.test(app), "the reference app takes the injected design port");
        assert(/design\.theme/.test(app) && /design\.colors/.test(app),
            "the reference app resolves tokens from the port");
        assert(!/\bTheme\.[A-Za-z]/.test(app) && !/\bColors\.[A-Za-z]/.test(app),
            "the reference app reads no kernel theme singleton directly");

        const dashboard = read("../modules/Astral/Apps/Dashboard/DashboardApp.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(dashboard),
            "Dashboard no longer imports the kernel theme");
        assert(/property var design/.test(dashboard) && /appHost\.design/.test(dashboard),
            "Dashboard takes design tokens from the host");
        const dashboardTab = read("../modules/Astral/Apps/Dashboard/DashboardTab.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(dashboardTab),
            "DashboardTab no longer imports the kernel theme");
        assert(/property var design/.test(dashboardTab),
            "DashboardTab receives the design port from its app");

        const downloads = read("../modules/Astral/Apps/Downloads/DownloadsApp.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(downloads),
            "Downloads no longer imports the kernel theme");
        assert(/property var design/.test(downloads) && /design: root\.design/.test(downloads),
            "Downloads takes the design port and passes it to its panel");
        const panel = read("../modules/Astral/Apps/Downloads/DownloadSettingsPanel.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(panel),
            "DownloadSettingsPanel no longer imports the kernel theme");
        assert(/property var design/.test(panel),
            "DownloadSettingsPanel receives the design port");

        const media = read("../modules/Astral/Apps/Media/MediaApp.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(media),
            "Media no longer imports the kernel theme");
        assert(/property var design/.test(media),
            "Media takes the injected design port");
        assert(/MediaApp \{ design: themePort \}/.test(read("../shell.qml")),
            "the shell creates Media with the port bound");

        const performance = read("../modules/Astral/Apps/Performance/PerformanceApp.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(performance),
            "Performance no longer imports the kernel theme");
        assert(/property var design/.test(performance),
            "Performance takes the injected design port");
        assert(/PerformanceApp \{ design: themePort \}/.test(read("../shell.qml")),
            "the shell creates Performance with the port bound");

        const workspaces = read("../modules/Astral/Apps/Workspaces/WorkspacesApp.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(workspaces),
            "Workspaces no longer imports the kernel theme");
        assert(/property var design/.test(workspaces),
            "Workspaces takes the injected design port");
        assert(/WorkspacesApp \{ design: themePort \}/.test(read("../shell.qml")),
            "the shell creates Workspaces with the port bound");

        const assistant = read("../modules/Astral/Apps/Assistant/AssistantWindow.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(assistant),
            "AssistantWindow no longer imports the kernel theme");
        assert(/property var design/.test(assistant)
                && /AssistantContext\.design/.test(assistant) || /target: AssistantContext[\s\S]{0,120}property: "design"/.test(assistant),
            "the assistant window fills the context design port");
        assert(/design: themePort/.test(read("../shell.qml")),
            "the shell injects the port into the assistant window");
        const drawer = read("../modules/Astral/Apps/Assistant/AssistantDrawer.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(drawer) && /property var design/.test(drawer),
            "the drawer takes the design port");
        const chat = read("../modules/Astral/Apps/Assistant/components/ChatView.qml");
        assert(/AssistantContext\.theme/.test(chat),
            "assistant components read tokens through the context");

        const launcher = read("../modules/Astral/Apps/Launcher/LauncherApp.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(launcher),
            "Launcher no longer imports the kernel theme");
        assert(/property var design/.test(launcher),
            "Launcher takes the injected design port");
        assert(/LauncherApp \{[\s\S]{0,80}design: themePort/.test(read("../shell.qml")),
            "the shell injects the port into the launcher");

        const ai = read("../modules/Astral/Apps/Ai/AiApp.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(ai) && /property var design/.test(ai),
            "Ai takes the injected design port and no theme import");
        assert(/AiApp \{ design: themePort \}/.test(read("../shell.qml")),
            "the shell creates Ai with the port bound");
        const skills = read("../modules/Astral/Apps/Skills/SkillsApp.qml");
        assert(!/import\s+"[^"]*Kernel\/theme"/.test(skills) && /property var design/.test(skills),
            "Skills takes the injected design port and no theme import");
        assert(/design: \(\{ theme: Theme, colors: Colors \}\)/.test(read("../settings_gui/pages/SkillsPage.qml")),
            "the settings host gives Skills its design port");

        const hostQ = read("../modules/Astral/Kernel/Host/qmldir");
        assert(/WindowPort 1\.0 WindowPort\.qml/.test(hostQ),
            "WindowPort is part of the host module");
        assert(/WeatherPort 1\.0 WeatherPort\.qml/.test(hostQ),
            "WeatherPort is part of the host module");
        const hostSrc = read("../modules/Astral/Kernel/Host/AppHost.qml");
        assert(/property var weather/.test(hostSrc) && /item\.weather = root\.weather/.test(hostSrc),
            "AppHost injects the weather port");
        const shellSrc = read("../shell.qml");
        assert(/Binding \{ target: WindowPort; property: "windows"; value: WindowService\.windows \}/.test(shellSrc),
            "the shell fills WindowPort from WindowService");
        assert(/WindowPort\.activateWindowImpl = function/.test(shellSrc),
            "the shell supplies the window actions");
        assert(!/WindowService\./.test(read("../shell/UnifiedDock.qml")),
            "the dock reads WindowPort, not WindowService");
        assert(/WeatherPort\s*\{[\s\S]{0,240}temp:\s*WeatherService\.temp/.test(shellSrc),
            "the shell fills WeatherPort from WeatherService");
        assert(!/import\s+"[^"]*Kernel\/services"/.test(dashboardTab) && /property var weather/.test(dashboardTab),
            "DashboardTab reads weather through the injected port");

        const runner = read("./run_qml_tests.sh");
        assert(/QML_IMPORT_PATH/.test(runner),
            "the QML test harness resolves module URIs from modules/");

        console.log("PASS: Astral.Kernel module and ThemePort tests passed!");
        Qt.exit(0);
    }
}
