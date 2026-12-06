import QtQuick
import QtQuick.Layouts
import "../modules/Astral/Kernel/components"
import "../modules/Astral/Kernel/theme"
import "../modules/Astral/Kernel/config"
import "../shell"
import "../modules/Astral/Apps/Dashboard"
import "../modules/Astral/Apps/Ai"

Item {
    id: testRoot
    width: 1280
    height: 900

    AiApp {
        id: aiTab
        visible: false
        anchors.fill: parent
        testMode: true
        testWarningLevel: "normal"
        testProviders: [
            {
                provider_id: "gemini",
                provider: "gemini",
                display_name: "Google Gemini (Antigravity)",
                plan_type: "Google AI Pro",
                is_available: true,
                account_email: "hongbo.lu.fr@gmail.com",
                accounts: [
                    { id: "acc-1", identity: "gitawego@gmail.com", is_active: false, five_hour_remaining_percent: 100.0, weekly_remaining_percent: 73.3 },
                    { id: "acc-2", identity: "hongbo.lu.cn@gmail.com", is_active: false, five_hour_remaining_percent: 0.0, weekly_remaining_percent: 83.3 },
                    { id: "acc-3", identity: "hongbo.lu.fr@gmail.com", is_active: true, five_hour_remaining_percent: 34.1, weekly_remaining_percent: 89.0 }
                ],
                windows: [
                    { label: "5h", used_percent: 65.9, remaining_percent: 34.1, reset_at: "2026-09-24T00:36:40Z" },
                    { label: "weekly", used_percent: 11.0, remaining_percent: 89.0, reset_at: "2026-09-30T11:56:44Z" }
                ]
            },
            {
                provider_id: "opencode-go",
                provider: "opencode-go",
                display_name: "OpenCode Go",
                plan_type: "Go Plan",
                is_available: true,
                account_email: "",
                accounts: [],
                windows: [
                    { label: "5h", used_percent: 0.0, remaining_percent: 100.0, reset_at: "in 2 hours" },
                    { label: "weekly", used_percent: 28.0, remaining_percent: 72.0, reset_at: "in 4 days" }
                ]
            },
            {
                provider_id: "minimax-cn",
                provider: "minimax-cn",
                display_name: "MiniMax",
                plan_type: "Coding Plan",
                is_available: true,
                account_email: "",
                accounts: [],
                windows: [
                    { label: "5h", used_percent: 0.0, remaining_percent: 100.0, reset_at: "in 3 hours" },
                    { label: "weekly", used_percent: 1.0, remaining_percent: 99.0, reset_at: "in 5 days" }
                ]
            }
        ]
    }

    DashboardApp {
        id: dropdown
        dropX: 150
        dropW: 980
        visible: false
        // The dashboard is an app: it reads the shell through the host it is given, so a
        // suite hands it a stub of the same shape.
        appHost: ({
            state: ({
                dashboardVisible: true,
                dashboardWidth: 980,
                activeDashboardTab: "dashboard",
                dashboardTabs: [
                    { id: "dashboard", label: "Dashboard", icon: "dashboard", enabled: true },
                    { id: "media", label: "Media", icon: "media", enabled: true },
                    { id: "performance", label: "Performance", icon: "performance", enabled: true },
                    { id: "ai", label: "AI Quotas", icon: "auto_awesome", enabled: true },
                    { id: "workspaces", label: "Workspaces", icon: "workspaces", enabled: true },
                    { id: "downloads", label: "Downloads", icon: "download", enabled: true }
                ]
            }),
            intents: null,
            session: null,
            media: null,
            metrics: null
        })
    }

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

    function runTests() {
        console.log("RUNNING: AiTab & CentralDropdown 6-Tab Architecture Unit Tests");

        // 1. AiTab instantiation & seamless Item contract
        assert(aiTab !== null, "AiTab must instantiate");
        assert(typeof aiTab.border === "undefined" || aiTab.border.width === 0,
               "AiTab must NOT have an outer border (must be seamless Item or borderless)");

        // 2. AiTab implicit dimensions
        assert(aiTab.implicitWidth >= 680, "AiTab implicitWidth should be at least 680, got: " + aiTab.implicitWidth);
        assert(aiTab.implicitHeight >= 300, "AiTab implicitHeight should be at least 300, got: " + aiTab.implicitHeight);

        // 3. Provider list & initial provider selection
        assert(aiTab.providersList.length === 3, "AiTab providersList should have 3 providers");
        assert(aiTab.currentProvider !== null, "currentProvider should not be null");
        assert(aiTab.currentProvider.provider_id === "gemini", "Initial provider should be gemini");

        // 4. Provider tab switching
        aiTab.activeProviderIndex = 1;
        assert(aiTab.currentProvider.provider_id === "opencode-go", "Switching activeProviderIndex to 1 should select opencode-go");
        assert(aiTab.currentWindows.length === 2, "opencode-go should have 2 windows");

        aiTab.activeProviderIndex = 2;
        assert(aiTab.currentProvider.provider_id === "minimax-cn", "Switching activeProviderIndex to 2 should select minimax-cn");

        // Switch back to gemini
        aiTab.activeProviderIndex = 0;
        assert(aiTab.currentProvider.provider_id === "gemini", "Switching back to gemini");

        // 5. Account switching / selection
        assert(aiTab.activeAccount !== null, "activeAccount should be resolved");
        assert(aiTab.activeAccount.identity === "hongbo.lu.fr@gmail.com", "Active account should be hongbo.lu.fr@gmail.com");

        aiTab.selectedAccountIdentity = "gitawego@gmail.com";
        assert(aiTab.selectedAccount !== null, "selectedAccount should be resolved");
        assert(aiTab.selectedAccount.identity === "gitawego@gmail.com", "selectedAccount should be gitawego@gmail.com");
        assert(aiTab.currentWindows.length === 0,
            "An inactive account preview must not borrow the active account's quota");
        assert(aiTab.selectedAccountHasNoQuota === true,
            "An inactive account with no quota read must show the switch hint");
        // The suite keeps AiApp hidden; Item.visible propagates to children, so make
        // the surface visible for the structural visibility checks.
        aiTab.visible = true;
        assert(aiTab.selectedAccountHintItem.visible === true,
            "The switch hint must be visible for an unread inactive account");
        aiTab.visible = false;

        aiTab.selectedAccountIdentity = "hongbo.lu.fr@gmail.com";
        assert(aiTab.selectedAccount.is_active === true, "The active account must be selected for a live read");
        assert(aiTab.currentWindows.length === 2, "The active Gemini account must show its two group meters");
        assert(aiTab.isPayAsYouGo === false, "A healthy Gemini provider is not pay-as-you-go");
        assert(aiTab.accountQuotaText({ weekly_remaining_percent: 73.0 }) === "wk 73%",
            "A weekly-only account must still render its meter");

        // 5b. A failed provider must explain itself and must not claim health.
        const originalProviders = aiTab.testProviders;
        aiTab.testProviders = [{
            provider_id: "gemini",
            provider: "gemini",
            display_name: "Google Gemini (Antigravity)",
            is_available: false,
            account_email: "hongbo.lu.fr@gmail.com",
            accounts: [{ id: "acc-3", identity: "hongbo.lu.fr@gmail.com", is_active: true }],
            error_message: "Antigravity CLI did not return quota — open Antigravity and run /usage",
            windows: []
        }];
        assert(aiTab.hasProviderError === true, "A failed Gemini provider must flag an error state");
        aiTab.visible = true;
        assert(aiTab.providerErrorBanner.visible === true, "AiApp must show the provider error banner");
        aiTab.visible = false;
        assert(aiTab.providerErrorMessage.indexOf("Antigravity CLI") !== -1,
            "The banner must carry the actionable Antigravity CLI message");
        aiTab.testProviders = originalProviders;
        assert(aiTab.hasProviderError === false, "Restoring a healthy provider must clear the error state");

        // 6. Reset time formatting function
        assert(aiTab.formatResetTime("in 2 hours") === "in 2 hours", "formatResetTime should preserve literal 'in 2 hours'");
        let futureIso = new Date(Date.now() + 7200 * 1000).toISOString();
        let formattedIso = aiTab.formatResetTime(futureIso);
        assert(formattedIso.indexOf("Resets in") !== -1, "formatResetTime should format ISO string, got: " + formattedIso);

        // 7. CentralDropdown 6-tab registration (ai sits immediately after performance)
        assert(dropdown !== null, "CentralDropdown must instantiate");
        assert(dropdown.tabs.length === 6, "CentralDropdown tabs must contain exactly 6 tabs, got: " + dropdown.tabs.length);
        assert(dropdown.tabs[3].id === "ai", "CentralDropdown 4th tab must be 'ai', got: " + dropdown.tabs[3].id);
        assert(dropdown.tabs[3].label === "AI Quotas", "CentralDropdown 4th tab label must be 'AI Quotas'");
        assert(dropdown.tabs[4].id === "workspaces", "CentralDropdown 5th tab must be 'workspaces', got: " + dropdown.tabs[4].id);
        assert(dropdown.tabs[5].id === "downloads", "CentralDropdown 6th tab must be 'downloads', got: " + dropdown.tabs[5].id);
        assert(dropdown.tabs[5].label === "Downloads", "CentralDropdown 6th tab label must be 'Downloads'");

        // 8. Tab repeater item count
        let repeater = dropdown.tabRepeaterItem;
        assert(repeater !== undefined && repeater !== null, "CentralDropdown must expose tabRepeaterItem");
        assert(repeater.count === 6, "tabRepeater count must be 6, got: " + repeater.count);

        // 9. Tab sliding indicator activeIdx mapping
        let slidingIndicator = dropdown.tabSlidingIndicatorItem;
        assert(slidingIndicator !== undefined && slidingIndicator !== null, "CentralDropdown must expose tabSlidingIndicatorItem");

        dropdown.activeTab = "ai";
        assert(slidingIndicator.activeIdx === 3, "tabSlidingIndicator activeIdx should be 3 when activeTab is 'ai', got: " + slidingIndicator.activeIdx);

        dropdown.activeTab = "downloads";
        assert(slidingIndicator.activeIdx === 5, "tabSlidingIndicator activeIdx should be 5 when activeTab is 'downloads', got: " + slidingIndicator.activeIdx);

        // 10. Cache hit rate format token count helper
        assert(aiTab.formatTokenCount(120000000) === "120.0M", "formatTokenCount 120M");
        assert(aiTab.formatTokenCount(1500000000) === "1.5B", "formatTokenCount 1.5B");
        assert(aiTab.formatTokenCount(5000) === "5.0k", "formatTokenCount 5k");
        assert(aiTab.formatTokenCount(42) === "42", "formatTokenCount 42");

        // 11. Provider-aware discovery badges must not claim a removed Cockpit source
        assert(typeof aiTab.getProviderDiscoveryBadges === "function", "aiTab.getProviderDiscoveryBadges must be a function");
        let geminiBadges = aiTab.getProviderDiscoveryBadges({ provider_id: "gemini" });
        assert(geminiBadges.indexOf("Desktop Keyring") !== -1, "Gemini discovery must reference Desktop Keyring");
        assert(geminiBadges.indexOf("Cockpit") === -1, "Gemini discovery must NEVER reference Cockpit");
        assert(aiTab.getProviderDiscoverySource({ provider_id: "gemini" }).indexOf("Cockpit") === -1,
            "Gemini discovery source must NEVER reference Cockpit");

        let opencodeBadges = aiTab.getProviderDiscoveryBadges({ provider_id: "opencode-go" });
        assert(opencodeBadges.indexOf("OpenCode Config") !== -1, "OpenCode discovery must reference OpenCode Config");
        assert(opencodeBadges.indexOf("Pi Agent") !== -1, "OpenCode discovery must reference Pi Agent");
        assert(opencodeBadges.indexOf("Cockpit") === -1, "OpenCode discovery must NEVER reference Cockpit");

        let minimaxBadges = aiTab.getProviderDiscoveryBadges({ provider_id: "minimax-cn" });
        assert(minimaxBadges.indexOf("Pi Agent Sessions") !== -1, "MiniMax discovery must reference Pi Agent");
        assert(minimaxBadges.indexOf("Cockpit") === -1, "MiniMax discovery must NEVER reference Cockpit");

        let zcodeBadges = aiTab.getProviderDiscoveryBadges({ provider_id: "zcode" });
        assert(zcodeBadges.indexOf("ZCode Rules") !== -1, "ZCode discovery must reference ZCode Rules");
        assert(zcodeBadges.indexOf("ZCode Sessions") !== -1, "ZCode discovery must reference ZCode Sessions");
        assert(aiTab.getProviderShortName({ provider_id: "zcode" }) === "ZCode", "ZCode short name must be ZCode");
        assert(aiTab.getProviderIcon({ provider_id: "zcode" }) === "code", "ZCode icon must be code");

        // 12. Privacy Mode & Identity Masking
        assert(typeof aiTab.privacyMode === "boolean", "privacyMode must be a boolean property");
        assert(typeof aiTab.maskIdentity === "function", "maskIdentity must be a function");
        assert(aiTab.maskIdentity("gitawego@gmail.com") === "••••••••@gmail.com", "maskIdentity must mask email prefix");
        aiTab.privacyMode = true;
        assert(aiTab.privacyMode === true, "privacyMode should toggle to true");
        aiTab.privacyMode = false;
        assert(aiTab.privacyMode === false, "privacyMode should toggle back to false");

        console.log("PASS: All AiTab & CentralDropdown 6-Tab Unit Tests passed successfully!");
        Qt.exit(0);
    }
}
