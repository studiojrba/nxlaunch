import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, InputRouterDelegate {
    private var window: LauncherWindow!
    var launcherView: LauncherView!
    var settingsView: SettingsView!
    var gameOptionsView: GameOptionsView!
    var onboardingView: OnboardingView!
    var folderPickerView: FolderPickerView!
    var profileModalView: ProfileModalView!
    var profileStartupView: ProfileStartupView!
    var savesModalView: GameSavesModalView!
    var artworkEditorView: GameArtworkEditorView!
    var screensaverView: ScreensaverView!
    private var artworkPresenter: ArtworkEditorPresenter?

    private var config = LauncherConfig.loadOrCreate()
    private let libraryStore = LibraryStore()
    private let profileStore = ProfileStore()
    private let controller = ControllerInput()
    private var wasCustomBackupFolderReachable = true
    private let returnHotKey = GlobalReturnHotKey()
    private let gamesAppInterceptor = GamesAppInterceptor()
    private let launchCoordinator = GameLaunchCoordinator()
    private let displayAndAudio = DisplayAndAudioCoordinator()
    private let scanCoordinator = LibraryScanCoordinator()
    private let idleCoordinator = IdleScreensaverCoordinator()
    private let midGameSession = MidGameSessionCoordinator()
    private let windowPresentation = WindowPresentationCoordinator()
    private let overlayPresentation = OverlayPresentationCoordinator()
    private var inputRouter: InputRouter!

    var isQuitPromptOpen: Bool {
        overlayPresentation.isQuitPromptOpen
    }

    var isSettingsOpen: Bool {
        overlayPresentation.isSettingsOpen
    }

    var isGameOptionsOpen: Bool {
        overlayPresentation.isGameOptionsOpen
    }

    var isOnboardingOpen: Bool {
        overlayPresentation.isOnboardingOpen
    }

    var isFolderPickerOpen: Bool {
        overlayPresentation.isFolderPickerOpen
    }

    var isProfileOpen: Bool {
        overlayPresentation.isProfileOpen
    }

    var isSavesOpen: Bool {
        overlayPresentation.isSavesOpen
    }

    var isArtworkOpen: Bool {
        artworkPresenter?.isOpen ?? false
    }

    func closeArtwork() {
        artworkPresenter?.close()
    }

    private(set) var isStartupProfileOpen = false
    private var hasShownStartupProfilePicker = false

    private var returnToSettingsAfterScreensaver = false
    private var hasRevealedLauncherUI = false
    private var saveStateTask: Task<Void, Never>?

    var isLaunchActive: Bool {
        launchCoordinator.isLaunchPending || launchCoordinator.isLaunchingProcess
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyConfigSideEffects()
        setupMenu()
        setupWindow()
        bindCoordinators()
        setupDisplayAndAudio()
        controller.start()
        if libraryStore.state.hasCompletedOnboarding {
            rescanGames(playFeedback: false)
        } else {
            setOnboardingOpen(true)
        }
        idleCoordinator.updateSleepAssertion(keepScreenAwake: config.keepScreenAwake)

        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(
            self, selector: #selector(activeSpaceDidChange(_:)),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        wsCenter.addObserver(
            self, selector: #selector(otherAppDidActivate(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        wsCenter.addObserver(
            self, selector: #selector(volumeMountDidChange(_:)),
            name: NSWorkspace.didMountNotification, object: nil
        )
        wsCenter.addObserver(
            self, selector: #selector(volumeMountDidChange(_:)),
            name: NSWorkspace.didUnmountNotification, object: nil
        )
        wasCustomBackupFolderReachable = GameSaveService.isCustomBackupFolderReachable(config.saveBackupDir)
    }

    @objc private func volumeMountDidChange(_ notification: Notification) {
        let isMount = notification.name == NSWorkspace.didMountNotification
        let volumeURL = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
        let rawName = volumeURL?.lastPathComponent ?? ""
        let volumeName = rawName.isEmpty ? "External drive" : rawName
        if isMount {
            launcherView.showToast("\(volumeName) mounted", symbol: "externaldrive.fill.badge.checkmark", style: .info)
        } else {
            launcherView.showToast("\(volumeName) unmounted", symbol: "externaldrive.badge.xmark", style: .info)
        }
        checkBackupFolderReachabilityTransition()
        rescanGames(playFeedback: false)
    }

    private func checkBackupFolderReachabilityTransition() {
        guard let dir = config.saveBackupDir, !dir.isEmpty else {
            wasCustomBackupFolderReachable = true
            return
        }
        let reachable = GameSaveService.isCustomBackupFolderReachable(dir)
        if reachable != wasCustomBackupFolderReachable {
            wasCustomBackupFolderReachable = reachable
            if reachable {
                launcherView.showToast(
                    "Backup folder reconnected",
                    symbol: "externaldrive.connected.to.line.below.fill",
                    style: .success,
                    duration: 3.0
                )
            } else {
                launcherView.showToast(
                    "Backup folder disconnected",
                    symbol: "externaldrive.trianglebadge.exclamationmark",
                    style: .error,
                    duration: 3.4
                )
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard launchCoordinator.isGameRunning else { return .terminateNow }
        Task { @MainActor [weak self] in
            await self?.launchCoordinator.terminateActiveGame()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        CursorActivity.markMouseActive()
        saveStateTask?.cancel()
        returnHotKey.unregister()
        gamesAppInterceptor.setEnabled(false)
        launchCoordinator.unpauseActiveGame()
        launchCoordinator.cancelPendingTask()
        idleCoordinator.stopAll()
        screensaverView?.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        displayAndAudio.stopAndCleanup(
            restoreDisplayOnQuit: config.restoreDisplayOnQuit,
            isConfirmationActive: settingsView.isConfirmationActive
        )
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationDidResignActive(_ notification: Notification) {
        CursorActivity.markMouseActive()
        if launchCoordinator.isGameRunning {
            controller.setBackgroundChordOnly(true)
            launcherView.releaseIconCaches()
        } else {
            controller.pause()
        }
        launcherView.pauseClock()
        idleCoordinator.pauseIdleTimer()
        returnToSettingsAfterScreensaver = false
        dismissScreensaver()
        window.level = .normal
        NSApp.presentationOptions = []
        idleCoordinator.updateSleepAssertion(keepScreenAwake: false)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if launchCoordinator.isGameRunning, !midGameSession.isReturnedMidGame {
            launchCoordinator.gameLauncher.refocusActiveGame()
            return
        }
        if launchCoordinator.isLaunchPending {
            return
        }
        applyLauncherPresentation()
        launcherView.reloadIconCaches()
        launcherView.resumeClock()
        launcherView.setLaunchingGame(nil)
        launcherView.setStatusMessage(nil)
        launcherView.updateControllerStatus(
            controller.currentStatus(), sortMode: libraryStore.state.sortMode, gridLayout: libraryStore.state.gridLayout
        )
        controller.setBackgroundChordOnly(false)
        controller.resume()
        if launchCoordinator.isGameRunning, midGameSession.isReturnedMidGame, config.pauseGameInBackground {
            launchCoordinator.pauseActiveGame()
        }
        launcherView.setActiveGameBar(
            midGameSession.isReturnedMidGame ? launchCoordinator.activeGame : nil,
            isPaused: launchCoordinator.isGamePaused
        )
        idleCoordinator.recordUserActivity()
        idleCoordinator.startIdleTimer(timeoutSeconds: config.screensaverTimeout.seconds)
        idleCoordinator.updateSleepAssertion(keepScreenAwake: config.keepScreenAwake)
    }

    private func setupMenu() {
        AppWindowBuilder.setupMenu(target: self, settingsAction: #selector(openSettingsMenuAction))
    }

    private func setupWindow() {
        let views = AppWindowBuilder.buildWindowAndViews(
            config: config,
            windowPresentation: windowPresentation,
            idleCoordinator: idleCoordinator,
            hooks: AppWindowBuilder.Hooks(
                canStartIdleScreensaver: { [weak self] in
                    guard let self else { return false }
                    return !screensaverView.isActive && !launchCoordinator.isGameRunning &&
                        !isLaunchActive && !isSettingsOpen && !isGameOptionsOpen &&
                        !isOnboardingOpen && !isFolderPickerOpen && !isProfileOpen && !isStartupProfileOpen &&
                        !isQuitPromptOpen && !isArtworkOpen && !launcherView.isModalOpen
                },
                onIdleTimeout: { [weak self] in self?.presentScreensaver() },
                onDismissScreensaver: { [weak self] in self?.dismissScreensaver() },
                onLaunchFromScreensaver: { [weak self] game in
                    guard let self else { return }
                    returnToSettingsAfterScreensaver = false
                    idleCoordinator.recordUserActivity()
                    launcherView.selectGame(game)
                    launch(game, fullscreenDirect: true, fromScreensaver: true)
                }
            )
        )
        window = views.window
        launcherView = views.launcherView
        settingsView = views.settingsView
        gameOptionsView = views.gameOptionsView
        onboardingView = views.onboardingView
        folderPickerView = views.folderPickerView
        profileModalView = views.profileModalView
        profileStartupView = views.profileStartupView
        savesModalView = views.savesModalView
        artworkEditorView = views.artworkEditorView
        screensaverView = views.screensaverView
        artworkPresenter = ArtworkEditorPresenter(
            editorView: views.artworkEditorView,
            gameOptionsView: views.gameOptionsView,
            launcherView: views.launcherView,
            controllerStatus: { [controller] in controller.currentStatus() },
            isGameOptionsOpen: { [weak self] in self?.isGameOptionsOpen ?? false }
        )
        profileStartupView.onSelectProfile = { [weak self] profile in
            self?.finishStartupProfileSelection(profile)
        }
        profileStartupView.onAddProfile = { [weak self] in
            self?.setProfileOpen(true, createNew: true)
        }
        profileStartupView.onQuit = {
            NSApp.terminate(nil)
        }
        profileModalView.setGamesProvider { [weak self] in
            self?.libraryStore.allGames ?? []
        }
        profileModalView.onCreatedFromStartup = { [weak self] profile in
            self?.finishStartupProfileSelection(profile)
        }
        profileModalView.onDeletedActiveProfile = { [weak self] _ in
            guard let self else { return }
            isStartupProfileOpen = true
            launcherView.setStartupProfileVisible(true)
            profileStartupView.present(
                store: profileStore,
                controllerStatus: controller.currentStatus(),
                games: libraryStore.allGames
            )
            SoundFX.play(.open)
        }
        launcherView.setActiveProfile(profileStore.activeProfile)
        if config.showStartupProfilePicker, libraryStore.state.hasCompletedOnboarding,
           profileStore.profiles.count > 1
        {
            launcherView.setStartupProfileVisible(true)
        }
        if config.savedDisplayPreferences.isEmpty {
            revealLauncherUI()
        }
    }

    private func revealLauncherUI() {
        guard !hasRevealedLauncherUI else { return }
        hasRevealedLauncherUI = true
        launcherView.layoutSubtreeIfNeeded()
        if config.showStartupProfilePicker, !hasShownStartupProfilePicker, !isOnboardingOpen,
           profileStore.profiles.count > 1
        {
            hasShownStartupProfilePicker = true
            isStartupProfileOpen = true
            launcherView.setStartupProfileVisible(true)
            profileStartupView.present(
                store: profileStore,
                controllerStatus: controller.currentStatus(),
                games: libraryStore.allGames
            )
            launcherView.alphaValue = 1
            SoundFX.play(.open)
            return
        }
        SoundFX.play(.reward)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            launcherView.animator().alphaValue = 1
        }
    }

    private var effectiveConfig: LauncherConfig {
        config.applying(profileStore.activeProfile.appearance)
    }

    private func finishStartupProfileSelection(_ profile: PlayerProfile) {
        profileStore.setActiveSlot(profile.slot)
        let activeProfile = profileStore.activeProfile
        let state = libraryStore.state
        launcherView.setActiveProfile(activeProfile)
        applyConfigSideEffects()
        launcherView.updateLastPlayed(
            state.lastPlayed(for: activeProfile),
            playTime: state.playTimeSeconds(for: activeProfile),
            reorderShelf: true
        )
        launcherView.setGames(
            libraryStore.visibleGames(for: activeProfile),
            config: config,
            selectedKey: nil,
            sortMode: state.sortMode,
            gridLayout: state.gridLayout
        )
        launcherView.resetHomeToFirstSlot()
        profileStartupView.dismiss { [weak self] in
            self?.isStartupProfileOpen = false
            self?.launcherView.setStartupProfileVisible(false)
        }
    }

    private func setupDisplayAndAudio() {
        displayAndAudio.onToast = { [weak self] message, symbol, duration in
            self?.launcherView.showToast(message, symbol: symbol, style: .info, duration: duration)
        }
        displayAndAudio.onConfigUpdated = { [weak self] update in
            guard let self else { return }
            update(&config)
            config.save()
        }
        displayAndAudio.onStartupDisplayReady = { [weak self] in
            guard let self else { return }
            if config.fullscreen, NSApp.isActive {
                applyLauncherPresentation()
            }
            revealLauncherUI()
        }
        displayAndAudio.onDisplayReconfigured = { [weak self] in
            guard let self,
                  !(launchCoordinator.isGameRunning && !midGameSession.isReturnedMidGame),
                  !launchCoordinator.isLaunchPending
            else { return }
            if config.fullscreen, NSApp.isActive {
                applyLauncherPresentation()
            }
            settingsView.displayConfigurationDidChange()
        }
        displayAndAudio.configure(
            videoOptionsView: settingsView.videoOptionsView,
            settingsView: settingsView,
            screenProvider: { [weak self] in self?.window?.screen ?? NSScreen.main },
            initialConfig: config
        )
        settingsView.saveDataTabView.contextProvider = { [weak self] in
            guard let self else { return ([], [], false) }
            return (profileStore.profiles, libraryStore.allGames, isGameRunning)
        }
    }

    private func bindCoordinators() {
        inputRouter = AppCallbackBinder.bindAll(
            hooks: AppCallbackBinder.Hooks(
                appDelegate: self,
                window: { [weak self] in self?.window },
                launcherView: { [unowned self] in launcherView },
                settingsView: { [unowned self] in settingsView },
                gameOptionsView: { [unowned self] in gameOptionsView },
                onboardingView: { [unowned self] in onboardingView },
                folderPickerView: { [unowned self] in folderPickerView },
                profileModalView: { [unowned self] in profileModalView },
                savesModalView: { [unowned self] in savesModalView },
                config: { [unowned self] in config },
                setConfig: { [weak self] updated in self?.config = updated },
                libraryStore: libraryStore,
                activeProfileSlot: { [weak self] in self?.profileStore.activeSlot ?? 1 },
                activeProfile: { [weak self] in self?.profileStore.activeProfile ?? .defaultProfile() },
                profileForSlot: { [weak self] slot in self?.profileStore.profile(for: slot) },
                controller: controller,
                returnHotKey: returnHotKey,
                gamesAppInterceptor: gamesAppInterceptor,
                launchCoordinator: launchCoordinator,
                displayAndAudio: displayAndAudio,
                idleCoordinator: idleCoordinator,
                midGameSession: midGameSession,
                overlayPresentation: overlayPresentation,
                onApplyConfigSideEffects: { [weak self] in self?.applyConfigSideEffects() },
                onUpdateProfileAppearance: { [weak self] appearance in
                    guard let self else { return }
                    profileStore.updateAppearance(slot: profileStore.activeSlot, appearance: appearance)
                },
                onRescanGames: { [weak self] playFeedback, forceRefresh in
                    self?.rescanGames(playFeedback: playFeedback, forceMetadataRefresh: forceRefresh)
                },
                onToggleSortMode: { [weak self] in self?.toggleSortMode() },
                onToggleAllGames: { [weak self] in self?.toggleAllGames() },
                onLaunchSelected: { [weak self] fullscreenDirect in
                    self?.launchSelected(fullscreenDirect: fullscreenDirect)
                },
                onLaunchGame: { [weak self] game, fullscreenDirect in
                    self?.launch(game, fullscreenDirect: fullscreenDirect)
                },
                onCancelActiveLaunch: { [weak self] in self?.cancelActiveLaunch() },
                onSetSettingsOpen: { [weak self] open in self?.setSettingsOpen(open) },
                onSetGameOptionsOpen: { [weak self] open in self?.setGameOptionsOpen(open) },
                onSetOnboardingOpen: { [weak self] open in self?.setOnboardingOpen(open) },
                onSetFolderPickerOpen: { [weak self] open in self?.setFolderPickerOpen(open) },
                onSetProfileOpen: { [weak self] open, editSlot in
                    self?.setProfileOpen(open, editSlot: editSlot)
                },
                onSaveProfileStore: { [weak self] in
                    self?.profileStore.save()
                },
                onOpenSavesForGame: { [weak self] game in
                    guard let self else { return }
                    let hasParentModal = overlayPresentation.isGameOptionsOpen
                    savesModalView.setScrimVisible(!hasParentModal)
                    if hasParentModal {
                        gameOptionsView.setSuspendedForChildModal(true)
                    }
                    overlayPresentation.setSavesOpenForGame(
                        game,
                        profiles: profileStore.profiles,
                        customBackupDir: config.saveBackupDir,
                        controllerStatus: controller.currentStatus(),
                        isGameRunning: isGameRunning,
                        savesModalView: savesModalView
                    )
                },
                onOpenSavesForProfile: { [weak self] profile in
                    guard let self else { return }
                    let hasParentModal = overlayPresentation.isProfileOpen
                    savesModalView.setScrimVisible(!hasParentModal)
                    if hasParentModal {
                        profileModalView.setSuspendedForChildModal(true)
                    }
                    overlayPresentation.setSavesOpenForProfile(
                        profile,
                        games: libraryStore.allGames,
                        allProfiles: profileStore.profiles,
                        customBackupDir: config.saveBackupDir,
                        controllerStatus: controller.currentStatus(),
                        isGameRunning: isGameRunning,
                        savesModalView: savesModalView
                    )
                },
                onOpenSavesForAllPlayers: { [weak self] in
                    guard let self else { return }
                    let hasParentModal = overlayPresentation.isSettingsOpen
                    savesModalView.setScrimVisible(!hasParentModal)
                    if hasParentModal {
                        settingsView.setSuspendedForChildModal(true)
                    }
                    overlayPresentation.setSavesOpenForAllPlayers(
                        profiles: profileStore.profiles,
                        games: libraryStore.allGames,
                        customBackupDir: config.saveBackupDir,
                        controllerStatus: controller.currentStatus(),
                        isGameRunning: isGameRunning,
                        savesModalView: savesModalView
                    )
                },
                onCloseSaves: { [weak self] in self?.closeSaves() },
                onSetQuitPrompt: { [weak self] open in self?.setQuitPrompt(open) },
                onPresentScreensaver: { [weak self] in self?.presentScreensaver() },
                onDismissScreensaver: { [weak self] in self?.dismissScreensaver() },
                onSetReturnToSettingsAfterScreensaver: { [weak self] value in
                    self?.returnToSettingsAfterScreensaver = value
                },
                onApplyLauncherPresentation: { [weak self] in self?.applyLauncherPresentation() },
                onActivateLauncher: { [weak self] in self?.activateLauncher() },
                onScheduleSaveLastSelected: { [weak self] key in
                    guard let self else { return }
                    saveStateTask?.cancel()
                    saveStateTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        guard let self, !Task.isCancelled else { return }
                        libraryStore.updateLastSelected(key: key)
                    }
                }
            )
        )
    }

    // MARK: - InputRouterDelegate & Overlays

    func recordUserActivity() {
        idleCoordinator.recordUserActivity()
    }

    func handleControllerStatusChanged(_ status: ControllerStatus) {
        launcherView.updateControllerStatus(status, sortMode: libraryStore.state.sortMode, gridLayout: libraryStore.state.gridLayout)
        settingsView.updateHints(controllerStatus: status)
        gameOptionsView.updateControllerStatus(status)
        savesModalView.updateControllerStatus(status)
        artworkEditorView.updateControllerStatus(status)
        onboardingView.updateControllerStatus(status)
        folderPickerView.updateControllerStatus(status)
        profileModalView.updateControllerStatus(status)
        profileStartupView.updateControllerStatus(status)
        screensaverView.updateControllerHint(status: status)
    }

    func setQuitPrompt(_ open: Bool) {
        overlayPresentation.setQuitPrompt(open, midGameSession: midGameSession, launcherView: launcherView)
    }

    func confirmQuitPrompt() {
        midGameSession.confirmQuitOrSwitch()
    }

    var isGameRunning: Bool {
        launchCoordinator.isGameRunning
    }

    func quitActiveGame() {
        midGameSession.requestQuitActiveGame()
    }

    @objc private func openSettingsMenuAction() {
        guard !launchCoordinator.isGameRunning, !launchCoordinator.isLaunchPending, !isOnboardingOpen else { return }
        if isQuitPromptOpen {
            setQuitPrompt(false)
        }
        setSettingsOpen(!isSettingsOpen)
    }

    private func setOnboardingOpen(_ open: Bool) {
        overlayPresentation.setOnboardingOpen(
            open,
            config: config,
            controllerStatus: controller.currentStatus(),
            profile: profileStore.activeProfile,
            onboardingView: onboardingView
        )
    }

    func setSettingsOpen(_ open: Bool) {
        setSettingsOpen(open, initialRow: .gamesDir)
    }

    private func setSettingsOpen(_ open: Bool, initialRow: SettingsView.Row) {
        overlayPresentation.setSettingsOpen(
            open,
            initialRow: initialRow,
            config: effectiveConfig,
            controllerStatus: controller.currentStatus(),
            settingsView: settingsView,
            launcherView: launcherView
        )
    }

    func setGameOptionsOpen(_ open: Bool) {
        overlayPresentation.setGameOptionsOpen(
            open,
            launchCoordinator: launchCoordinator,
            launcherView: launcherView,
            controllerStatus: controller.currentStatus(),
            activeProfileName: profileStore.activeProfile.name,
            activeProfileSlot: profileStore.activeSlot,
            activeProfile: profileStore.activeProfile,
            customBackupDir: config.saveBackupDir,
            gameOptionsView: gameOptionsView
        )
    }

    private func setFolderPickerOpen(_ open: Bool) {
        if open {
            let overSettings = overlayPresentation.isSettingsOpen
            folderPickerView.setScrimVisible(!overSettings && !overlayPresentation.isOnboardingOpen)
            if overSettings {
                settingsView.setSuspendedForChildModal(true)
            }
        } else if overlayPresentation.isSettingsOpen {
            settingsView.setSuspendedForChildModal(false)
        }
        overlayPresentation.setFolderPickerOpen(
            open, config: config, controllerStatus: controller.currentStatus(), folderPickerView: folderPickerView
        )
    }

    func setProfileOpen(_ open: Bool) {
        setProfileOpen(open, createNew: false, editSlot: nil)
    }

    func setProfileOpen(_ open: Bool, createNew: Bool = false, editSlot: Int? = nil) {
        overlayPresentation.setProfileOpen(
            open,
            store: profileStore,
            controllerStatus: controller.currentStatus(),
            isGameRunning: isGameRunning,
            createNew: createNew,
            editSlot: editSlot,
            profileModalView: profileModalView,
            launcherView: launcherView
        )
        if !open, isStartupProfileOpen {
            profileStartupView.reloadCards()
        }
    }

    func closeSaves() {
        overlayPresentation.closeSaves(savesModalView: savesModalView)
        if overlayPresentation.isSettingsOpen {
            settingsView.setSuspendedForChildModal(false)
        }
        if overlayPresentation.isGameOptionsOpen {
            gameOptionsView.setSuspendedForChildModal(false)
        }
        if overlayPresentation.isProfileOpen {
            profileModalView.setSuspendedForChildModal(false)
        }
    }

    private func applyConfigSideEffects() {
        SoundFX.isEnabled = config.soundsEnabled
        Haptics.isEnabled = config.hapticsEnabled
        controller.returnChordMode = config.returnChordMode
        gamesAppInterceptor.setEnabled(config.interceptHomeButton)
        if !config.pauseGameInBackground {
            launchCoordinator.unpauseActiveGame()
        }
        if midGameSession.isReturnedMidGame, launchCoordinator.isGameRunning {
            launcherView?.setActiveGameBar(launchCoordinator.activeGame, isPaused: launchCoordinator.isGamePaused)
        }
        let resolved = effectiveConfig
        launcherView?.setBackgroundStyle(resolved.backgroundStyle, animated: true)
        launcherView?.setBatteryDisplayMode(config.batteryDisplayMode)
        launcherView?.setOnlineMetadataEnabled(config.onlineMetadataEnabled)
        launcherView?.setHeroBackdropEnabled(resolved.heroBackdropEnabled)
        windowPresentation.applyWindowMode(
            window: window,
            fullscreen: config.fullscreen,
            isGameActive: launchCoordinator.isGameRunning || launchCoordinator.isLaunchPending
        )
        idleCoordinator.updateSleepAssertion(keepScreenAwake: config.keepScreenAwake)
        idleCoordinator.restartIdleTimer(timeoutSeconds: config.screensaverTimeout.seconds)
    }

    @objc private func activeSpaceDidChange(_ notification: Notification) {
        guard config.fullscreen, !launchCoordinator.isGameRunning, !launchCoordinator.isLaunchPending else { return }
        if NSApp.isActive {
            applyLauncherPresentation()
        } else {
            activateLauncher()
        }
    }

    @objc private func otherAppDidActivate(_ notification: Notification) {
        guard let activated = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        if launchCoordinator.isGameRunning, !midGameSession.isReturnedMidGame,
           activated.bundleIdentifier != Bundle.main.bundleIdentifier
        {
            windowPresentation.sendToBack(window: window)
            return
        }
        guard !launchCoordinator.isGameRunning, !launchCoordinator.isLaunchPending else { return }
        if activated.bundleIdentifier != Bundle.main.bundleIdentifier,
           Date().timeIntervalSince(launchCoordinator.lastGameExitAt) > 0.5
        {
            windowPresentation.setNormalLevel(window: window)
        }
    }

    private func applyLauncherPresentation() {
        windowPresentation.applyLauncherPresentation(
            window: window,
            fullscreen: config.fullscreen,
            isGameActive: launchCoordinator.isGameRunning || launchCoordinator.isLaunchPending
        )
    }

    private func activateLauncher() {
        if NSApp.isHidden {
            NSApp.unhide(nil)
        }
        if let window, window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSRunningApplication.current.activate(options: .activateAllWindows)
        let openCfg = NSWorkspace.OpenConfiguration()
        openCfg.activates = true
        Task { @MainActor [weak self] in
            _ = try? await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: openCfg)
            guard let self else { return }
            NSRunningApplication.current.activate(options: .activateAllWindows)
            NSApp.activate()
            applyLauncherPresentation()
            launcherView.setLaunchingGame(nil)
            launcherView.reloadIconCaches()
            launcherView.resumeClock()
            launcherView.updateControllerStatus(
                controller.currentStatus(), sortMode: libraryStore.state.sortMode, gridLayout: libraryStore.state.gridLayout
            )
            controller.resume()
        }
    }

    func rescanGames(playFeedback: Bool) {
        rescanGames(playFeedback: playFeedback, forceMetadataRefresh: false)
    }

    private func rescanGames(playFeedback: Bool, forceMetadataRefresh: Bool) {
        scanCoordinator.rescan(
            config: config,
            libraryStore: libraryStore,
            activeProfile: profileStore.activeProfile,
            controllerStatusProvider: { [controller] in controller.currentStatus() },
            launcherView: launcherView,
            playFeedback: playFeedback,
            forceMetadataRefresh: forceMetadataRefresh,
            beforeScan: { [weak self] in self?.applyConfigSideEffects() },
            onGamesUpdated: { [weak self] games in
                guard let self, isStartupProfileOpen else { return }
                profileStartupView.updateBackdropGames(games)
            }
        )
    }

    func toggleSortMode() {
        guard launcherView.isAllGamesOpen else { return }
        SoundFX.play(.check)
        Haptics.play(.tick)
        libraryStore.toggleSortMode(profileSlot: profileStore.activeSlot)
        rescanGames(playFeedback: false)
        launcherView.pulseStatusBadge()
    }

    func toggleAllGames() {
        if launcherView.isAllGamesOpen {
            launcherView.exitAllGames(animated: true)
            return
        }
        guard launcherView.canOpenAllGames else { return }
        launcherView.enterAllGames(animated: true)
    }

    private func guardAgeAllowed(_ game: GameEntry, fromScreensaver: Bool = false) -> Bool {
        let profile = profileStore.activeProfile
        guard !libraryStore.isGameAllowed(game, for: profile) else { return true }
        SoundFX.play(.blocked)
        Haptics.play(.bump)
        if fromScreensaver {
            dismissScreensaver()
        }
        launcherView.showToast("Blocked by \(profile.name)'s age limit", symbol: "lock.fill", style: .info)
        return false
    }

    private func launchSelected(fullscreenDirect: Bool) {
        if let selected = launcherView.selectedGame, !guardAgeAllowed(selected) {
            return
        }
        launchCoordinator.launchSelected(
            selectedGame: launcherView.selectedGame,
            fullscreenDirect: fullscreenDirect,
            activeProfileSlot: profileStore.activeSlot,
            profiles: profileStore.profiles,
            onConfirmSwitchGame: { [weak self] running, next in
                guard let self else { return }
                let runningName = launchCoordinator.activeProfileSlot.flatMap { self.profileStore.profile(for: $0)?.name }
                midGameSession.handleSwitchGameRequest(
                    runningGame: running,
                    nextGame: next,
                    currentProfile: profileStore.activeProfile,
                    runningProfileName: runningName
                )
            },
            onBeforeLaunch: { [weak self] _, key in self?.prepareForLaunch(key: key, fromScreensaver: false) },
            onShowLaunching: { [weak self] game in self?.launcherView.setLaunchingGame(game) },
            onLaunchProcess: { [weak self] _ in self?.window.level = .normal }
        )
    }

    private func launch(_ game: GameEntry, fullscreenDirect: Bool, fromScreensaver: Bool = false) {
        guard guardAgeAllowed(game, fromScreensaver: fromScreensaver) else { return }
        launchCoordinator.launch(
            game,
            fullscreenDirect: fullscreenDirect,
            activeProfileSlot: profileStore.activeSlot,
            profiles: profileStore.profiles,
            onConfirmSwitchGame: { [weak self] running, next in
                guard let self else { return }
                let runningName = launchCoordinator.activeProfileSlot.flatMap { self.profileStore.profile(for: $0)?.name }
                midGameSession.handleSwitchGameRequest(
                    runningGame: running,
                    nextGame: next,
                    currentProfile: profileStore.activeProfile,
                    runningProfileName: runningName
                )
            },
            onBeforeLaunch: { [weak self] _, key in self?.prepareForLaunch(key: key, fromScreensaver: fromScreensaver) },
            onShowLaunching: { [weak self] game in
                self?.launcherView.setLaunchingGame(game)
                if fromScreensaver {
                    self?.screensaverView.stop(animated: true)
                }
            },
            onLaunchProcess: { [weak self] _ in self?.window.level = .normal }
        )
    }

    private func prepareForLaunch(key: String, fromScreensaver: Bool) {
        if !fromScreensaver {
            dismissScreensaver()
        }
        idleCoordinator.pauseIdleTimer()
        launcherView.playLaunchPressIn()
        libraryStore.recordLaunch(key: key, profile: profileStore.activeProfile)
        let profile = profileStore.activeProfile
        launcherView.updateLastPlayed(
            libraryStore.state.lastPlayed(for: profile),
            playTime: libraryStore.state.playTimeSeconds(for: profile)
        )
    }

    func cancelActiveLaunch() {
        launchCoordinator.cancelActiveLaunch { [weak self] in
            guard let self else { return }
            applyLauncherPresentation()
            launcherView.setLaunchingGame(nil)
            launcherView.showToast("Launch cancelled", symbol: "xmark.circle.fill", style: .info, duration: 2.2)
            idleCoordinator.startIdleTimer(timeoutSeconds: config.screensaverTimeout.seconds)
        }
    }

    func presentScreensaver() {
        guard let screensaverView, !screensaverView.isActive, !launchCoordinator.isGameRunning, !isLaunchActive else {
            return
        }
        let rawItems = launcherView.screensaverItems(libraryStore: libraryStore)
        Task { @MainActor [weak self] in
            let hydrated = await GameAssetStore.shared.hydratedScreensaverItems(rawItems)
            guard let self,
                  let screensaverView = self.screensaverView,
                  !screensaverView.isActive,
                  !launchCoordinator.isGameRunning,
                  !isLaunchActive
            else { return }
            screensaverView.start(
                games: hydrated,
                style: effectiveConfig.screensaverStyle,
                allowNetwork: config.onlineMetadataEnabled,
                controllerStatus: controller.currentStatus()
            )
        }
    }

    func dismissScreensaver() {
        guard let screensaverView, screensaverView.isActive else { return }
        screensaverView.stop()
        idleCoordinator.recordUserActivity()
        if returnToSettingsAfterScreensaver {
            returnToSettingsAfterScreensaver = false
            setSettingsOpen(true, initialRow: .screensaverStyle)
        }
    }
}
