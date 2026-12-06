//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
//@ pragma UseWebEngine

import QtQuick
import Quickshell
import Quickshell.Io
import "./modules/Astral/Kernel/config"
import "./modules/Astral/Kernel/theme"
import "./shell"
import Astral.Kernel.Host 1.0
import "./modules/Astral/Apps/Workspaces"
import "./modules/Astral/Apps/Media"
import "./modules/Astral/Apps/Performance"
import "./modules/Astral/Apps/Ai"
import "./modules/Astral/Apps/Downloads"
import "./modules/Astral/Apps/Assistant"
import "./modules/Astral/Apps/Launcher"
import "./modules/Astral/Apps/Skills"
import "./modules/Astral/Apps/Overview"
import "./settings_gui"
import "./modules/Astral/Kernel/services"

ShellRoot {
    id: root

    // Keep the settings adapter alive: it owns the settings files, daemon writes and
    // icon lookup, and fills the pure-Qt Config before surfaces read it.
    readonly property bool configPersistenceReady: ConfigPersistence !== null

    // Kernel components read the app-facing token shims; fill them from the live
    // singletons before any surface or app is created.
    Binding {
        target: KernelTokens
        property: "theme"
        value: Theme
    }
    Binding {
        target: KernelTokens
        property: "colors"
        value: Colors
    }

    // The design layer reads settings through a pure-Qt port, not Config's
    // persistence. Mirror the live values here once, before surfaces are created.
    Binding { target: KernelSettings; property: "isDarkMode"; value: Config.isDarkMode }
    Binding { target: KernelSettings; property: "dynamicColors"; value: Config.dynamicColors }
    Binding { target: KernelSettings; property: "themePreset"; value: Config.themePreset }
    Binding { target: KernelSettings; property: "themeArchetype"; value: Config.themeArchetype }
    Binding { target: KernelSettings; property: "themeBlurStrength"; value: Config.themeBlurStrength }
    Binding { target: KernelSettings; property: "themeCornerRadius"; value: Config.themeCornerRadius }
    Binding { target: KernelSettings; property: "activeDashboardTab"; value: Config.activeDashboardTab }
    Binding { target: KernelSettings; property: "dashboardVisible"; value: Config.dashboardVisible }
    Binding { target: KernelSettings; property: "borderRounding"; value: Config.borderRounding }
    Binding { target: KernelSettings; property: "borderThickness"; value: Config.borderThickness }
    Binding { target: KernelSettings; property: "mediaAvatar"; value: Config.mediaAvatar }


    // Colors no longer imports the service (that cycle produced a partially
    // constructed palette); the shell supplies the live AI activity source.
    readonly property bool paletteSeeded: {
        Colors.aiActivity = AiActivityService;
        return true;
    }

    // The app platform is declared before the surfaces that use it: a pane asks the
    // host for an app during its own creation, so the host and its plan must already
    // exist (that ordering bug is in spec C.10).
    // ---- app platform wiring -------------------------------------------------
    // The shell owns its state, its window model, and its actions; a surface gets
    // them injected. An imported singleton would be a copy (spec C.9/C.10).
    ShellState {
        id: shellState
        overviewVisible: Config.overviewVisible
        commandLauncherVisible: Config.commandLauncherVisible
        commandLauncherMode: Config.commandLauncherMode
        commandLauncherInitialQuery: Config.commandLauncherInitialQuery
        themePreset: Config.themePreset
        aiTerminal: Config.aiTerminal
        aiDefaultAgent: Config.aiDefaultAgent
        dashboardVisible: Config.dashboardVisible
        dashboardWidth: Config.dashboardWidth
        dashboardMotion: Config.dashboardMotion
        // Only the tabs an enabled app provides: disabling an app removes its tab from the
        // strip instead of leaving a pane that apologises (spec C.35).
        //
        // `AppStates.integrations` is read first on purpose: a call into a singleton creates
        // no QML dependency, so binding straight to the function would evaluate once (when the
        // map was still empty) and never again — the strip vanished instead of updating.
        dashboardTabs: {
            // Read the map first: see the note above about function calls and dependencies.
            const map = AppStates.integrations;
            return AppStates.providedOnly("dashboardTab", Config.dashboardTabs);
        }
        perfSelectedDevice: Config.perfSelectedDevice
        activeDashboardTab: Config.activeDashboardTab
        hostAvatar: Config.hostAvatar
        hostAvatarBg: Config.hostAvatarBg
        hostAvatarBgOpacity: Config.hostAvatarBgOpacity
        hostAvatarBorder: Config.hostAvatarBorder
        bongoCatAvatar: Config.bongoCatAvatar
        daemonBin: Config.daemonBin
        iconResolver: function (name) { return Config.iconUrl(name); }
        mediaAvatar: Config.mediaAvatar
        mediaVisualizerStyle: Config.mediaVisualizerStyle
        downloadsSegment: Config.activeDownloadsSegment
        downloadsDir: Config.downloadsDir
        downloadsSplit: Config.downloadsSplit
        downloadsMaxConcurrent: Config.downloadsMaxConcurrent
        downloadsSpeedLimit: Config.downloadsSpeedLimit
        downloadsBorderEffect: Config.downloadsBorderEffect
        aiPrivacyMode: Config.aiPrivacyMode
        assistantVisible: Config.assistantVisible
        assistantSessionsVisible: Config.assistantSessionsVisible
        providerIconResolver: function (name) { return Config.providerIconUrl(name); }
    }

    SessionPort {
        id: sessionPort
        windows: WindowService.windows
        installedApps: WindowService.installedApps
        overviewThumbnails: WindowService.overviewThumbnails
        activeWindowId: WindowService.activeId
        activateWindowImpl: function (id) { WindowService.activateWindow(id); return true; }
        closeWindowImpl: function (id) { WindowService.closeWindow(id); return true; }
        launchAppImpl: function (target, meta) { WindowService.launchApp(target, meta); return true; }
        reloadInstalledAppsImpl: function () { WindowService.reloadInstalledApps(); return true; }
        startThumbnailsImpl: function () { WindowService.startOverviewThumbnails(); return true; }
        stopThumbnailsImpl: function () { WindowService.stopOverviewThumbnails(); return true; }
        refreshThumbnailsImpl: function () { WindowService.refreshOverviewThumbnails(); return true; }
        openCalendarImpl: function (isoDate) { WindowService.openCalendar(isoDate); return true; }
    }

    // Window/taskbar data and actions for the shell surfaces (dock, frame, menus,
    // thumbnails); the service stays the shell-side authority.
    Binding { target: WindowPort; property: "windows"; value: WindowService.windows }
    Binding { target: WindowPort; property: "pendingLaunches"; value: WindowService.pendingLaunches }
    Binding { target: WindowPort; property: "tray"; value: WindowService.tray }
    Binding { target: WindowPort; property: "activeId"; value: WindowService.activeId }
    Binding { target: WindowPort; property: "activeAppId"; value: WindowService.activeAppId }
    Binding { target: WindowPort; property: "activeTitle"; value: WindowService.activeTitle }
    Binding { target: WindowPort; property: "activeIconName"; value: WindowService.activeIconName }
    Binding { target: WindowPort; property: "activeMaterialIcon"; value: WindowService.activeMaterialIcon }
    Binding { target: WindowPort; property: "hasMaximizedWindow"; value: WindowService.hasMaximizedWindow }
    Binding { target: WindowPort; property: "hasActiveMaximized"; value: WindowService.hasActiveMaximized }
    Binding { target: WindowPort; property: "activePreviewThumbnail"; value: WindowService.activePreviewThumbnail }
    Binding { target: WindowPort; property: "activeWindow"; value: WindowService.activeWindow }
    Binding { target: WindowPort; property: "title"; value: WindowService.title }
    Binding { target: WindowPort; property: "materialIcon"; value: WindowService.materialIcon }
    Binding { target: WindowPort; property: "appId"; value: WindowService.appId }
    Binding { target: WindowPort; property: "activeTrayItem"; value: WindowService.activeTrayItem }
    Binding { target: WindowPort; property: "activeTrayMenuItems"; value: WindowService.activeTrayMenuItems }
    Binding { target: WindowPort; property: "activeTrayLoading"; value: WindowService.activeTrayLoading }
    Binding { target: WindowPort; property: "activePreviewApp"; value: WindowService.activePreviewApp }
    Binding { target: WindowPort; property: "activePreviewLoading"; value: WindowService.activePreviewLoading }
    Binding { target: WindowPort; property: "previewCache"; value: WindowService._previewCache }

    // Telemetry read model: the shell fills the singleton port from SystemService.

    Binding { target: MetricsPort; property: "cpuUsage"; value: SystemService.cpuUsage }
    Binding { target: MetricsPort; property: "cpuTemp"; value: SystemService.cpuTemp }
    Binding { target: MetricsPort; property: "cpuFreqGhz"; value: SystemService.cpuFreqGhz }
    Binding { target: MetricsPort; property: "cpuModel"; value: SystemService.cpuModel }
    Binding { target: MetricsPort; property: "cpuProcesses"; value: SystemService.cpuProcesses }
    Binding { target: MetricsPort; property: "cpuThreads"; value: SystemService.cpuThreads }
    Binding { target: MetricsPort; property: "cpuLoad1m"; value: SystemService.cpuLoad1m }
    Binding { target: MetricsPort; property: "cpuHistory"; value: SystemService.cpuHistory }
    Binding { target: MetricsPort; property: "ramUsage"; value: SystemService.ramUsage }
    Binding { target: MetricsPort; property: "ramTotalBytes"; value: SystemService.ramTotalBytes }
    Binding { target: MetricsPort; property: "ramUsedBytes"; value: SystemService.ramUsedBytes }
    Binding { target: MetricsPort; property: "ramAvailableBytes"; value: SystemService.ramAvailableBytes }
    Binding { target: MetricsPort; property: "ramCachedBytes"; value: SystemService.ramCachedBytes }
    Binding { target: MetricsPort; property: "swapUsage"; value: SystemService.swapUsage }
    Binding { target: MetricsPort; property: "swapTotalBytes"; value: SystemService.swapTotalBytes }
    Binding { target: MetricsPort; property: "swapUsedBytes"; value: SystemService.swapUsedBytes }
    Binding { target: MetricsPort; property: "ramHistory"; value: SystemService.ramHistory }
    Binding { target: MetricsPort; property: "diskUsage"; value: SystemService.diskUsage }
    Binding { target: MetricsPort; property: "diskTotalBytes"; value: SystemService.diskTotalBytes }
    Binding { target: MetricsPort; property: "diskUsedBytes"; value: SystemService.diskUsedBytes }
    Binding { target: MetricsPort; property: "diskAvailableBytes"; value: SystemService.diskAvailableBytes }
    Binding { target: MetricsPort; property: "gpus"; value: SystemService.gpus }
    Binding { target: MetricsPort; property: "gpuUsage"; value: SystemService.gpuUsage }
    Binding { target: MetricsPort; property: "gpuTemp"; value: SystemService.gpuTemp }
    Binding { target: MetricsPort; property: "gpuModel"; value: SystemService.gpuModel }
    Binding { target: MetricsPort; property: "gpuMemoryUsedBytes"; value: SystemService.gpuMemoryUsedBytes }
    Binding { target: MetricsPort; property: "gpuMemoryTotalBytes"; value: SystemService.gpuMemoryTotalBytes }
    Binding { target: MetricsPort; property: "gpuClockGhz"; value: SystemService.gpuClockGhz }
    Binding { target: MetricsPort; property: "gpuHistory"; value: SystemService.gpuHistory }
    Binding { target: MetricsPort; property: "gpuHistories"; value: SystemService.gpuHistories }
    Binding { target: MetricsPort; property: "batteryPercentage"; value: SystemService.batteryPercentage }
    Binding { target: MetricsPort; property: "batteryCharging"; value: SystemService.batteryCharging }
    Binding { target: MetricsPort; property: "batteryWatts"; value: SystemService.batteryWatts }
    Binding { target: MetricsPort; property: "batteryVoltage"; value: SystemService.batteryVoltage }
    Binding { target: MetricsPort; property: "batteryHealth"; value: SystemService.batteryHealth }
    Binding { target: MetricsPort; property: "batteryState"; value: SystemService.batteryState }
    Binding { target: MetricsPort; property: "powerProfile"; value: SystemService.powerProfile }
    Binding { target: MetricsPort; property: "batteryHistory"; value: SystemService.batteryHistory }
    Binding { target: MetricsPort; property: "distroName"; value: SystemService.distroName }
    Binding { target: MetricsPort; property: "compositor"; value: SystemService.compositor }
    Binding { target: MetricsPort; property: "uptime"; value: SystemService.uptime }
    Connections {
        target: SystemService
        function onSelectedGpuIndexChanged() {
            if (MetricsPort.selectedGpuIndex !== SystemService.selectedGpuIndex) {
                MetricsPort.selectedGpuIndex = SystemService.selectedGpuIndex;
            }
        }
    }

    // Transfer model: the shell fills the singleton port from DownloadService.

    Binding { target: DownloadPort; property: "activeTasks"; value: DownloadService.activeTasks }
    Binding { target: DownloadPort; property: "waitingTasks"; value: DownloadService.waitingTasks }
    Binding { target: DownloadPort; property: "stoppedTasks"; value: DownloadService.stoppedTasks }
    Binding { target: DownloadPort; property: "totalProgress"; value: DownloadService.totalProgress }
    Binding { target: DownloadPort; property: "totalCompletedBytes"; value: DownloadService.totalCompletedBytes }
    Binding { target: DownloadPort; property: "totalBytes"; value: DownloadService.totalBytes }
    Binding { target: DownloadPort; property: "totalSpeed"; value: DownloadService.totalSpeed }
    Binding { target: DownloadPort; property: "sessionMaxSpeed"; value: DownloadService.sessionMaxSpeed }
    Binding { target: DownloadPort; property: "sessionMinSpeed"; value: DownloadService.sessionMinSpeed }
    Binding { target: DownloadPort; property: "activeCount"; value: DownloadService.activeCount }
    Binding { target: DownloadPort; property: "indeterminate"; value: DownloadService.indeterminate }
    Binding { target: DownloadPort; property: "isPaused"; value: DownloadService.isPaused }
    Binding { target: DownloadPort; property: "ariaAvailable"; value: DownloadService.ariaAvailable }
    Binding { target: DownloadPort; property: "ariaInstallCommand"; value: DownloadService.ariaInstallCommand }
    Binding { target: DownloadPort; property: "ariaVersion"; value: DownloadService.ariaVersion }
    Binding { target: DownloadPort; property: "ariaInstallable"; value: DownloadService.ariaInstallable }
    Binding { target: DownloadPort; property: "lastError"; value: DownloadService.lastError }
    Binding { target: DownloadPort; property: "installState"; value: DownloadService.installState }
    Binding { target: DownloadPort; property: "installMessage"; value: DownloadService.installMessage }
    Binding { target: DownloadPort; property: "hudText"; value: DownloadService.hudText }
    Binding { target: DownloadPort; property: "defaultDir"; value: DownloadService.defaultDir }
    Binding { target: DownloadPort; property: "defaultSplit"; value: DownloadService.defaultSplit }
    Binding { target: DownloadPort; property: "maxConcurrent"; value: DownloadService.maxConcurrent }
    Binding { target: DownloadPort; property: "speedLimitKbps"; value: DownloadService.speedLimitKbps }
    Connections {
        target: DownloadService
        function onDownloadFinished(gid, name) { DownloadPort.downloadFinished(gid, name); }
        function onDownloadFailed(gid, name) { DownloadPort.downloadFailed(gid, name); }
    }

    // AI quota/account model: the shell fills the singleton port from AiTokenService.

    Binding { target: AiPort; property: "providers"; value: AiTokenService.providers }
    Binding { target: AiPort; property: "highestUsedPercent"; value: AiTokenService.highestUsedPercent }
    Binding { target: AiPort; property: "lowestRemainingPercent"; value: AiTokenService.lowestRemainingPercent }
    Binding { target: AiPort; property: "warningLevel"; value: AiTokenService.warningLevel }
    Binding { target: AiPort; property: "activeGeminiEmail"; value: AiTokenService.activeGeminiEmail }
    Binding { target: AiPort; property: "lastActiveProviderId"; value: AiTokenService.lastActiveProviderId }
    Binding { target: AiPort; property: "fetchedAt"; value: AiTokenService.fetchedAt }
    Binding { target: AiPort; property: "isRefreshing"; value: AiTokenService.isRefreshing }
    Binding { target: AiPort; property: "globalCacheStats"; value: AiTokenService.globalCacheStats }
    Binding { target: AiPort; property: "cacheHitRate"; value: AiTokenService.cacheHitRate }
    Binding { target: AiPort; property: "totalCachedTokens"; value: AiTokenService.totalCachedTokens }
    Binding { target: AiPort; property: "totalInputTokens"; value: AiTokenService.totalInputTokens }
    Binding { target: AiPort; property: "isAuthenticating"; value: AiTokenService.isAuthenticating }
    Binding { target: AiPort; property: "authenticatingEmail"; value: AiTokenService.authenticatingEmail }
    Binding { target: AiPort; property: "authStatusMessage"; value: AiTokenService.authStatusMessage }
    Binding { target: AiPort; property: "lastAuthError"; value: AiTokenService.lastAuthError }
    Binding { target: AiPort; property: "skillInstalled"; value: AiTokenService.skillInstalled }
    Binding { target: AiPort; property: "skillLocations"; value: AiTokenService.skillLocations }
    Binding { target: AiPort; property: "skillOperating"; value: AiTokenService.skillOperating }
    Binding { target: AiPort; property: "appEnabled"; value: AiTokenService.appEnabled }
    Binding { target: AiPort; property: "shouldShowPill"; value: AiTokenService.shouldShowPill }
    Binding { target: AiPort; property: "isUiActive"; value: AiTokenService.isUiActive }
    // Assistant/chat/voice model: the shell fills the singleton port from AssistantService.

    Binding { target: AssistantPort; property: "dispatcher"; value: AssistantService.dispatcher }
    Binding { target: AssistantPort; property: "messages"; value: AssistantService.messages }
    Binding { target: AssistantPort; property: "isStreaming"; value: AssistantService.isStreaming }
    Binding { target: AssistantPort; property: "activeStreamingContent"; value: AssistantService.activeStreamingContent }
    Binding { target: AssistantPort; property: "activeToolProposals"; value: AssistantService.activeToolProposals }
    Binding { target: AssistantPort; property: "messagesRevision"; value: AssistantService.messagesRevision }
    Binding { target: AssistantPort; property: "sessions"; value: AssistantService.sessions }
    Binding { target: AssistantPort; property: "activeSessionId"; value: AssistantService.activeSessionId }
    Binding { target: AssistantPort; property: "activeSessionTitle"; value: AssistantService.activeSessionTitle }
    Binding { target: AssistantPort; property: "selectedHarness"; value: AssistantService.selectedHarness }
    Binding { target: AssistantPort; property: "selectedProviderId"; value: AssistantService.selectedProviderId }
    Binding { target: AssistantPort; property: "selectedModelId"; value: AssistantService.selectedModelId }
    Binding { target: AssistantPort; property: "availableProviders"; value: AssistantService.availableProviders }
    Binding { target: AssistantPort; property: "availableHarnesses"; value: AssistantService.availableHarnesses }
    Binding { target: AssistantPort; property: "discoveredSkills"; value: AssistantService.discoveredSkills }
    Binding { target: AssistantPort; property: "recentCrashes"; value: AssistantService.recentCrashes }
    Binding { target: AssistantPort; property: "dismissedCrashIds"; value: AssistantService.dismissedCrashIds }
    Binding { target: AssistantPort; property: "crashesRevision"; value: AssistantService.crashesRevision }
    Binding { target: AssistantPort; property: "voiceState"; value: AssistantService.voiceState }
    Binding { target: AssistantPort; property: "voiceLevel"; value: AssistantService.voiceLevel }
    Binding { target: AssistantPort; property: "voiceElapsedMs"; value: AssistantService.voiceElapsedMs }
    Binding { target: AssistantPort; property: "voiceLanguage"; value: AssistantService.voiceLanguage }
    Binding { target: AssistantPort; property: "voicePartialText"; value: AssistantService.voicePartialText }
    Binding { target: AssistantPort; property: "voiceCommittedText"; value: AssistantService.voiceCommittedText }
    Binding { target: AssistantPort; property: "voiceLastPolished"; value: AssistantService.voiceLastPolished }
    Binding { target: AssistantPort; property: "voiceTranscript"; value: AssistantService.voiceTranscript }
    Binding { target: AssistantPort; property: "voiceEmptyNotice"; value: AssistantService.voiceEmptyNotice }
    Binding { target: AssistantPort; property: "voiceSpeechDetected"; value: AssistantService.voiceSpeechDetected }
    Binding { target: AssistantPort; property: "voiceDetectedLanguage"; value: AssistantService.voiceDetectedLanguage }
    Binding { target: AssistantPort; property: "voiceLanguageConfidence"; value: AssistantService.voiceLanguageConfidence }
    Binding { target: AssistantPort; property: "voiceContinuousActive"; value: AssistantService.voiceContinuousActive }
    Binding { target: AssistantPort; property: "voiceConsecutiveEmpty"; value: AssistantService.voiceConsecutiveEmpty }
    Binding { target: AssistantPort; property: "voiceLanguageOverride"; value: AssistantService.voiceLanguageOverride }
    Binding { target: AssistantPort; property: "voiceModelInstallProgress"; value: AssistantService.voiceModelInstallProgress }
    Binding { target: AssistantPort; property: "voiceModelInstalling"; value: AssistantService.voiceModelInstalling }
    Binding { target: AssistantPort; property: "voiceVadInstallProgress"; value: AssistantService.voiceVadInstallProgress }
    Binding { target: AssistantPort; property: "voiceVadInstalling"; value: AssistantService.voiceVadInstalling }
    Binding { target: AssistantPort; property: "voiceMicCheckResult"; value: AssistantService.voiceMicCheckResult }
    Binding { target: AssistantPort; property: "voiceMicChecking"; value: AssistantService.voiceMicChecking }
    Binding { target: AssistantPort; property: "voiceSetupMessage"; value: AssistantService.voiceSetupMessage }
    Binding { target: AssistantPort; property: "voiceWarning"; value: AssistantService.voiceWarning }
    Binding { target: AssistantPort; property: "voiceStatus"; value: AssistantService.voiceStatus }
    Binding { target: AssistantPort; property: "voiceAwaitingStart"; value: AssistantService.voiceAwaitingStart }
    Binding { target: AssistantPort; property: "voiceDismissedGap"; value: AssistantService.voiceDismissedGap }
    Binding { target: AssistantPort; property: "isVoiceRecording"; value: AssistantService.isVoiceRecording }
    Binding { target: AssistantPort; property: "isVoiceBusy"; value: AssistantService.isVoiceBusy }
    Binding { target: AssistantPort; property: "voiceEnabled"; value: AssistantService.voiceEnabled }
    Binding { target: AssistantPort; property: "voiceReady"; value: AssistantService.voiceReady }
    Binding { target: AssistantPort; property: "voiceMicUsable"; value: AssistantService.voiceMicUsable }
    Binding { target: AssistantPort; property: "activeCrashes"; value: AssistantService.activeCrashes }
    Binding { target: AssistantPort; property: "unnotifiedCrashes"; value: AssistantService.unnotifiedCrashes }
    Binding { target: AssistantPort; property: "daemonBin"; value: AssistantService.daemonBin }
    Binding { target: AssistantPort; property: "voiceSetupDismissed"; value: AssistantService.voiceSetupDismissed }
    Binding { target: AssistantPort; property: "pendingToolCall"; value: AssistantService.pendingToolCall }
    Binding { target: AssistantPort; property: "discardOutput"; value: AssistantService.discardOutput }
    Binding { target: AssistantPort; property: "piHarness"; value: AssistantService.piHarness }
    Binding { target: AssistantPort; property: "harnessVersion"; value: AssistantService.harnessVersion }
    Binding { target: AssistantPort; property: "harnessInstalled"; value: AssistantService.harnessInstalled }
    Binding { target: AssistantPort; property: "harnessPath"; value: AssistantService.harnessPath }
    Binding { target: AssistantPort; property: "harnessUpdateState"; value: AssistantService.harnessUpdateState }
    Binding { target: AssistantPort; property: "harnessUpdateTarget"; value: AssistantService.harnessUpdateTarget }
    Binding { target: AssistantPort; property: "harnessUpdateMessage"; value: AssistantService.harnessUpdateMessage }
    Binding { target: AssistantPort; property: "harnessUpdateDetail"; value: AssistantService.harnessUpdateDetail }
    Binding { target: AssistantPort; property: "targetId"; value: AssistantService.targetId }
    Binding { target: AssistantPort; property: "callback"; value: AssistantService.callback }
    Binding { target: AssistantPort; property: "mermaidCallbacks"; value: AssistantService.mermaidCallbacks }
    Binding { target: AssistantPort; property: "mermaidReqId"; value: AssistantService.mermaidReqId }
    Binding { target: AssistantPort; property: "currentReqId"; value: AssistantService.currentReqId }
    Connections {
        target: AssistantService
        function onVoiceSentencePolished(original, corrected) { AssistantPort.voiceSentencePolished(original, corrected); }
    }

    // Audio model: volume from PipewireAudio, spectrum from AudioVisualizer.

    Binding { target: AudioPort; property: "ready"; value: PipewireAudio.ready }
    Binding { target: AudioPort; property: "volume"; value: PipewireAudio.volume }
    Binding { target: AudioPort; property: "muted"; value: PipewireAudio.muted }
    Binding { target: AudioPort; property: "sinkName"; value: PipewireAudio.sinkName }
    Binding { target: AudioPort; property: "energy"; value: AudioVisualizer.energy }
    Binding { target: AudioPort; property: "bass"; value: AudioVisualizer.bass }
    Binding { target: AudioPort; property: "mid"; value: AudioVisualizer.mid }
    Binding { target: AudioPort; property: "treble"; value: AudioVisualizer.treble }
    Binding { target: AudioPort; property: "beat"; value: AudioVisualizer.beat }
    Binding { target: AudioPort; property: "bands"; value: AudioVisualizer.bands }
    Binding { target: AudioPort; property: "active"; value: AudioVisualizer.active }
    Binding { target: AudioPort; property: "isStreaming"; value: AudioVisualizer.isStreaming }
    Binding { target: AudioPort; property: "displayBands"; value: AudioVisualizer.displayBands }
    Binding { target: AudioPort; property: "displayEnergy"; value: AudioVisualizer.displayEnergy }
    Binding { target: AudioPort; property: "displayBass"; value: AudioVisualizer.displayBass }
    Binding { target: AudioPort; property: "displayMid"; value: AudioVisualizer.displayMid }
    Binding { target: AudioPort; property: "displayTreble"; value: AudioVisualizer.displayTreble }
    Binding { target: AudioPort; property: "displayBeat"; value: AudioVisualizer.displayBeat }
    Binding { target: AudioPort; property: "arbitrationTick"; value: AudioVisualizer.arbitrationTick }
    // Connectivity model: Wi-Fi from NetworkService, Bluetooth from BluetoothService.

    Binding { target: NetworkPort; property: "wifiEnabled"; value: NetworkService.wifiEnabled }
    Binding { target: NetworkPort; property: "activeSsid"; value: NetworkService.activeSsid }
    Binding { target: NetworkPort; property: "ssid"; value: NetworkService.ssid }
    Binding { target: NetworkPort; property: "signalStrength"; value: NetworkService.signalStrength }
    Binding { target: NetworkPort; property: "connected"; value: NetworkService.connected }
    Binding { target: NetworkPort; property: "scannedNetworks"; value: NetworkService.scannedNetworks }
    Binding { target: NetworkPort; property: "wifiNetworks"; value: NetworkService.wifiNetworks }
    Binding { target: NetworkPort; property: "isUiActive"; value: NetworkService.isUiActive }
    Binding { target: NetworkPort; property: "adapter"; value: BluetoothService.adapter }
    Binding { target: NetworkPort; property: "available"; value: BluetoothService.available }
    Binding { target: NetworkPort; property: "sysPowered"; value: BluetoothService.sysPowered }
    Binding { target: NetworkPort; property: "sysAvailable"; value: BluetoothService.sysAvailable }
    Binding { target: NetworkPort; property: "sysDevices"; value: BluetoothService.sysDevices }
    Binding { target: NetworkPort; property: "powered"; value: BluetoothService.powered }
    Binding { target: NetworkPort; property: "devices"; value: BluetoothService.devices }
    // Clock model: the shell fills the singleton port from ClockZoneService.

    Binding { target: ClockPort; property: "systemZone"; value: ClockZoneService.systemZone }
    Binding { target: ClockPort; property: "referenceZone"; value: ClockZoneService.referenceZone }
    Binding { target: ClockPort; property: "systemOffsetMinutes"; value: ClockZoneService.systemOffsetMinutes }
    Binding { target: ClockPort; property: "referenceOffsetMinutes"; value: ClockZoneService.referenceOffsetMinutes }
    Binding { target: ClockPort; property: "referenceAbbr"; value: ClockZoneService.referenceAbbr }
    Binding { target: ClockPort; property: "referenceDeltaMinutes"; value: ClockZoneService.referenceDeltaMinutes }
    Binding { target: ClockPort; property: "allZones"; value: ClockZoneService.allZones }
    Binding { target: ClockPort; property: "zonesLoaded"; value: ClockZoneService.zonesLoaded }
    Binding { target: ClockPort; property: "zoneDescriptions"; value: ClockZoneService.zoneDescriptions }
    Binding { target: ClockPort; property: "countryNames"; value: ClockZoneService.countryNames }
    Binding { target: ClockPort; property: "zones"; value: ClockZoneService.zones }
    Binding { target: ClockPort; property: "canAdd"; value: ClockZoneService.canAdd }
    Binding { target: ClockPort; property: "maxZones"; value: ClockZoneService.maxZones }
    Binding { target: ClockPort; property: "availableZones"; value: ClockZoneService.availableZones }
    Binding { target: ClockPort; property: "active"; value: ClockZoneService.active }
    Binding { target: ClockPort; property: "pageOpen"; value: ClockZoneService.pageOpen }
    Binding { target: ClockPort; property: "observed"; value: ClockZoneService.observed }
    Binding { target: ClockPort; property: "rows"; value: ClockZoneService.rows }
    Binding { target: ClockPort; property: "zoneOffsets"; value: ClockZoneService.zoneOffsets }
    Binding { target: ClockPort; property: "referenceKnown"; value: ClockZoneService.referenceKnown }
    Binding { target: ClockPort; property: "localTime"; value: ClockZoneService.localTime }
    // Tray/desktop facades: notifications, clipboard history and the session view.

    Binding { target: NotificationPort; property: "dispatcher"; value: NotificationService.dispatcher }
    Binding { target: NotificationPort; property: "currentSummary"; value: NotificationService.currentSummary }
    Binding { target: NotificationPort; property: "currentBody"; value: NotificationService.currentBody }
    Binding { target: NotificationPort; property: "currentAppName"; value: NotificationService.currentAppName }
    Binding { target: NotificationPort; property: "currentIcon"; value: NotificationService.currentIcon }
    Binding { target: NotificationPort; property: "currentImage"; value: NotificationService.currentImage }
    Binding { target: NotificationPort; property: "currentTime"; value: NotificationService.currentTime }
    Binding { target: NotificationPort; property: "hasNotification"; value: NotificationService.hasNotification }
    Binding { target: NotificationPort; property: "currentNotification"; value: NotificationService.currentNotification }
    Binding { target: NotificationPort; property: "currentActions"; value: NotificationService.currentActions }
    Binding { target: NotificationPort; property: "defaultAction"; value: NotificationService.defaultAction }
    Binding { target: NotificationPort; property: "timeoutMs"; value: NotificationService.timeoutMs }
    Binding { target: NotificationPort; property: "history"; value: NotificationService.history }
    Binding { target: NotificationPort; property: "unreadCount"; value: NotificationService.unreadCount }
    Binding { target: NotificationPort; property: "daemonBin"; value: NotificationService.daemonBin }
    Binding { target: NotificationPort; property: "storageQuery"; value: NotificationService.storageQuery }
    Binding { target: NotificationPort; property: "storageConfirmed"; value: NotificationService.storageConfirmed }
    Binding { target: NotificationPort; property: "crashPromptBuffer"; value: NotificationService.crashPromptBuffer }
    Binding { target: NotificationPort; property: "pendingApp"; value: NotificationService.pendingApp }
    Binding { target: ClipboardPort; property: "dispatcher"; value: ClipboardService.dispatcher }
    Binding { target: ClipboardPort; property: "history"; value: ClipboardService.history }
    Binding { target: ClipboardPort; property: "currentText"; value: ClipboardService.currentText }
    Binding { target: ClipboardPort; property: "isBusy"; value: ClipboardService.isBusy }
    Binding { target: ClipboardPort; property: "serviceDir"; value: ClipboardService.serviceDir }
    Binding { target: ClipboardPort; property: "daemonBin"; value: ClipboardService.daemonBin }
    Binding { target: DesktopPort; property: "dispatcher"; value: DesktopSessionFacade.dispatcher }
    Binding { target: DesktopPort; property: "daemonBin"; value: DesktopSessionFacade.daemonBin }
    Binding { target: DesktopPort; property: "profile"; value: DesktopSessionFacade.profile }
    Binding { target: DesktopPort; property: "connection"; value: DesktopSessionFacade.connection }
    Binding { target: DesktopPort; property: "revision"; value: DesktopSessionFacade.revision }
    Binding { target: DesktopPort; property: "focusedOutputId"; value: DesktopSessionFacade.focusedOutputId }
    Binding { target: DesktopPort; property: "isStale"; value: DesktopSessionFacade.isStale }
    Binding { target: DesktopPort; property: "outputs"; value: DesktopSessionFacade.outputs }
    Binding { target: DesktopPort; property: "workspaces"; value: DesktopSessionFacade.workspaces }
    Binding { target: DesktopPort; property: "windows"; value: DesktopSessionFacade.windows }
    Binding { target: DesktopPort; property: "capabilities"; value: DesktopSessionFacade.capabilities }
    Binding { target: DesktopPort; property: "activeId"; value: DesktopSessionFacade.activeId }
    Binding { target: DesktopPort; property: "activeTitle"; value: DesktopSessionFacade.activeTitle }
    Binding { target: DesktopPort; property: "activeAppId"; value: DesktopSessionFacade.activeAppId }
    Binding { target: DesktopPort; property: "activeIconName"; value: DesktopSessionFacade.activeIconName }
    Binding { target: DesktopPort; property: "activeMaterialIcon"; value: DesktopSessionFacade.activeMaterialIcon }
    Binding { target: DesktopPort; property: "hasMaximizedWindow"; value: DesktopSessionFacade.hasMaximizedWindow }
    // The weather read model a dashboard surface may read; the shell owns the
    // fetching service, the app only sees the values.
    // Window/taskbar data and actions for the shell surfaces (dock, frame, menus,
    // thumbnails); the service stays the shell-side authority.
    Binding { target: WindowPort; property: "windows"; value: WindowService.windows }
    Binding { target: WindowPort; property: "pendingLaunches"; value: WindowService.pendingLaunches }
    Binding { target: WindowPort; property: "tray"; value: WindowService.tray }
    Binding { target: WindowPort; property: "activeId"; value: WindowService.activeId }
    Binding { target: WindowPort; property: "activeAppId"; value: WindowService.activeAppId }
    Binding { target: WindowPort; property: "activeTitle"; value: WindowService.activeTitle }
    Binding { target: WindowPort; property: "activeIconName"; value: WindowService.activeIconName }
    Binding { target: WindowPort; property: "activeMaterialIcon"; value: WindowService.activeMaterialIcon }
    Binding { target: WindowPort; property: "hasMaximizedWindow"; value: WindowService.hasMaximizedWindow }
    Binding { target: WindowPort; property: "hasActiveMaximized"; value: WindowService.hasActiveMaximized }
    Binding { target: WindowPort; property: "activePreviewThumbnail"; value: WindowService.activePreviewThumbnail }
    Binding { target: WindowPort; property: "activeWindow"; value: WindowService.activeWindow }
    Binding { target: WindowPort; property: "title"; value: WindowService.title }
    Binding { target: WindowPort; property: "materialIcon"; value: WindowService.materialIcon }
    Binding { target: WindowPort; property: "appId"; value: WindowService.appId }
    Binding { target: WindowPort; property: "activeTrayItem"; value: WindowService.activeTrayItem }
    Binding { target: WindowPort; property: "activeTrayMenuItems"; value: WindowService.activeTrayMenuItems }
    Binding { target: WindowPort; property: "activeTrayLoading"; value: WindowService.activeTrayLoading }
    Binding { target: WindowPort; property: "activePreviewApp"; value: WindowService.activePreviewApp }
    Binding { target: WindowPort; property: "activePreviewLoading"; value: WindowService.activePreviewLoading }
    Binding { target: WindowPort; property: "previewCache"; value: WindowService._previewCache }

    WeatherPort {
        id: weatherPort
        temp: WeatherService.temp
        condition: WeatherService.condition
        weatherIcon: WeatherService.weatherIcon
        city: WeatherService.city
    }

    // The design tokens a migrated surface may read. The shell owns Theme/Colors
    // (including live light/dark and archetype switches); the app reads the port.
    ThemePort {
        id: themePort
        theme: Theme
        colors: Colors
    }

    // The now-playing model: the shell fills the singleton port from MprisMedia and
    // the visualiser, so apps, components and shell surfaces read the same model.
    Binding { target: MediaPort; property: "hasMedia"; value: MprisMedia.hasMedia }
    Binding { target: MediaPort; property: "title"; value: MprisMedia.title }
    Binding { target: MediaPort; property: "artist"; value: MprisMedia.artist }
    Binding { target: MediaPort; property: "album"; value: MprisMedia.album }
    Binding { target: MediaPort; property: "artUrl"; value: MprisMedia.artUrl }
    Binding { target: MediaPort; property: "status"; value: MprisMedia.isAnyPlayerPlaying ? "playing" : (MprisMedia.hasMedia ? "paused" : "stopped") }
    Binding { target: MediaPort; property: "playerName"; value: MprisMedia.identity }
    Binding { target: MediaPort; property: "position"; value: MprisMedia.position }
    Binding { target: MediaPort; property: "length"; value: MprisMedia.length }
    Binding { target: MediaPort; property: "audioActive"; value: AudioVisualizer.active }
    Binding { target: MediaPort; property: "audioEnergy"; value: AudioVisualizer.displayEnergy }
    Binding { target: MediaPort; property: "audioBass"; value: AudioVisualizer.displayBass }
    Binding { target: MediaPort; property: "audioMid"; value: AudioVisualizer.displayMid }
    Binding { target: MediaPort; property: "audioTreble"; value: AudioVisualizer.displayTreble }
    Binding { target: MediaPort; property: "audioBeat"; value: AudioVisualizer.displayBeat }
    Binding { target: MediaPort; property: "audioBands"; value: AudioVisualizer.displayBands }
    Binding { target: MediaPort; property: "loopState"; value: MprisMedia.loopState || "enabled" }
    Binding { target: MediaPort; property: "shuffle"; value: Boolean(MprisMedia.shuffle) }
    Binding { target: MediaPort; property: "canGoNext"; value: Boolean(MprisMedia.canGoNext) }
    Binding { target: MediaPort; property: "canGoPrevious"; value: Boolean(MprisMedia.canGoPrevious) }
    Binding {
        target: MediaPort
        property: "players"
        value: (MprisMedia.players || []).map(function (player) {
            return {
                id: player.busName || "",
                name: MprisMedia.playerIdentity(player)
            };
        })
    }
    Binding { target: MediaPort; property: "activePlayerId"; value: MprisMedia.activePlayer ? (MprisMedia.activePlayer.busName || "") : "" }

    // Desktops, for surfaces that group windows by workspace. Filled from the shell's
    // own KWinWorkspaces: a Loader-loaded surface would get its own copy (C.10).
    WorkspacesPort {
        id: workspacesPort
        desktops: KWinWorkspaces.desktops
        currentId: KWinWorkspaces.currentId
        switchToImpl: function (id) {
            KWinWorkspaces.switchTo(id);
            return true;
        }
        createImpl: function (name) {
            KWinWorkspaces.createDesktop(name);
            return true;
        }
        removeImpl: function (id) {
            KWinWorkspaces.removeDesktop(id);
            return true;
        }
        refreshImpl: function () {
            KWinWorkspaces.refresh();
            return true;
        }
        moveWindowImpl: function (windowId, desktopId) {
            KWinWorkspaces.moveWindow(windowId, desktopId);
            return true;
        }
    }

    IntentBus {
        id: intents
    }

    // Official apps that still share the shell's kernel registration are declared
    // as Components here and loaded through AppHost. The overview is an app now;
    // its old direct instantiation is gone.
    Component {
        id: overviewAppComponent
        OverviewApp {
        design: themePort
        }
    }

    AppRegistry {
        id: bundledApps
        bundledRoot: Qt.resolvedUrl("modules/Astral/Apps/").toString().replace(/^file:\/\//, "")
        // The daemon's records: a bundled app can be disabled or pinned.
        statePath: Paths.appsRegistryPath
    }

    Connections {
        target: bundledApps
        // The registry is the truth for every surface, including the ones that are the
        // shell's own (the dock's AI pill, an app-owned drawer).
        function onRecordsChanged() {
            AppStates.adopt(bundledApps.entries);

            // One boolean for a singleton: the app is on *and* it declares this dock location.
        AiTokenService.appEnabled = bundledApps.isEnabled("org.astralplasma.ai")
            && AppStates.integrationEnabled("dockItem", "ai");
        }
    }

    AppHost {
        id: featureHost
        entries: bundledApps.entries
        state: shellState
        intents: intents
        session: sessionPort
        media: MediaPort
        workspaces: workspacesPort
        metrics: MetricsPort
        ai: AiPort
        downloads: DownloadPort
        weather: weatherPort
        // Shell-declared components share the shell's kernel registration, which is what
        // makes a migrated app themed (spec C.18).
        components: ({
            "org.astralplasma.workspaces": workspacesApp,
            "org.astralplasma.media": mediaApp,
            "org.astralplasma.performance": performanceApp,
            "org.astralplasma.ai": aiApp,
            "org.astralplasma.downloads": downloadsApp,
            "org.astralplasma.skills": skillsApp,
            "org.astralplasma.overview": overviewAppComponent
        })
        eager: ["org.astralplasma.overview"]
        host: ({ level: 1, floor: 1 })
        surfaces: surfaceBroker
        design: themePort
        onAppFailed: function (id, reason) { console.error("app failed: " + id + " - " + reason) }
    }

    SurfaceBroker {
        id: surfaceBroker
        intents: intents
        host: featureHost
    }


    // IPC Handlers for external scripting & shortcuts
    IpcHandler {
        target: "dashboard"
        function toggle(): void { Config.dashboardVisible = !Config.dashboardVisible; }
        function open(): void { Config.dashboardVisible = true; }
        function close(): void { Config.dashboardVisible = false; }
        function setMotion(mode: string): void { Config.setDashboardMotion(mode); }
        function setTab(tab: string): void {
            Config.activeDashboardTab = tab;
            Config.dashboardVisible = true;
        }
        function setPerfDevice(dev: string): void {
            Config.perfSelectedDevice = dev;
            Config.activeDashboardTab = "performance";
            Config.dashboardVisible = true;
        }
        function setDownloadsSegment(seg: string): void {
            Config.activeDashboardTab = "downloads";
            Config.activeDownloadsSegment = seg;
            Config.dashboardVisible = true;
        }
    }

    IpcHandler {
        target: "media"
        // The same call the visualiser-style button makes, so a script (or a verification
        // run) can exercise the exact path without a pointer.
        function setVisualizerStyle(style: string): void {
            if (style !== "radial" && style !== "speaker") {
                console.log("media.setVisualizerStyle: style must be radial or speaker");
                return;
            }
            Config.setMediaVisualizerStyle(style);
        }
        function cyclePlayer(): void { MprisMedia.cyclePlayer(); }
        function selectPlayer(busName: string): void {
            let p = MprisMedia.findMatchingPlayer(busName);
            if (p) MprisMedia.selectPlayer(p);
        }
        function playPause(): void { MprisMedia.playPause(); }
        function next(): void { MprisMedia.next(); }
        function previous(): void { MprisMedia.previous(); }
        function setVisualizer(style: string): void { Config.setMediaVisualizerStyle(style); }
        function toggleVisualizer(): void {
            let next = (Config.mediaVisualizerStyle === "speaker" || Config.mediaVisualizerStyle === "heatmap") ? "radial" : "speaker";
            Config.setMediaVisualizerStyle(next);
        }
    }

    IpcHandler {
        target: "shell"
        // Leaving the shell: `astral-plasma shell exit` (the settings page, the
        // launcher command and the power menu) calls this. The supervisor that
        // started the shell restores the Plasma panels when the process exits.
        function quit(): void { Qt.quit(); }
    }

    IpcHandler {
        target: "settings"
        function toggle(): void { Config.settingsVisible = !Config.settingsVisible; }
        function open(page: string): void {
            Config.openSettings(page);
        }
        // A deep link may name a section too ("Settings > AI > Voice input").
        function openSection(page: string, section: string): void {
            Config.openSettings(page, section);
        }
        function close(): void { Config.settingsVisible = false; }
        function setPage(page: string): void {
            Config.activeSettingsPage = page;
        }
        function scroll(y: real): void {
            settingsWindow.scrollTo(y);
        }
        // A downloaded artifact can hand itself to the consent card (a browser's "open
        // with", or a file manager). Nothing is installed: this only inspects.
        function inspectApp(file: string): void {
            Config.openSettings("apps");
            AppsService.inspect(file);
        }
        // Installing is a separate call on purpose: an artifact may only be *inspected* by
        // arriving, and the install happens when a person confirms it.
        function installApp(file: string): void {
            Config.openSettings("apps");
            AppsService.install(file);
        }
        // The same two calls the Apps page's buttons make, for scripts and verification.
        function removeApp(id: string): void {
            Config.openSettings("apps");
            AppsService.remove(id, false);
        }

    }

    IpcHandler {
        target: "downloads"
        function open(): void { Config.openDownloadsWindow(); }
        function settings(): void {
            Config.openDownloadsWindow();
            downloadsWindow.openSettings();
        }
        function raise(): void { downloadsWindow.raiseWindow(); }
        function close(): void { Config.closeDownloadsWindow(); }
        function toggle(): void { Config.toggleDownloadsWindow(); }
    }

    IpcHandler {
        // The same calls the Skills page makes, for scripts and verification.
        target: "skills"
        function refresh(): void { SkillsService.refresh(); }
        function search(query: string): void { SkillsService.search(query); }
        function setSource(source: string): void { SkillsService.setSearchSource(source); }
        function install(source: string): void { SkillsService.install(source, []); }
        function addSource(input: string, ref: string): void { SkillsService.addSource(input, ref); }
        function enable(sourceId: string, skill: string): void {
            SkillsService.setSkillEnabled(sourceId, skill, true);
        }
        function disable(sourceId: string, skill: string): void {
            SkillsService.setSkillEnabled(sourceId, skill, false);
        }
        function doctor(): void { SkillsService.runDoctor(); }
    }

    IpcHandler {
        target: "ai"
        function refresh(): void { AiTokenService.refresh(true); }
        function switchGemini(account: string): void { AiTokenService.switchGeminiAccount(account); }
        function login(email: string): void { AiTokenService.loginGemini(email); }
        function cancel(): void { AiTokenService.cancelLogin(); }
        function selectProvider(providerId: string): void {
            if (typeof AiTokenService !== "undefined") {
                AiTokenService.lastActiveProviderId = providerId;
            }
        }
        function openPopout(y: real): void {
            // A drawer belongs to whichever app declares it; a disabled app opens nothing.
            if (!AppStates.integrationEnabled("drawer", "ai")) return;
            Config.openBottomPopout("ai", (y !== undefined && y > 0) ? y : 1450);
        }
        function closePopout(): void { Config.closeBottomPopout(); }
        function togglePopout(): void {
            if (Config.bottomPopoutVisible && Config.bottomPopoutMode === "ai") {
                Config.closeBottomPopout();
            } else if (AppStates.integrationEnabled("drawer", "ai")) {
                Config.openBottomPopout("ai", 1450);
            }
        }
        function triggerActivity(agent: string, model: string, displayName: string, brandColor: string, rate: real, tokens: real): void {
            if (typeof AiActivityService !== "undefined") {
                AiActivityService.applyActivity({
                    agent: agent,
                    model: model,
                    display_name: displayName,
                    brand_color: brandColor,
                    brand_icon: "token",
                    is_active: true,
                    intensity: 1.0,
                    request_rate: (rate !== undefined) ? rate : 1.0,
                    token_rate: (tokens !== undefined) ? tokens : 0.0,
                    recent_tokens: (tokens !== undefined) ? tokens : 0.0
                });
            }
        }
        // Quickshell's IPC exposes at most 10 arguments per function, and a
        // function above that limit is dropped silently. `rate` therefore keeps
        // the default the body already applies when it is absent (2.0), instead
        // of being an 11th parameter that made the whole endpoint unusable.
        function triggerMultiActivity(agent1: string, model1: string, name1: string, color1: string, tokens1: real, agent2: string, model2: string, name2: string, color2: string, tokens2: real): void {
            if (typeof AiActivityService !== "undefined") {
                AiActivityService.applyActivity({
                    agent: agent1,
                    model: model1,
                    display_name: name1,
                    brand_color: color1,
                    brand_icon: "token",
                    is_active: true,
                    intensity: 1.0,
                    request_rate: 2.0,
                    token_rate: (tokens1 + tokens2),
                    recent_tokens: (tokens1 + tokens2),
                    active_agents: [
                        {
                            tool_source: agent1,
                            model_id: model1,
                            display_name: name1,
                            brand_color: color1,
                            brand_icon: "auto_awesome",
                            request_rate_rpm: 1.0,
                            token_rate_tpm: tokens1,
                            recent_tokens: tokens1
                        },
                        {
                            tool_source: agent2,
                            model_id: model2,
                            display_name: name2,
                            brand_color: color2,
                            brand_icon: "psychology",
                            request_rate_rpm: 1.0,
                            token_rate_tpm: tokens2,
                            recent_tokens: tokens2
                        }
                    ]
                });
            }
        }
        function clearActivity(): void {
            if (typeof AiActivityService !== "undefined") {
                AiActivityService.applyActivity({
                    is_active: false,
                    intensity: 0.0,
                    request_rate: 0.0,
                    token_rate: 0.0,
                    recent_tokens: 0.0
                });
            }
        }
    }

    // Embedded DSH web UI (dsh/DshWebWindow.qml). open() adopts a running server
    // or starts one, then shows the view.
    IpcHandler {
        target: "dshweb"
        function toggle(): void { DshWebService.toggle(); }
        function open(): void { DshWebService.open(); }
        function close(): void { DshWebService.close(); }
        function stopServer(): void { DshWebService.stopServer(); }
    }

    IpcHandler {
        target: "assistant"
        function toggle(): void { Config.toggleAssistant(); }
        function open(): void { Config.openAssistant(); }
        function close(): void { Config.closeAssistant(); }
        function send(prompt: string): void {
            Config.openAssistant();
            AssistantService.sendMessage(prompt);
        }
        function sendWithImage(prompt: string, imagePath: string): void {
            Config.openAssistant();
            AssistantService.sendMessage(prompt, [imagePath]);
        }
        function openPicker(): void {
            Config.openAssistant();
            if (assistantWindow && assistantWindow.drawerItem) {
                assistantWindow.drawerItem.imagePickerVisible = true;
            }
        }
        function togglePicker(): void {
            Config.openAssistant();
            if (assistantWindow && assistantWindow.drawerItem) {
                assistantWindow.drawerItem.imagePickerVisible = !assistantWindow.drawerItem.imagePickerVisible;
            }
        }
        function toggleSessions(): void {
            Config.openAssistant();
            if (assistantWindow && assistantWindow.drawerItem) {
                assistantWindow.drawerItem.sessionsVisible = !assistantWindow.drawerItem.sessionsVisible;
            }
        }
        function selectSession(id: string): void {
            Config.openAssistant();
            AssistantService.loadSession(id);
        }
        function newChat(): void {
            Config.openAssistant();
            AssistantService.createNewSession();
        }
        function openFileDialog(): void {
            Config.openAssistant();
            if (assistantWindow && assistantWindow.drawerItem && assistantWindow.drawerItem.chatInputItem) {
                assistantWindow.drawerItem.chatInputItem.openNativeFileDialog();
            }
        }
        // Voice input is reachable over IPC, but no key is bound to it in v1:
        // global push-to-talk would need a hotkey contract and the repo has
        // already had shortcut conflicts once. The action exists so binding one
        // later is a config change, not a refactor.
        function toggleVoice(): void {
            Config.openAssistant();
            // Mirrors the on-screen button: toggle when recording, open the
            // settings page that resolves the gap when not ready. Never a no-op.
            AssistantService.toggleVoiceInput();
        }
        function dismissVoiceNotice(): void {
            AssistantService.dismissVoiceSetupNotice();
        }
        function startVoice(): void {
            Config.openAssistant();
            AssistantService.startVoiceInput();
        }
        function stopVoice(): void {
            AssistantService.stopVoiceInput();
        }
        function cancelVoice(): void {
            AssistantService.cancelVoiceInput();
        }
        function dismissCrashes(): void {
            AssistantService.dismissAllCrashes();
        }
    }

    IpcHandler {
        target: "overview"
        function toggle(): void { Config.toggleOverview(); }
        function open(): void { Config.openOverview(); }
        function close(): void { Config.closeOverview(); }
        function search(query: string): void {
            Config.openOverview();
            const surface = featureHost.itemFor("org.astralplasma.overview");
            if (surface) surface.queryText = query;
        }
    }

    IpcHandler {
        target: "theme"
        function setMode(mode: string): void {
            if (mode === "light") {
                Config.setDarkMode(false);
            } else if (mode === "dark") {
                Config.setDarkMode(true);
            }
        }
        function toggle(): void {
            Config.setDarkMode(!Config.isDarkMode);
        }
        function setPreset(preset: string): void {
            Config.setThemePreset(preset);
        }
        function setArchetype(archetype: string): void {
            Config.setThemeArchetype(archetype);
        }
    }

    IpcHandler {
        target: "popout"
        function toggle(mode: string, targetY: real): void {
            if (Config.bottomPopoutVisible) {
                Config.closeBottomPopout();
            } else {
                Config.openBottomPopout(mode || "default", targetY);
            }
        }
        function open(mode: string, targetY: real): void { Config.openBottomPopout(mode || "default", targetY); }
        function keep(): void { Config.keepBottomPopout(); }
        function close(): void { Config.closeBottomPopout(); }
        function showTray(idOrService: string, customY: real): void {
            const trayItems = WindowService.tray || [];
            let item = null;
            for (let i = 0; i < trayItems.length; i++) {
                let t = trayItems[i];
                if (t && ((t.id && t.id.toLowerCase().indexOf(idOrService.toLowerCase()) !== -1) || (t.service && t.service.toLowerCase().indexOf(idOrService.toLowerCase()) !== -1))) {
                    item = t;
                    break;
                }
            }
            if (item) {
                WindowService.loadTrayMenu(item);
                const y = (customY !== undefined && customY > 0) ? customY : 650;
                Config.openBottomPopout("tray", y);
            }
        }
        function openTraySubmenu(indexOrTitle: string): void {
            Config.openTraySubmenu(indexOrTitle);
        }
        function popTraySubmenu(): void {
            Config.popTraySubmenu();
        }
        function previewApp(index: int, customY: real): void {
            const wins = WindowService.windows || [];
            if (wins.length > index) {
                const w = wins[index];
                const matchingWins = [];
                for (let i = 0; i < wins.length; i++) {
                    if (wins[i].appId === w.appId || (w.appName && wins[i].appName === w.appName)) {
                        matchingWins.push(wins[i]);
                    }
                }
                const appObj = {
                    id: w.id,
                    appId: w.appId,
                    appName: w.appName,
                    iconName: w.iconName,
                    materialIcon: w.materialIcon,
                    desktopFile: w.desktopFile,
                    title: w.title,
                    isActive: w.isActive,
                    isRunning: true,
                    isPinned: false,
                    windows: matchingWins,
                    windowCount: matchingWins.length
                };
                WindowService.loadAppPreview(appObj);
                const y = (customY !== undefined && customY > 0) ? customY : 650;
                Config.openBottomPopout("app", y);
            }
        }
    }

    IpcHandler {
        target: "notification"
        function show(summary: string, body: string, icon: string, appName: string, image: string): void {
            NotificationService.show(summary, body, icon, appName, image);
        }
        function post(summary: string, body: string): void {
            NotificationService.show(summary, body, "info", "Astral", "");
        }
        function dismiss(): void {
            NotificationService.dismiss();
        }
    }

    IpcHandler {
        target: "rightedge"
        function toggle(): void {
            if (Config.rightEdgeControlVisible) {
                Config.closeRightEdgeControl();
            } else {
                Config.openRightEdgeControl();
            }
        }
        function open(): void { Config.openRightEdgeControl(); }
        function close(): void { Config.closeRightEdgeControl(); }
    }

    IpcHandler {
        target: "volumeosd"
        function trigger(): void { Config.triggerVolumeOsd(); }
    }

    IpcHandler {
        target: "app"
        function launch(target: string): void {
            WindowService.launchApp(target);
        }
    }

    IpcHandler {
        target: "power"
        function logout(): void { PowerService.requestLogout(); }
        function reboot(): void { PowerService.requestReboot(); }
        function shutdown(): void { PowerService.requestPoweroff(); }
        function confirm(): void { PowerService.confirmAction(); }
        function cancel(): void { PowerService.cancelAction(); }
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void {
            if (Config.commandLauncherVisible) {
                commandLauncher.closeLauncher();
            } else {
                commandLauncher.openLauncher("apps");
            }
        }
        function open(mode: string): void { commandLauncher.openLauncher(mode); }
        function search(query: string): void { commandLauncher.search(query); }
        function close(): void { commandLauncher.closeLauncher(); }
        function next(): void { commandLauncher.selectNext(); }
        function prev(): void { commandLauncher.selectPrevious(); }
        function pageDown(): void { commandLauncher.selectPageDown(6); }
        function pageUp(): void { commandLauncher.selectPageUp(6); }
        function select(idx: int): void { commandLauncher.selectIndex(idx); }
    }

    IpcHandler {
        target: "wallpaper"
        function set(path: string): void { WallpaperEngine.setWallpaper(path); }
        function preview(path: string): void { WallpaperEngine.preview(path); }
        function stopPreview(): void { WallpaperEngine.stopPreview(); }
        function reload(): void { WallpaperEngine.reloadWallpapers(); }
    }

    // Unified Desktop Shell (Flush Fused Left Dock + Top Bar with Corner Fillet)
    Variants {
        model: Quickshell.screens

        Scope {
            id: screenScope
            required property ShellScreen modelData

            // Dynamic & Static Background Wallpaper Layer
            WallpaperLayer {
                targetScreen: screenScope.modelData
            }

            // Dedicated 1px invisible Exclusion Zones for KWin window tiling
            ExclusionZones {
                screen: screenScope.modelData
            }

            // The Unified Shell Visual Surface
            UnifiedShell {
                targetScreen: screenScope.modelData
                appHost: featureHost
            }

            // The AI activity matrix border: its own small surface so its 30 fps
            // animation never damages the full-screen glass shell beneath it.
            AiActivityBorderWindow {
                targetScreen: screenScope.modelData
            }
        }
    }

    // Bottom Command Launcher & Wallpaper Carousel Modal
    LauncherApp {
        id: commandLauncher
        design: themePort
        appHost: featureHost
        targetScreen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    }


    // Migrated app components, declared here so they resolve imports in the shell's
    // context (one kernel registration, one palette).
    Component {
        id: workspacesApp
        WorkspacesApp { design: themePort }
    }
    Component {
        id: mediaApp
        MediaApp { design: themePort }
    }
    Component {
        id: performanceApp
        PerformanceApp { design: themePort }
    }
    Component {
        id: aiApp
        AiApp { design: themePort }
    }
    Component {
        id: downloadsApp
        DownloadsApp { design: themePort }
    }
    Component {
        id: skillsApp
        SkillsApp { design: themePort }
    }

    // Settings GUI Window
    SettingsWindow {
        id: settingsWindow
        targetScreen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
        // Which app owns which surface, from the registry — the settings rail hides a page whose
        // app is disabled (spec C.35).
        integrations: AppStates.integrations
    }

    // Update curtain: the short surface shown while an update restarts the
    // shell, so the desktop never looks like it merely vanished.
    UpdateCurtain {
        id: updateCurtain
        targetScreen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    }

    // Seed the assistant's shared context before its window (and components) are
    // created. A Binding installs at creation, unlike a property initializer that
    // runs after the child list.
    Binding {
        target: AssistantContext
        property: "design"
        value: ({ theme: Theme, colors: Colors })
    }

    // AI Assistant Copilot Window
    AssistantWindow {
        design: themePort
        assistant: AssistantPort
        shellState: shellState
        intents: intents
        id: assistantWindow
        targetScreen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    }

    // Dedicated download manager Window (real toplevel, opened from the drawer)
    DownloadsWindow {
        appComponent: downloadsApp
        id: downloadsWindow
        targetScreen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    }

    // Embedded DSH web UI. Lazy: the window (and its WebEngineView) is only
    // instantiated when the hosting Quickshell actually has WebEngine, so stock
    // Quickshell never constructs the type that would abort it.
    LazyLoader {
        id: dshWebLoader
        active: typeof DshWebService !== "undefined"
            && DshWebService.mode === "embedded"
            && DshWebService.webEngineSupported
        source: "dsh/DshWebWindow.qml"
    }

    Component.onCompleted: {
        NotificationPort.dispatcher = function (name, args) {
            const fn = NotificationService[name];
            return typeof fn === "function" ? fn.apply(NotificationService, args) : undefined;
        };
        ClipboardPort.dispatcher = function (name, args) {
            const fn = ClipboardService[name];
            return typeof fn === "function" ? fn.apply(ClipboardService, args) : undefined;
        };
        DesktopPort.dispatcher = function (name, args) {
            const fn = DesktopSessionFacade[name];
            return typeof fn === "function" ? fn.apply(DesktopSessionFacade, args) : undefined;
        };
        ClockPort.clockDateImpl = function (base) { return ClockZoneService.clockDate(base); };
        ClockPort.ensureZonesLoadedImpl = function () { ClockZoneService.ensureZonesLoaded(); return true; };
        ClockPort.ensureSystemZoneImpl = function () { ClockZoneService.ensureSystemZone(); return true; };
        ClockPort.refreshSystemZoneImpl = function () { ClockZoneService.refreshSystemZone(); return true; };
        ClockPort.refreshImpl = function () { ClockZoneService.refresh(); return true; };
        ClockPort.subtitleImpl = function (zone) { return ClockZoneService.subtitle(zone); };
        ClockPort.matchesImpl = function (list, query) { return ClockZoneService.matches(list, query); };
        ClockPort.openSystemTimeSettingsImpl = function () { ClockZoneService.openSystemTimeSettings(); return true; };
        ClockPort.addZoneImpl = function (id) { ClockZoneService.addZone(id); return true; };
        ClockPort.removeZoneImpl = function (id) { ClockZoneService.removeZone(id); return true; };
        ClockPort.pageOpenImpl = function (open) { ClockZoneService.pageOpen = open; };
        NetworkPort.toggleWifiImpl = function () { NetworkService.toggleWifi(); return true; };
        NetworkPort.connectToNetworkImpl = function (ssid) { NetworkService.connectToNetwork(ssid); return true; };
        NetworkPort.rescanImpl = function () { NetworkService.rescan(); return true; };
        NetworkPort.wifiIconImpl = function () { return NetworkService.getIcon(); };
        NetworkPort.toggleBluetoothImpl = function () { BluetoothService.togglePower(); return true; };
        NetworkPort.connectDeviceImpl = function (mac) { BluetoothService.connectDevice(mac); return true; };
        NetworkPort.disconnectDeviceImpl = function (mac) { BluetoothService.disconnectDevice(mac); return true; };
        NetworkPort.bluetoothIconImpl = function () { return BluetoothService.getIcon(); };
        NetworkPort.refreshBluetoothImpl = function () { BluetoothService.refresh(); return true; };
        AudioPort.setVolumeImpl = function (v) { PipewireAudio.setVolume(v); return true; };
        AudioPort.toggleMuteImpl = function () { PipewireAudio.toggleMute(); return true; };
        AudioPort.getVolumeIconImpl = function () { return PipewireAudio.getVolumeIcon(); };
        AudioPort.getHeatmapColorImpl = function (v, a) { return AudioVisualizer.getHeatmapColor(v, a); };
        AssistantPort.dispatcher = function (name, args) {
            const fn = AssistantService[name];
            if (typeof fn !== "function") return undefined;
            return fn.apply(AssistantService, args);
        };
        AiPort.formatTokenCountImpl = function (n) { return AiTokenService.formatTokenCount(n); };
        AiPort.formatCountdownImpl = function (s) { return AiTokenService.formatCountdown(s); };
        AiPort.refreshSkillStatusImpl = function () { AiTokenService.refreshSkillStatus(); return true; };
        AiPort.installSkillImpl = function (name) { AiTokenService.installSkill(name); return true; };
        AiPort.uninstallSkillImpl = function (name) { AiTokenService.uninstallSkill(name); return true; };
        AiPort.launchAgentImpl = function (prompt) { AiTokenService.launchAgent(prompt); return true; };
        AiPort.refreshImpl = function (force) { AiTokenService.refresh(force); return true; };
        AiPort.switchAccountImpl = function (provider, target) { AiTokenService.switchAccount(provider, target); return true; };
        AiPort.switchGeminiAccountImpl = function (target) { AiTokenService.switchGeminiAccount(target); return true; };
        AiPort.cancelLoginImpl = function () { AiTokenService.cancelLogin(); return true; };
        AiPort.loginGeminiImpl = function (emailHint) { AiTokenService.loginGemini(emailHint); return true; };
        AiPort.removeAccountImpl = function (provider, idOrEmail) { AiTokenService.removeAccount(provider, idOrEmail); return true; };
        AiPort.addAccountImpl = function (provider, credential, label) { AiTokenService.addAccount(provider, credential, label); return true; };
        DownloadPort.installEngineImpl = function () { DownloadService.installEngine(); return true; };
        DownloadPort.applyEngineSettingsImpl = function () { DownloadService.applyEngineSettings(); return true; };
        DownloadPort.setPartsImpl = function (gid, parts) { DownloadService.setParts(gid, parts); return true; };
        DownloadPort.addUrlsImpl = function (text, opts) { DownloadService.addUrls(text, opts); return true; };
        DownloadPort.pauseImpl = function (gid) { DownloadService.pause(gid); return true; };
        DownloadPort.resumeImpl = function (gid) { DownloadService.resume(gid); return true; };
        DownloadPort.cancelImpl = function (gid, deletePartial) { DownloadService.cancel(gid, deletePartial); return true; };
        DownloadPort.removeResultImpl = function (gid) { DownloadService.removeResult(gid); return true; };
        DownloadPort.retryImpl = function (gid) { DownloadService.retry(gid); return true; };
        DownloadPort.purgeImpl = function () { DownloadService.purge(); return true; };
        DownloadPort.expandPathImpl = function (p) { return DownloadService.expandPath(p); };
        DownloadPort.openFileImpl = function (dir, name) { DownloadService.openFile(dir, name); return true; };
        DownloadPort.openFolderImpl = function (dir) { DownloadService.openFolder(dir); return true; };
        DownloadPort.copyToClipboardImpl = function (text) { DownloadService.copyToClipboard(text); return true; };
        DownloadPort.formatBytesImpl = function (bytes) { return DownloadService.formatBytes(bytes); };
        DownloadPort.formatSpeedImpl = function (bps) { return DownloadService.formatSpeed(bps); };
        DownloadPort.formatEtaImpl = function () { return DownloadService.formatEta(); };
        MetricsPort.getGpuHistoryImpl = function (index) { return SystemService.getGpuHistory(index); };
        MetricsPort.gpuHistoryImpl = function (index) { return SystemService.getGpuHistory(index); };
        MetricsPort.formatBytesImpl = function (bytes) { return SystemService.formatBytes(bytes); };
        MetricsPort.registerClientImpl = function (client, active) { SystemService.registerClient(client, active); return true; };
        MetricsPort.unregisterClientImpl = function (client) { SystemService.unregisterClient(client); return true; };
        MetricsPort.openSystemMonitorImpl = function () { SystemService.openSystemMonitor(); return true; };
        MetricsPort.selectGpuImpl = function (index) { SystemService.selectedGpuIndex = index; return true; };
        MetricsPort.selectedGpuIndexImpl = function (index) { SystemService.selectedGpuIndex = index; };
        MediaPort.toggleImpl = function () { MprisMedia.togglePlay(); return true; };
        MediaPort.nextImpl = function () { MprisMedia.next(); return true; };
        MediaPort.previousImpl = function () { MprisMedia.previous(); return true; };
        MediaPort.seekImpl = function (fraction) { MprisMedia.seekTo(fraction); return true; };
        MediaPort.cyclePlayerImpl = function () { MprisMedia.cyclePlayer(); return true; };
        MediaPort.cycleLoopImpl = function () { MprisMedia.cycleLoop(); return true; };
        MediaPort.toggleShuffleImpl = function () { MprisMedia.toggleShuffle(); return true; };
        MediaPort.selectPlayerImpl = function (id) {
            const list = MprisMedia.players || [];
            for (let index = 0; index < list.length; index++) {
                if ((list[index].busName || "") === id) {
                    MprisMedia.selectPlayer(list[index]);
                    return true;
                }
            }
            return false;
        };
        WindowPort.canonicalAppIdImpl = function (rawId) { return WindowService.canonicalAppId(rawId); };
        WindowPort.activateWindowImpl = function (id) { WindowService.activateWindow(id); };
        WindowPort.activateWindowByTitleImpl = function (title) { WindowService.activateWindowByTitle(title); };
        WindowPort.closeWindowImpl = function (id) { WindowService.closeWindow(id); };
        WindowPort.launchAppImpl = function (target, meta) { WindowService.launchApp(target, meta); };
        WindowPort.openSystemMonitorImpl = function () { WindowService.openSystemMonitor(); };
        WindowPort.activateTrayImpl = function (service, path, x, y) { WindowService.activateTray(service, path, x, y); };
        WindowPort.contextMenuTrayImpl = function (service, path, x, y) { WindowService.contextMenuTray(service, path, x, y); };
        WindowPort.loadTrayMenuImpl = function (item) { WindowService.loadTrayMenu(item); };
        WindowPort.fetchTrayMenuImpl = function (service, menuPath, cb) { WindowService.fetchTrayMenu(service, menuPath, cb); };
        WindowPort.triggerTrayMenuItemImpl = function (service, menuPath, itemId, label, trayItem) { WindowService.triggerTrayMenuItem(service, menuPath, itemId, label, trayItem); };
        WindowPort.loadAppPreviewImpl = function (app) { WindowService.loadAppPreview(app); };
        WindowPort.launchTerminalImpl = function (cmd) { WindowService.launchTerminal(cmd); };
        WindowPort.loadWindowPreviewImpl = function (win) { WindowService.loadWindowPreview(win); };
        WindowPort.refreshAppPreviewImpl = function (app) { WindowService.refreshAppPreview(app); };

        AppStates.adopt(bundledApps.entries);
        // One boolean for a singleton: the app is on *and* it declares this dock location.
        AiTokenService.appEnabled = bundledApps.isEnabled("org.astralplasma.ai")
            && AppStates.integrationEnabled("dockItem", "ai");
        // Intent handlers live here, next to the rest of the shell's startup wiring:
        // one completion block, so nothing about startup is split across objects.
        intents.register("overview.close", function () {
            Config.closeOverview();
            return intents.applied();
        });
        intents.register("overview.toggle", function () {
            Config.toggleOverview();
            return intents.applied();
        });
        intents.register("media.visualizerStyle", function (args) {
            const style = (args && args.style) ? String(args.style) : "";
            if (style !== "radial" && style !== "speaker") {
                return intents.invalid("media.visualizerStyle needs style=radial|speaker");
            }
            Config.setMediaVisualizerStyle(style);
            return intents.applied();
        });
        intents.register("performance.device", function (args) {
            const device = (args && args.device) ? String(args.device) : "";
            if (device !== "cpu" && device !== "memory" && device !== "gpu" && device !== "battery") {
                return intents.invalid("performance.device needs cpu|memory|gpu|battery");
            }
            Config.perfSelectedDevice = device;
            return intents.applied();
        });
        intents.register("dashboard.close", function () {
            Config.dashboardVisible = false;
            return intents.applied();
        });
        intents.register("downloads.segment", function (args) {
            const segment = (args && args.segment) ? String(args.segment) : "";
            if (segment.length === 0) {
                return intents.invalid("downloads.segment needs a segment");
            }
            Config.activeDownloadsSegment = segment;
            return intents.applied();
        });
        intents.register("downloads.dir", function (args) {
            Config.setDownloadsDir(String((args && args.value) || ""));
            return intents.applied();
        });
        intents.register("downloads.maxConcurrent", function (args) {
            Config.setDownloadsMaxConcurrent(Number((args && args.value) || 0));
            return intents.applied();
        });
        intents.register("downloads.speedLimit", function (args) {
            Config.setDownloadsSpeedLimit(Number((args && args.value) || 0));
            return intents.applied();
        });
        intents.register("downloads.split", function (args) {
            Config.setDownloadsSplit(!!(args && args.value));
            return intents.applied();
        });
        intents.register("downloads.borderEffect", function (args) {
            Config.setDownloadsBorderEffect(!!(args && args.value));
            return intents.applied();
        });
        intents.register("downloads.window", function () {
            Config.openDownloadsWindow();
            return intents.applied();
        });
        intents.register("theme.mode", function (args) {
            if (!args || typeof args.dark !== "boolean") {
                return intents.invalid("theme.mode needs dark=true|false");
            }
            Config.setDarkMode(args.dark);
            return intents.applied();
        });
        intents.register("theme.preset", function (args) {
            const preset = (args && args.preset) ? String(args.preset) : "";
            if (preset.length === 0) {
                return intents.invalid("theme.preset needs a preset");
            }
            Config.setThemePreset(preset);
            return intents.applied();
        });
        intents.register("launcher.mode", function (args) {
            Config.commandLauncherMode = (args && args.mode) ? String(args.mode) : "apps";
            return intents.applied();
        });
        intents.register("settings.open", function (args) {
            const page = (args && args.page) ? String(args.page) : "";
            const section = (args && args.section) ? String(args.section) : "";
            Config.openSettings(page, section);
            return intents.applied();
        });
        intents.register("assistant.close", function () {
            Config.closeAssistant();
            return intents.applied();
        });
        intents.register("assistant.minimize", function () {
            Config.minimizeAssistant();
            return intents.applied();
        });
        intents.register("assistant.sessions", function (args) {
            Config.assistantSessionsVisible = !!(args && args.visible);
            return intents.applied();
        });
        intents.register("ai.privacyMode", function (args) {
            if (!args || typeof args.enabled !== "boolean") {
                return intents.invalid("ai.privacyMode needs enabled=true|false");
            }
            Config.setAiPrivacyMode(args.enabled);
            return intents.applied();
        });
        intents.register("dashboard.show", function (args) {
            const tab = (args && args.tab) ? String(args.tab) : "";
            if (tab.length === 0) {
                return intents.invalid("dashboard.show needs a tab");
            }
            Config.activeDashboardTab = tab;
            Config.dashboardVisible = true;
            return intents.applied();
        });
        intents.register("launcher.show", function (args) {
            const mode = (args && args.mode) ? String(args.mode) : "apps";
            Config.commandLauncherMode = mode;
            Config.commandLauncherVisible = true;
            // One modal at a time, exactly as the launcher used to arrange it.
            Config.overviewVisible = false;
            Config.dashboardVisible = false;
            return intents.applied();
        });
        intents.register("launcher.close", function () {
            Config.closeCommandLauncher();
            return intents.applied();
        });
        intents.register("launcher.open", function (args) {
            const panel = (args && args.panel) ? String(args.panel) : "";
            if (panel.length === 0) {
                return intents.invalid("launcher.open needs a panel");
            }
            Config.openCommandLauncher(panel, (args && args.arg) ? String(args.arg) : "");
            return intents.applied();
        });
        intents.register("shell.exit", function () {
            Config.exitShell();
            return intents.applied();
        });

        // Singletons load lazily: touch the exporter so palette broadcasting
        // (colors.toml / current-palette.json / agent-theme.env) really runs.
        ThemeExportService.scheduleExport();
        if (Log.debugEnabled("shell")) {
            Log.debug("shell", "onCompleted, disablePlasmaPanels: " + Config.disablePlasmaPanels
                + ", daemonBin: " + Config.daemonBin + ", pid: " + Quickshell.processId);
        }
        if (Config.disablePlasmaPanels && DesktopSessionFacade.profile === "kde") {
            const target = (typeof Config.disablePlasmaPanels === "string") ? Config.disablePlasmaPanels : "all";
            Quickshell.execDetached([Config.daemonBin, "plasma", "disable", target]);
        }
        // Closing the shell hands the global shortcuts back to Plasma - the
        // daemon's teardown restores them, and Plasma panels too - so every
        // start has to claim them again. The daemon's watcher binds them as
        // well; this call makes the claim independent of when that watcher
        // comes up, and it is a no-op when the shortcuts are already bound.
        if (DesktopSessionFacade.profile === "kde") {
            Quickshell.execDetached([Config.daemonBin, "shortcuts", "bind", "meta-space"]);
        }
    }

    Component.onDestruction: {
        if (Log.debugEnabled("shell")) {
            Log.debug("shell", "onDestruction, autoRestorePlasmaOnExit: " + Config.autoRestorePlasmaOnExit);
        }
        // No restore here: onDestruction also runs for a *reload*, which is not
        // the user quitting. The daemon's watchdog supervises this process and
        // hands the desktop back when it actually disappears, honouring
        // `plasma.autoRestoreOnExit`.
    }
}
