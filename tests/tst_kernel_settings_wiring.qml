import QtQuick
import Astral.Kernel.Host 1.0
import "../modules/Astral/Kernel/components"

// ============================================================================
// KernelSettings icon resolver wiring
// ============================================================================
// Kernel components render app icons through MaterialIcon, which is a pure-Qt
// component and resolves theme icon names via KernelSettings.iconUrl(). The
// shell adapter (ConfigPersistence) fills Config.iconUrl, and shell.qml must
// mirror that resolver onto KernelSettings before surfaces are created. When
// the mirror is missing, every dock pin with a theme icon name silently falls
// back to its Material glyph (Lutris -> speedometer, System Settings -> window).
Item {
    id: testRoot
    width: 400
    height: 300

    Component {
        id: appIconComponent

        MaterialIcon {
            iconName: "net.lutris.Lutris"
            text: "rocket_launch"
            size: 24
        }
    }

    function read(relUrl) {
        const xhr = new XMLHttpRequest();
        const bust = (relUrl.indexOf("?") < 0 ? "?v=" : "&v=") + Date.now() + Math.random();
        xhr.open("GET", Qt.resolvedUrl(relUrl) + bust, false);
        xhr.send();
        return xhr.responseText || "";
    }

    function assert(condition, message) {
        if (!condition) {
            console.error("FAIL: " + message);
            Qt.exit(1);
            throw new Error(message);
        }
    }

    function run() {
        // 1. Port contract: without a resolver the URL is empty; the shell's
        //    resolver object supplies iconUrl(name), because a QML Binding.value
        //    cannot carry a bare function.
        assert(KernelSettings.iconUrl("net.lutris.Lutris") === "",
            "KernelSettings must degrade to an empty URL before the shell wires its resolver");

        KernelSettings.iconResolver = {
            iconUrl: function (name) { return "file:///icons/" + name + ".svg"; }
        };
        assert(KernelSettings.iconUrl("net.lutris.Lutris") === "file:///icons/net.lutris.Lutris.svg",
            "KernelSettings.iconUrl must use the resolver object supplied by the shell");

        // 2. MaterialIcon must consume that resolver, so a pinned app draws its
        //    real theme icon rather than the Material fallback glyph.
        const icon = appIconComponent.createObject(testRoot);
        assert(icon.resolvedIconUrl === "file:///icons/net.lutris.Lutris.svg",
            "MaterialIcon must resolve an app icon name through KernelSettings.iconUrl, got: " + icon.resolvedIconUrl);
        icon.destroy();
        KernelSettings.iconResolver = null;

        // 3. Shell wiring contract: shell.qml binds the shell-side icon lookup
        //    adapter onto the KernelSettings port at creation time. A bare
        //    function value would be rejected by Binding.value (QVariant), and a
        //    late property initializer runs after the surfaces already resolved
        //    their icons, so the binding must carry the adapter object.
        const shell = read("../shell.qml");
        assert(/Binding\s*\{\s*target:\s*KernelSettings;\s*property:\s*"iconResolver";\s*value:\s*ConfigPersistence\s*\}/.test(shell),
            "shell.qml must bind KernelSettings.iconResolver to the ConfigPersistence adapter");

        // 4. One registration for the Host module: a relative ../Host import is
        //    a second singleton instance with none of the shell's bindings, so
        //    MaterialIcon (and the live theme) read defaults instead of the shell.
        for (const rel of ["components/MaterialIcon.qml", "theme/Theme.qml", "theme/Colors.qml"]) {
            const src = read("../modules/Astral/Kernel/" + rel);
            assert(/^import Astral\.Kernel\.Host 1\.0$/m.test(src),
                rel + " must import the Host module URI");
            assert(!/^import "\.\.\/Host"$/m.test(src),
                rel + " must not import ../Host by relative path (duplicate singleton registration)");
        }

        console.log("PASS: KernelSettings icon resolver wiring tests passed!");
        Qt.exit(0);
    }

    Component.onCompleted: run()
}
