import QtQuick
import "../modules/Astral/Kernel/theme"
import "../modules/Astral/Kernel/components"
import "../modules/Astral/Kernel/config"
import "../dock/popouts"

Item {
    id: testRoot
    width: 600
    height: 800

    Timer {
        interval: 50
        running: true
        repeat: false
        onTriggered: runTests()
    }

    function assert(cond, msg) {
        if (!cond) {
            console.error("FAIL: " + msg);
            Qt.exit(1);
            throw new Error(msg);
        }
        return true;
    }

    // Host AiTokensSection directly in testMode
    AiTokensSection {
        id: aiSection
        anchors.centerIn: parent
        testMode: true
        testWarningLevel: "warning"
        testProviders: [
            {
                provider: "gemini",
                display_name: "Gemini (Antigravity)",
                plan_type: "Pro Plan",
                is_available: true,
                account_email: "gitawego@gmail.com",
                accounts: [
                    { id: "gitawego@gmail.com", identity: "gitawego@gmail.com", is_active: true },
                    { id: "secondary@gmail.com", identity: "secondary@gmail.com", is_active: false }
                ],
                windows: [
                    { label: "5h", used_percent: 88.0, remaining_percent: 12.0, reset_at: "in 1 hour" },
                    { label: "weekly", used_percent: 20.0, remaining_percent: 80.0, reset_at: "in 6 days" }
                ]
            },
            {
                provider: "opencode",
                display_name: "OpenCode Go",
                plan_type: "Go Plan",
                is_available: true,
                account_email: "",
                accounts: [],
                windows: [
                    { label: "5h", used_percent: 40.0, remaining_percent: 60.0, reset_at: "in 2 hours" }
                ]
            },
            {
                provider: "minimax-cn",
                display_name: "MiniMax",
                plan_type: "Pay-as-you-go",
                is_available: false,
                account_email: "",
                accounts: [
                    { id: "default", label: "Default Account", is_active: true }
                ],
                error_message: "Session expired — sign in again",
                windows: []
            }
        ]
    }

    function readLocalFile(relPath) {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", Qt.resolvedUrl(relPath), false);
        xhr.send();
        return xhr.responseText;
    }

    function runTests() {
        console.log("RUNNING: AI Popout and Section Unit Tests");

        // 1. Initial dimensions check
        assert(aiSection !== null, "AiTokensSection must exist");
        assert(aiSection.implicitWidth === 320, "AiTokensSection implicitWidth must be 320, got " + aiSection.implicitWidth);
        assert(aiSection.implicitHeight > 0, "AiTokensSection implicitHeight must be > 0, got " + aiSection.implicitHeight);

        // 2. Active provider selection
        assert(aiSection.currentProvider !== null, "currentProvider must not be null");
        assert(aiSection.currentProvider.provider === "gemini", "Gemini must be initial provider");
        assert(aiSection.warningLevel === "warning", "warningLevel must be warning");

        // 3. Active account vs selected account separation
        assert(aiSection.activeAccount !== null, "activeAccount must not be null");
        assert(aiSection.activeAccount.identity === "gitawego@gmail.com", "Active account must be gitawego@gmail.com");
        assert(aiSection.selectedAccount.identity === "gitawego@gmail.com", "Default selected account must be active account");

        // Select secondary account to inspect
        aiSection.selectedAccountIdentity = "secondary@gmail.com";
        assert(aiSection.selectedAccount.identity === "secondary@gmail.com", "Selected account must now be secondary@gmail.com");
        assert(aiSection.activeAccount.identity === "gitawego@gmail.com", "Active account must remain gitawego@gmail.com");

        // 4. Antigravity has exactly two Gemini meters: 5h and weekly.
        // An inactive account is a preview, not a switch, so it must not inherit
        // the active account's windows.
        assert(aiSection.currentWindows.length === 0,
            "A selected inactive account must not borrow the active account's quota");
        assert(aiSection.selectedAccountHasNoQuota === true,
            "An inactive account with no quota read must show the switch hint");
        assert(aiSection.selectedAccountHintItem.visible === true,
            "The switch hint must be visible for an unread inactive account");

        aiSection.selectedAccountIdentity = "gitawego@gmail.com";
        assert(aiSection.selectedAccount.identity === "gitawego@gmail.com", "Selected active account must resolve");
        assert(aiSection.currentWindows.length === 2, "Expected 2 quota windows for Gemini (5h, weekly)");
        assert(aiSection.currentWindows[0].label === "5h", "1st Gemini window must be 5h");
        assert(aiSection.currentWindows[1].label === "weekly", "2nd Gemini window must be weekly");
        assert(aiSection.currentWindows.every(w => w.label !== "monthly"),
            "Antigravity has no Gemini monthly meter and the UI must not invent one");
        assert(aiSection.isPayAsYouGo === false, "A healthy Gemini provider is not pay-as-you-go");

        // A weekly-only (Free/AI Plus) account must still render its one meter.
        assert(aiSection.accountQuotaText({ weekly_remaining_percent: 73.0 }) === "wk 73%",
            "A weekly-only account must not disappear because the 5h field is null");
        assert(aiSection.hasAccountQuota({ weekly_remaining_percent: 73.0 }) === true,
            "A weekly-only account has a usable quota line");

        // 5. Switch active provider to OpenCode
        aiSection.activeProviderIndex = 1;
        assert(aiSection.currentProvider !== null, "currentProvider must not be null after switch");
        assert(aiSection.currentProvider.provider === "opencode", "OpenCode must be active provider after switch");

        // 6. Switch to MiniMax pay-as-you-go provider
        aiSection.activeProviderIndex = 2;
        assert(aiSection.currentProvider !== null, "MiniMax must not be null");
        assert(aiSection.currentProvider.provider === "minimax-cn", "MiniMax must be 3rd provider");
        assert(aiSection.currentWindows.length === 0, "MiniMax pay-as-you-go should have empty windows");

        // 6b. A provider that answered without quota must explain itself, not render blank
        assert(aiSection.hasProviderError === true, "A provider with error_message and no windows must flag an error state");
        assert(aiSection.providerErrorMessage === "Session expired — sign in again", "Provider error text must surface verbatim, got: " + aiSection.providerErrorMessage);
        assert(aiSection.currentProvider.error_message === aiSection.providerErrorMessage, "Banner text must come from the provider snapshot");

        assert(aiSection.providerErrorBanner !== null && aiSection.providerErrorBanner !== undefined, "AiTokensSection must define a providerErrorBanner");
        assert(aiSection.providerErrorBanner.visible === true, "Provider error banner must be visible for a failed provider");
        assert(aiSection.isPayAsYouGo === false,
            "A failed provider must never claim 'no quota window restrictions'");
        assert(aiSection.payAsYouGoItem.visible === false,
            "The pay-as-you-go row must be hidden while the provider is failing");

        // 6c. The header must not claim health while a provider needs a sign-in
        aiSection.testWarningLevel = "normal";
        assert(aiSection.providerErrorCount === 1, "Exactly one provider must be counted as failed, got " + aiSection.providerErrorCount);
        assert(aiSection.statusText === "1 provider needs attention", "Header must report the failing provider count, got: " + aiSection.statusText);
        assert(Qt.colorEqual(aiSection.statusColor, "#F59E0B"), "Sign-in state must use the attention colour, got: " + aiSection.statusColor);

        // 7. Test critical warning tier
        aiSection.testWarningLevel = "critical";
        assert(aiSection.warningLevel === "critical", "warningLevel must update to critical");

        // 8. Account switching and inspect separation
        aiSection.activeProviderIndex = 0; // Back to gemini
        assert(aiSection.currentProvider !== null && aiSection.currentProvider.accounts !== undefined, "currentProvider must have accounts");
        assert(aiSection.currentProvider.accounts.length === 2, "Expected 2 gemini accounts in test data");
        assert(aiSection.currentProvider.accounts[0].is_active === true, "First account must be active in test model");
        assert(aiSection.currentProvider.accounts[1].is_active === false, "Second account must be inactive in test model");

        // 8b. A healthy provider must not show the failure banner
        assert(aiSection.hasProviderError === false, "A provider with quota windows must not flag an error state");
        assert(aiSection.providerErrorBanner !== null && aiSection.providerErrorBanner !== undefined, "Provider error banner node must exist even when hidden");
        assert(aiSection.providerErrorBanner.visible === false, "Provider error banner must be hidden for a healthy provider");

        // 8c. The header reports the failing provider set, regardless of which tab is selected
        aiSection.testWarningLevel = "normal";
        assert(aiSection.statusText === "1 provider needs attention", "Other providers still failed, so the header must stay honest, got: " + aiSection.statusText);
        aiSection.activeProviderIndex = 2;
        assert(aiSection.statusText === "1 provider needs attention", "Header must not depend on the selected tab");
        aiSection.activeProviderIndex = 0;

        // 9. Provider brand icon URL resolution & asset availability
        const cfgSrc = readLocalFile("../modules/Astral/Kernel/config/Config.qml");
        assert(cfgSrc.indexOf("function providerIconUrl(") !== -1, "Config.qml must define providerIconUrl()");
        assert(cfgSrc.indexOf('"gemini"') !== -1, "Config.qml providerIconUrl must handle gemini");
        assert(cfgSrc.indexOf('"minimax"') !== -1, "Config.qml providerIconUrl must handle minimax");
        assert(cfgSrc.indexOf('"xiaomi"') !== -1, "Config.qml providerIconUrl must handle xiaomi");
        assert(cfgSrc.indexOf('"deepseek"') !== -1, "Config.qml providerIconUrl must handle deepseek");
        assert(cfgSrc.indexOf('"anthropic"') !== -1, "Config.qml providerIconUrl must handle anthropic");
        assert(cfgSrc.indexOf('"openai"') !== -1, "Config.qml providerIconUrl must handle openai");
        assert(cfgSrc.indexOf('"antigravity"') !== -1, "Config.qml providerIconUrl must handle antigravity");
        // The contract is "provider icons are built from the theme's icons folder
        // as <name>.svg" - not the number of "../" in front of that folder, which
        // changes whenever the kernel moves inside the tree.
        assert(cfgSrc.indexOf("theme/assets/icons/") !== -1 && cfgSrc.indexOf('+ ".svg"') !== -1,
            "Config.qml providerIconUrl must construct theme/assets/icons SVG URL");

        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/gemini.svg").length > 0, "gemini.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/minimax.svg").length > 0, "minimax.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/opencode.svg").length > 0, "opencode.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/opencode-dark.svg").length > 0, "opencode-dark.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/xiaomi.svg").length > 0, "xiaomi.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/deepseek.svg").length > 0, "deepseek.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/anthropic.svg").length > 0, "anthropic.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/openai.svg").length > 0, "openai.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/ollama.svg").length > 0, "ollama.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/ollama-dark.svg").length > 0, "ollama-dark.svg must exist");
        assert(readLocalFile("../modules/Astral/Kernel/theme/assets/icons/antigravity.svg").length > 0, "antigravity.svg must exist");

        if (typeof Config !== "undefined" && typeof Config.providerIconUrl === "function") {
            assert(Config.providerIconUrl("gemini").indexOf("gemini.svg") !== -1, "Gemini icon URL must end with gemini.svg");
            assert(Config.providerIconUrl("minimax-cn").indexOf("minimax.svg") !== -1, "MiniMax icon URL must end with minimax.svg");
        }

        // 10. Account row tabular column alignment & Manage button verification
        const aiSecSrc = readLocalFile("../dock/popouts/AiTokensSection.qml");
        assert(aiSecSrc.indexOf("Layout.preferredWidth: 116") !== -1, "Quota percentages must have fixed preferredWidth 116 for tabular alignment");
        assert(aiSecSrc.indexOf("horizontalAlignment: Text.AlignRight") !== -1, "Quota percentages must be right aligned");
        assert(aiSecSrc.indexOf("Layout.preferredWidth: 46") !== -1, "Action buttons must be housed in fixed 46px container");
        assert(aiSecSrc.indexOf("Manage in Settings button") !== -1, "AiTokensSection must have manage button directing to settings panel");
        assert(aiSecSrc.indexOf("ActionPill") !== -1, "AiTokensSection must use reusable ActionPill component");

        console.log("PASS: AI Popout and Section Unit Tests");
        Qt.exit(0);
    }
}
