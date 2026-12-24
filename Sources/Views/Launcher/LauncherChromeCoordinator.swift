import AppKit

/// Coordinates chrome, status bar, active-game bar, background, and icon cache lifecycle for `LauncherView`.
@MainActor
final class LauncherChromeCoordinator {
    struct Hooks {
        let ambientBackground: () -> LauncherAmbientBackground
        let heroStage: () -> HeroStageCoordinator
        let statusBar: () -> LauncherStatusBarView
        let activeGameBar: () -> ActiveGameBarView
        let homeShelf: () -> HomeShelfCoordinator
        let allGamesTransition: () -> AllGamesTransitionCoordinator
        let overlays: () -> LauncherOverlayCoordinator
        let emptyStateView: () -> LauncherEmptyStateView
        let footerView: () -> LauncherFooterView
        let pageIndicator: () -> PageIndicatorView
        let scrollController: () -> LauncherScrollController
        let selectedGame: () -> GameEntry?
        let currentSelectedCard: () -> GameCardView?
        let isAllGamesOpen: () -> Bool
        let isAllGamesTileSelected: () -> Bool
        let canOpenAllGames: () -> Bool
        let isActiveGameSelected: () -> Bool
        let onRefreshHeroStage: (_ animated: Bool) -> Void
        let onUpdateSelection: (_ animated: Bool) -> Void
        let onLayoutSubtreeIfNeeded: () -> Void
    }

    private let hooks: Hooks
    var backgroundStyle: LauncherBackgroundStyle = .dynamic
    var activeRunningGame: GameEntry?
    var isActiveGamePaused = false
    var currentGlyphs = ControllerGlyphs()
    var lastControllerStatus: ControllerStatus?
    var sortMode: SortMode = .recent
    var gridLayout: GridLayout = .cozy
    var isSettingsFocused = false
    var isProfileFocused = false

    var isControllerConnected: Bool {
        lastControllerStatus?.connected ?? false
    }

    init(hooks: Hooks) {
        self.hooks = hooks
    }

    func setActiveGameBar(_ game: GameEntry?, isPaused: Bool = false) {
        activeRunningGame = game
        isActiveGamePaused = isPaused
        hooks.activeGameBar().setActiveGame(
            game,
            icon: game.flatMap { hooks.homeShelf().icon(for: $0) },
            isPaused: isPaused
        )
        updateCardActiveBadges()
        hooks.heroStage().detailsView.setIsActiveGame(hooks.isActiveGameSelected())
        rebuildFooter()
    }

    func updateCardActiveBadges() {
        let activeKey = activeRunningGame.map { LauncherState.key(for: $0) }
        hooks.homeShelf().updateActiveBadges(activeKey: activeKey, isPaused: isActiveGamePaused)
        hooks.allGamesTransition().stage.updateActiveBadge(activeKey: activeKey, isPaused: isActiveGamePaused)
    }

    func updateControllerStatus(_ status: ControllerStatus, sortMode: SortMode, gridLayout: GridLayout) {
        self.sortMode = sortMode
        self.gridLayout = gridLayout.normalized()
        lastControllerStatus = status
        currentGlyphs = status.glyphs
        rebuildFooter()
        let emptyStateView = hooks.emptyStateView()
        if !emptyStateView.isHidden {
            emptyStateView.updateHints(glyphs: currentGlyphs, isControllerConnected: isControllerConnected)
        }
        hooks.activeGameBar().updateHints(glyphs: currentGlyphs, isControllerConnected: isControllerConnected)
        hooks.overlays().updateHints(glyphs: currentGlyphs, isControllerConnected: isControllerConnected)
        refreshStatusLabel()
    }

    func setBatteryDisplayMode(_ mode: BatteryDisplayMode) {
        hooks.statusBar().setBatteryDisplayMode(mode)
        hooks.footerView().setBatteryDisplayMode(mode, status: lastControllerStatus)
    }

    func refreshStatusLabel() {
        let allGamesTransition = hooks.allGamesTransition()
        if allGamesTransition.isOpen {
            allGamesTransition.refreshStatusLabel(
                footerView: hooks.footerView(),
                lastControllerStatus: lastControllerStatus
            )
            return
        }
        hooks.homeShelf().refreshStatusLabel(
            footerView: hooks.footerView(),
            pageIndicator: hooks.pageIndicator(),
            lastControllerStatus: lastControllerStatus,
            isAllGamesOpen: false,
            allGamesTile: allGamesTransition.tile
        )
    }

    func setLaunchingGame(_ game: GameEntry?, profile: PlayerProfile? = nil) {
        let allGamesTransition = hooks.allGamesTransition()
        let homeShelf = hooks.homeShelf()
        let heroStage = hooks.heroStage()
        let selectedCard: GameCardView? = game.flatMap { target in
            if allGamesTransition.isOpen {
                return allGamesTransition.stage.selectedCard
            }
            return homeShelf.cards.first { LauncherState.key(for: $0.entry) == LauncherState.key(for: target) }
                ?? hooks.currentSelectedCard()
        }
        let stageView: NSView = allGamesTransition.isOpen
            ? allGamesTransition.stage : hooks.scrollController().scrollView
        let chromeViews: [NSView] = [
            stageView, heroStage.detailsView, hooks.statusBar(),
            hooks.activeGameBar(), hooks.footerView(), hooks.pageIndicator(),
        ]
        hooks.overlays().setLaunchingGame(
            game,
            context: LauncherOverlayCoordinator.LaunchContext(
                selectedCard: selectedCard,
                backgroundStyle: backgroundStyle,
                glyphs: currentGlyphs,
                isControllerConnected: isControllerConnected,
                profile: profile,
                chromeViews: chromeViews
            ) { [weak self] in
                self?.hooks.currentSelectedCard()?.restoreSelectionTransform(animated: true)
            }
        )
    }

    func setBackgroundStyle(_ style: LauncherBackgroundStyle, animated: Bool) {
        backgroundStyle = style
        let allGamesTransition = hooks.allGamesTransition()
        hooks.homeShelf().setUseNeutralBorder(
            style.usesNeutralBorder, allGamesTile: allGamesTransition.tile, animated: animated
        )
        allGamesTransition.stage.setUseNeutralBorder(style.usesNeutralBorder, animated: animated)
        updateAmbientColor(for: hooks.currentSelectedCard()?.currentAverageColor, animated: animated)
    }

    func updateAmbientColor(for avgColor: NSColor?, animated: Bool) {
        let heroStage = hooks.heroStage()
        let suppressed = heroStage.awaitingInitialBackdrop && !hooks.isAllGamesOpen()
            && !hooks.isAllGamesTileSelected() && heroStage.backdropEnabled
        hooks.ambientBackground().updateColor(
            style: backgroundStyle, averageColor: avgColor, suppressed: suppressed, animated: animated
        )
    }

    func releaseIconCaches() {
        hooks.statusBar().releaseAvatarCache()
        hooks.homeShelf().releaseIconCaches()
        hooks.allGamesTransition().tile?.setCollageCyclingPaused(true)
        hooks.heroStage().releaseCaches(cards: hooks.homeShelf().cards)
        Task {
            await MetadataService.shared.releaseImageCaches()
            await GameAssetStore.shared.releaseImageCaches()
        }
    }

    func reloadIconCaches() {
        hooks.statusBar().reloadAvatarCache()
        let homeShelf = hooks.homeShelf()
        homeShelf.reloadIconCaches()
        hooks.allGamesTransition().tile?.setCollageCyclingPaused(false)
        if homeShelf.cards.indices.contains(homeShelf.selectedIndex) {
            hooks.onUpdateSelection(false)
        } else {
            hooks.onRefreshHeroStage(false)
        }
        hooks.onLayoutSubtreeIfNeeded()
    }

    /// Reloads the matching Home / All Games cards (their `onIconLoaded` re-samples the ambient color)
    /// and forces the hero to re-resolve background and logo overrides.
    func reloadArtwork(for game: GameEntry) {
        let homeShelf = hooks.homeShelf()
        homeShelf.reloadIcon(forAppURL: game.appURL)
        hooks.allGamesTransition().stage.reloadIcon(forAppURL: game.appURL)
        hooks.heroStage().invalidateArtwork(forGameKey: GameArtworkKey.sanitized(for: game))
        if homeShelf.cards.indices.contains(homeShelf.selectedIndex) {
            hooks.onUpdateSelection(false)
        } else {
            hooks.onRefreshHeroStage(false)
        }
    }

    func setProfileFocused(_ focused: Bool) {
        guard isProfileFocused != focused else { return }
        isProfileFocused = focused
        hooks.statusBar().setProfileFocused(focused)
        let isAllGamesOpen = hooks.isAllGamesOpen()
        if let card = hooks.currentSelectedCard() {
            card.setSelected(!focused, shelfLift: !isAllGamesOpen, heroZoom: !isAllGamesOpen, animated: true)
        } else if hooks.isAllGamesTileSelected() {
            hooks.allGamesTransition().tile?.setSelected(!focused, animated: true)
        }
        rebuildFooter()
    }

    func setSettingsFocused(_ focused: Bool) {
        guard isSettingsFocused != focused else { return }
        isSettingsFocused = focused
        hooks.statusBar().setSettingsFocused(focused)
        let isAllGamesOpen = hooks.isAllGamesOpen()
        if let card = hooks.currentSelectedCard() {
            card.setSelected(!focused, shelfLift: !isAllGamesOpen, heroZoom: !isAllGamesOpen, animated: true)
        } else if hooks.isAllGamesTileSelected() {
            hooks.allGamesTransition().tile?.setSelected(!focused, animated: true)
        }
        rebuildFooter()
    }

    func rebuildFooter() {
        let homeShelf = hooks.homeShelf()
        let allGamesTransition = hooks.allGamesTransition()
        let heroStage = hooks.heroStage()
        hooks.footerView().rebuildHints(.init(
            sortMode: sortMode,
            gridLayout: gridLayout,
            isHeroExpanded: heroStage.isExpanded,
            focusZone: heroStage.focusZone,
            isPaginated: homeShelf.isPaginated(allGamesTile: allGamesTransition.tile),
            hasGames: homeShelf.itemCount(allGamesTile: allGamesTransition.tile) > 0,
            isSettingsFocused: isSettingsFocused,
            isActiveGameSelected: hooks.isActiveGameSelected(),
            hasActiveGame: activeRunningGame != nil,
            isAllGamesOpen: allGamesTransition.isOpen,
            canOpenAllGames: allGamesTransition.tile != nil,
            isAllGamesTileSelected: hooks.isAllGamesTileSelected(),
            glyphs: currentGlyphs,
            isControllerConnected: isControllerConnected
        ))
        hooks.activeGameBar().updateHints(glyphs: currentGlyphs, isControllerConnected: isControllerConnected)
        hooks.overlays().updateHints(glyphs: currentGlyphs, isControllerConnected: isControllerConnected)
    }
}
