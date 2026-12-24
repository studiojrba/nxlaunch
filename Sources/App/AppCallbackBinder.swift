import AppKit

/// Wires coordinator, overlay, and game-launch lifecycle callbacks on behalf of `AppDelegate`.
@MainActor
enum AppCallbackBinder {
    struct Hooks {
        let appDelegate: AppDelegate
        let window: () -> LauncherWindow?
        let launcherView: () -> LauncherView
        let settingsView: () -> SettingsView
        let gameOptionsView: () -> GameOptionsView
        let onboardingView: () -> OnboardingView
        let folderPickerView: () -> FolderPickerView
        let profileModalView: () -> ProfileModalView
        let savesModalView: () -> GameSavesModalView
        let config: () -> LauncherConfig
        let setConfig: (LauncherConfig) -> Void
        let libraryStore: LibraryStore
        let activeProfileSlot: () -> Int
        let activeProfile: () -> PlayerProfile
        let profileForSlot: (Int) -> PlayerProfile?
        let controller: ControllerInput
        let returnHotKey: GlobalReturnHotKey
        let gamesAppInterceptor: GamesAppInterceptor
        let launchCoordinator: GameLaunchCoordinator
        let displayAndAudio: DisplayAndAudioCoordinator
        let idleCoordinator: IdleScreensaverCoordinator
        let midGameSession: MidGameSessionCoordinator
        let overlayPresentation: OverlayPresentationCoordinator
        let onApplyConfigSideEffects: () -> Void
        let onUpdateProfileAppearance: (_ appearance: ProfileAppearance) -> Void
        let onRescanGames: (_ playFeedback: Bool, _ forceMetadataRefresh: Bool) -> Void
        let onToggleSortMode: () -> Void
        let onToggleAllGames: () -> Void
        let onLaunchSelected: (_ fullscreenDirect: Bool) -> Void
        let onLaunchGame: (_ game: GameEntry, _ fullscreenDirect: Bool) -> Void
        let onCancelActiveLaunch: () -> Void
        let onSetSettingsOpen: (Bool) -> Void
        let onSetGameOptionsOpen: (Bool) -> Void
        let onSetOnboardingOpen: (Bool) -> Void
        let onSetFolderPickerOpen: (Bool) -> Void
        let onSetProfileOpen: (Bool, Int?) -> Void
        let onSaveProfileStore: () -> Void
        let onOpenSavesForGame: (GameEntry) -> Void
        let onOpenSavesForProfile: (PlayerProfile) -> Void
        let onOpenSavesForAllPlayers: () -> Void
        let onCloseSaves: () -> Void
        let onSetQuitPrompt: (Bool) -> Void
        let onPresentScreensaver: () -> Void
        let onDismissScreensaver: () -> Void
        let onSetReturnToSettingsAfterScreensaver: (Bool) -> Void
        let onApplyLauncherPresentation: () -> Void
        let onActivateLauncher: () -> Void
        let onScheduleSaveLastSelected: (_ key: String) -> Void
    }

    static func bindAll(hooks: Hooks) -> InputRouter {
        bindMidGameSession(hooks: hooks)
        let inputRouter = InputRouter(delegate: hooks.appDelegate)
        if let window = hooks.window() {
            inputRouter.bind(controller: hooks.controller, window: window)
        }
        hooks.controller.onReturnChord = {
            hooks.midGameSession.handleReturnChord()
        }
        hooks.returnHotKey.onTriggered = {
            hooks.midGameSession.handleReturnChord()
        }
        bindGamesAppInterceptor(hooks: hooks)

        bindLauncherView(hooks: hooks)
        bindOverlayCallbacks(hooks: hooks)
        bindLaunchLifecycle(hooks: hooks)
        return inputRouter
    }

    private static func bindGamesAppInterceptor(hooks: Hooks) {
        let interceptor = hooks.gamesAppInterceptor
        interceptor.sessionState = {
            GamesAppInterceptor.SessionState(
                isGameRunning: hooks.launchCoordinator.isGameRunning,
                isLaunchPending: hooks.launchCoordinator.isLaunchPending,
                isReturnedMidGame: hooks.midGameSession.isReturnedMidGame
            )
        }
        interceptor.onQuickReturn = {
            hooks.midGameSession.handleReturnChord()
        }
        interceptor.onBringLauncherForward = hooks.onActivateLauncher
    }

    private static func bindMidGameSession(hooks: Hooks) {
        hooks.midGameSession.configure(
            MidGameSessionCoordinator.Context(
                launchCoordinator: hooks.launchCoordinator,
                controller: hooks.controller,
                displayAndAudio: hooks.displayAndAudio,
                idleCoordinator: hooks.idleCoordinator,
                launcherView: hooks.launcherView,
                window: hooks.window,
                isGamePaused: {
                    hooks.launchCoordinator.isGamePaused || hooks.config().pauseGameInBackground
                },
                lastPlayed: { hooks.libraryStore.state.lastPlayed(for: hooks.activeProfile()) },
                playTime: { hooks.libraryStore.state.playTimeSeconds(for: hooks.activeProfile()) },
                screensaverTimeoutSeconds: { hooks.config().screensaverTimeout.seconds },
                isQuitPromptOpen: { hooks.overlayPresentation.isQuitPromptOpen },
                setQuitPromptOpen: { open in hooks.overlayPresentation.isQuitPromptOpen = open },
                dismissModals: {
                    if hooks.overlayPresentation.isSettingsOpen {
                        hooks.onSetSettingsOpen(false)
                    }
                },
                activateLauncher: hooks.onActivateLauncher,
                launchGame: { game in hooks.onLaunchGame(game, true) }
            )
        )
    }

    private static func bindLauncherView(hooks: Hooks) {
        let launcherView = hooks.launcherView()
        let overlay = hooks.overlayPresentation
        launcherView.onSelectionChanged = { game in
            hooks.onScheduleSaveLastSelected(LauncherState.key(for: game))
        }
        launcherView.onCardActivated = { hooks.onLaunchSelected(true) }
        launcherView.onGameOptionsAction = {
            guard !overlay.isOnboardingOpen, !overlay.isQuitPromptOpen,
                  !overlay.isSettingsOpen, !overlay.isGameOptionsOpen
            else { return }
            hooks.onSetGameOptionsOpen(true)
        }
        launcherView.onRescanAction = {
            guard !overlay.isQuitPromptOpen, !overlay.isSettingsOpen else { return }
            hooks.onRescanGames(true, false)
        }
        launcherView.onToggleSortAction = {
            guard !overlay.isQuitPromptOpen, !overlay.isSettingsOpen else { return }
            hooks.onToggleSortMode()
        }
        launcherView.onToggleViewAction = {
            guard !overlay.isQuitPromptOpen, !overlay.isSettingsOpen else { return }
            hooks.onToggleAllGames()
        }
        launcherView.onOpenSettingsAction = {
            guard !overlay.isOnboardingOpen, !overlay.isQuitPromptOpen, !overlay.isProfileOpen else { return }
            hooks.onSetSettingsOpen(true)
        }
        launcherView.onOpenProfileAction = {
            guard !overlay.isOnboardingOpen, !overlay.isQuitPromptOpen, !overlay.isSettingsOpen,
                  !overlay.isGameOptionsOpen, !overlay.isFolderPickerOpen
            else { return }
            hooks.onSetProfileOpen(true, nil)
        }
        launcherView.onChooseFolderAction = {
            guard !overlay.isOnboardingOpen, !overlay.isQuitPromptOpen, !overlay.isSettingsOpen else { return }
            hooks.onSetFolderPickerOpen(true)
        }
        launcherView.onQuitAction = {
            guard !overlay.isOnboardingOpen, !overlay.isSettingsOpen else { return }
            hooks.onSetQuitPrompt(true)
        }
        launcherView.onConfirmQuitAction = {
            hooks.midGameSession.confirmQuitOrSwitch()
        }
        launcherView.onCancelQuitAction = {
            hooks.midGameSession.clearPendingSwitch()
            hooks.onSetQuitPrompt(false)
        }
        launcherView.onCancelLaunchAction = hooks.onCancelActiveLaunch
        launcherView.onResumeActiveGameAction = { hooks.midGameSession.resumeActiveGame() }
        launcherView.onQuitActiveGameAction = { hooks.midGameSession.requestQuitActiveGame() }
    }

    private static func bindOverlayCallbacks(hooks: Hooks) {
        let settingsView = hooks.settingsView()
        let gameOptionsView = hooks.gameOptionsView()
        let onboardingView = hooks.onboardingView()
        let folderPickerView = hooks.folderPickerView()
        let profileModalView = hooks.profileModalView()
        let overlay = hooks.overlayPresentation

        settingsView.onConfigChanged = { updated, needsRescan in
            let currentGlobal = hooks.config()
            hooks.onUpdateProfileAppearance(
                ProfileAppearance(
                    backgroundStyle: updated.backgroundStyle,
                    heroBackdropEnabled: updated.heroBackdropEnabled,
                    screensaverStyle: updated.screensaverStyle
                )
            )
            var globalToSave = updated
            globalToSave.backgroundStyle = currentGlobal.backgroundStyle
            globalToSave.heroBackdropEnabled = currentGlobal.heroBackdropEnabled
            globalToSave.screensaverStyle = currentGlobal.screensaverStyle
            globalToSave.save()
            hooks.setConfig(globalToSave)
            hooks.onApplyConfigSideEffects()
            if needsRescan {
                hooks.onRescanGames(false, false)
            }
        }
        settingsView.onChooseCustomFolder = { hooks.onSetFolderPickerOpen(true) }
        settingsView.onChooseBackupFolder = { hooks.onSetFolderPickerOpen(true) }
        settingsView.onRevealInFinder = { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        settingsView.onToast = { message, symbol in
            hooks.launcherView().showToast(message, symbol: symbol, style: .success)
        }
        settingsView.onPreviewScreensaver = {
            hooks.onSetReturnToSettingsAfterScreensaver(true)
            hooks.onSetSettingsOpen(false)
            hooks.onPresentScreensaver()
        }
        settingsView.onRescanLibrary = {
            hooks.onSetSettingsOpen(false)
            if hooks.config().onlineMetadataEnabled {
                hooks.onRescanGames(true, true)
            } else {
                Task {
                    await MetadataService.shared.clearCache()
                    await MainActor.run {
                        hooks.launcherView().clearMetadata()
                        hooks.onRescanGames(true, false)
                    }
                }
            }
        }
        settingsView.onClose = { hooks.onSetSettingsOpen(false) }

        gameOptionsView.onPlay = { _ in
            hooks.onSetGameOptionsOpen(false)
            hooks.onLaunchSelected(true)
        }
        gameOptionsView.onClose = { hooks.onSetGameOptionsOpen(false) }
        gameOptionsView.onRevealInFinder = { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        gameOptionsView.onManageSaves = { game in
            hooks.onOpenSavesForGame(game)
        }

        let savesModalView = hooks.savesModalView()
        savesModalView.onClose = { hooks.onCloseSaves() }
        savesModalView.onRevealInFinder = { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        savesModalView.onToast = { message, symbol in
            hooks.launcherView().showToast(message, symbol: symbol, style: .success)
        }

        onboardingView.onConfigChanged = { updated, needsRescan in
            updated.save()
            hooks.setConfig(updated)
            hooks.onApplyConfigSideEffects()
            if needsRescan {
                hooks.onRescanGames(false, false)
            }
        }
        onboardingView.onChooseCustomFolder = { hooks.onSetFolderPickerOpen(true) }
        onboardingView.onCustomizeProfile = {
            hooks.onSetProfileOpen(true, hooks.activeProfileSlot())
        }
        onboardingView.onComplete = { updated in
            updated.save()
            hooks.setConfig(updated)
            hooks.onSaveProfileStore()
            hooks.libraryStore.completeOnboarding()
            hooks.onApplyConfigSideEffects()
            hooks.onSetOnboardingOpen(false)
            hooks.onRescanGames(false, false)
        }

        folderPickerView.onSelectFolder = { url in
            hooks.onSetFolderPickerOpen(false)
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let path = url.path.hasPrefix(home) ? "~" + String(url.path.dropFirst(home.count)) : url.path
            if overlay.isOnboardingOpen {
                onboardingView.updateCustomFolder(path)
            } else if overlay.isSettingsOpen {
                if settingsView.isBackupFolderRowSelected {
                    settingsView.updateSaveBackupDir(path)
                    savesModalView.updateBackupFolder(path)
                } else {
                    settingsView.updateGamesDir(path)
                }
            } else {
                var updated = hooks.config()
                updated.gamesDir = [path]
                updated.save()
                hooks.setConfig(updated)
                hooks.onRescanGames(true, false)
            }
        }
        folderPickerView.onCancel = { hooks.onSetFolderPickerOpen(false) }

        profileModalView.onClose = { hooks.onSetProfileOpen(false, nil) }
        profileModalView.onOpenSaves = { profile in
            hooks.onOpenSavesForProfile(profile)
        }
        profileModalView.onActiveProfileChanged = { profile in
            let launcherView = hooks.launcherView()
            let state = hooks.libraryStore.state
            launcherView.setActiveProfile(profile)
            if overlay.isOnboardingOpen {
                hooks.onboardingView().updateActiveProfile(profile)
            }
            launcherView.updateLastPlayed(
                state.lastPlayed(for: profile),
                playTime: state.playTimeSeconds(for: profile),
                reorderShelf: true
            )
            launcherView.setGames(
                hooks.libraryStore.visibleGames(for: profile),
                config: hooks.config(),
                selectedKey: nil,
                sortMode: state.sortMode,
                gridLayout: state.gridLayout
            )
            launcherView.resetHomeToFirstSlot()
            hooks.onApplyConfigSideEffects()
            launcherView.animateProfileSwitch()
        }
        profileModalView.onProfileToast = { message, symbol in
            hooks.launcherView().showToast(message, symbol: symbol, style: .info)
        }
        profileModalView.onProfileAvatarToast = { message, profile in
            hooks.launcherView().showProfileToast(message, profile: profile)
        }
    }

    private static func bindLaunchLifecycle(hooks: Hooks) {
        hooks.launchCoordinator.bindLifecycle(
            onStarted: {
                hooks.idleCoordinator.pauseIdleTimer()
                hooks.onDismissScreensaver()
                hooks.profileModalView().releaseCachedImages()
                hooks.displayAndAudio.displayManager.stopMonitoring()
                hooks.displayAndAudio.audioOutputManager.stopMonitoring()
                hooks.midGameSession.reset()
                hooks.controller.setBackgroundChordOnly(true)
                hooks.returnHotKey.register()
                let launcherView = hooks.launcherView()
                launcherView.setActiveGameBar(nil)
                launcherView.fadeLaunchContentToBlack()
                launcherView.setStatusMessage(nil)
            },
            onExited: { key, profileSlot, elapsed in
                if let key, elapsed > 0 {
                    let profile = hooks.profileForSlot(profileSlot) ?? hooks.activeProfile()
                    hooks.libraryStore.recordPlayTime(key: key, profile: profile, elapsed: elapsed)
                }
                let wasQuittingFromLauncher = hooks.midGameSession.isQuittingActiveGame
                hooks.midGameSession.reset()
                let launcherView = hooks.launcherView()
                launcherView.setActiveGameBar(nil)
                let currentProfile = hooks.activeProfile()
                launcherView.updateLastPlayed(
                    hooks.libraryStore.state.lastPlayed(for: currentProfile),
                    playTime: hooks.libraryStore.state.playTimeSeconds(for: currentProfile),
                    reorderShelf: true
                )
                hooks.returnHotKey.unregister()
                hooks.controller.setBackgroundChordOnly(false)
                if hooks.midGameSession.isSwitchingGame {
                    return
                }
                if !wasQuittingFromLauncher, elapsed < 5 {
                    let gameTitle = key.flatMap { gameKey in
                        hooks.libraryStore.allGames.first { LauncherState.key(for: $0) == gameKey }?.title
                    } ?? "Game"
                    launcherView.showToast(
                        "\(gameTitle) exited unexpectedly",
                        symbol: "exclamationmark.triangle.fill",
                        style: .error,
                        duration: 3.6
                    )
                }
                hooks.displayAndAudio.displayManager.startMonitoring()
                hooks.displayAndAudio.audioOutputManager.startMonitoring()
                SoundFX.play(wasQuittingFromLauncher ? .sleep : .stop)
                launcherView.resumeClock()
                hooks.onApplyLauncherPresentation()
                hooks.onActivateLauncher()
                hooks.idleCoordinator.recordUserActivity()
                hooks.idleCoordinator.startIdleTimer(timeoutSeconds: hooks.config().screensaverTimeout.seconds)
                Task { @MainActor in
                    for delayNs in [250_000_000 as UInt64, 350_000_000 as UInt64, 600_000_000 as UInt64] {
                        try? await Task.sleep(nanoseconds: delayNs)
                        guard !hooks.launchCoordinator.isGameRunning,
                              !hooks.launchCoordinator.isLaunchPending
                        else { return }
                        if NSApp.isActive {
                            hooks.onApplyLauncherPresentation()
                        } else {
                            hooks.onActivateLauncher()
                        }
                    }
                }
            },
            onFailed: { msg in
                SoundFX.play(.error)
                hooks.displayAndAudio.displayManager.startMonitoring()
                hooks.displayAndAudio.audioOutputManager.startMonitoring()
                let launcherView = hooks.launcherView()
                launcherView.setLaunchingGame(nil)
                launcherView.showToast(msg, symbol: "exclamationmark.triangle.fill", style: .error, duration: 3.4)
                hooks.idleCoordinator.recordUserActivity()
                hooks.idleCoordinator.startIdleTimer(timeoutSeconds: hooks.config().screensaverTimeout.seconds)
            },
            onCancelledLaunchAborted: {
                guard !hooks.launchCoordinator.isGameRunning,
                      !hooks.launchCoordinator.isLaunchPending
                else { return }
                hooks.onApplyLauncherPresentation()
                hooks.onActivateLauncher()
            }
        )
    }
}
