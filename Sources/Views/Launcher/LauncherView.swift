import AppKit
import QuartzCore

final class LauncherView: NSView {
    private let ambientBackground = LauncherAmbientBackground()
    private let heroStage = HeroStageCoordinator()
    private let statusBar = LauncherStatusBarView()
    private let activeGameBar = ActiveGameBarView()
    private let homeShelf = HomeShelfCoordinator()
    private let allGamesTransition = AllGamesTransitionCoordinator()
    private let overlays = LauncherOverlayCoordinator()
    private let emptyStateView = LauncherEmptyStateView()
    private let footerView = LauncherFooterView()
    private let pageIndicator = PageIndicatorView()
    private var pageIndicatorVerticalConstraints: [NSLayoutConstraint] = []
    private var statusBarTrailingConstraint: NSLayoutConstraint?
    private var statusBarHeightConstraint: NSLayoutConstraint?
    private var activeBarLeadingConstraint: NSLayoutConstraint?
    private var emptyStateMaxWidthConstraint: NSLayoutConstraint?
    private weak var modalTopAnchorView: NSView?
    private var modalOverlayViews: [NSView] = []
    private var lastViewportScale: CGFloat = 1.0
    private var lastPlayedTimestamps: [String: Double] = [:]
    private var activeProfile: PlayerProfile = .defaultProfile()

    private lazy var topBarNavigator = makeTopBarNavigator()
    private lazy var chrome = makeChromeCoordinator()
    private lazy var navigation = makeNavigationController()
    private lazy var library = makeLibraryCoordinator()

    private func makeTopBarNavigator() -> LauncherTopBarNavigator {
        LauncherTopBarNavigator(
            activeGameBar: activeGameBar,
            isProfileFocused: { [weak self] in self?.chrome.isProfileFocused ?? false },
            setProfileFocused: { [weak self] focused in self?.chrome.setProfileFocused(focused) },
            onOpenProfile: { [weak self] in self?.onOpenProfileAction?() },
            isSettingsFocused: { [weak self] in self?.chrome.isSettingsFocused ?? false },
            setSettingsFocused: { [weak self] focused in self?.chrome.setSettingsFocused(focused) },
            onOpenSettings: { [weak self] in self?.onOpenSettingsAction?() }
        )
    }

    private func makeChromeCoordinator() -> LauncherChromeCoordinator {
        LauncherChromeCoordinator(
            hooks: LauncherChromeCoordinator.Hooks(
                ambientBackground: { [weak self] in self?.ambientBackground ?? LauncherAmbientBackground() },
                heroStage: { [weak self] in self?.heroStage ?? HeroStageCoordinator() },
                statusBar: { [weak self] in self?.statusBar ?? LauncherStatusBarView() },
                activeGameBar: { [weak self] in self?.activeGameBar ?? ActiveGameBarView() },
                homeShelf: { [weak self] in self?.homeShelf ?? HomeShelfCoordinator() },
                allGamesTransition: { [weak self] in self?.allGamesTransition ?? AllGamesTransitionCoordinator() },
                overlays: { [weak self] in self?.overlays ?? LauncherOverlayCoordinator() },
                emptyStateView: { [weak self] in self?.emptyStateView ?? LauncherEmptyStateView() },
                footerView: { [weak self] in self?.footerView ?? LauncherFooterView() },
                pageIndicator: { [weak self] in self?.pageIndicator ?? PageIndicatorView() },
                scrollController: { [weak self] in self?.scrollController ?? LauncherScrollController() },
                selectedGame: { [weak self] in self?.selectedGame },
                currentSelectedCard: { [weak self] in self?.currentSelectedCard },
                isAllGamesOpen: { [weak self] in self?.isAllGamesOpen ?? false },
                isAllGamesTileSelected: { [weak self] in self?.isAllGamesTileSelected ?? false },
                canOpenAllGames: { [weak self] in self?.canOpenAllGames ?? false },
                isActiveGameSelected: { [weak self] in self?.isActiveGameSelected ?? false },
                onRefreshHeroStage: { [weak self] animated in self?.library.refreshHeroStage(animated: animated) },
                onUpdateSelection: { [weak self] animated in self?.navigation.updateSelection(animated: animated) },
                onLayoutSubtreeIfNeeded: { [weak self] in self?.layoutSubtreeIfNeeded() }
            )
        )
    }

    private func makeNavigationController() -> LauncherNavigationController {
        LauncherNavigationController(
            hooks: LauncherNavigationController.Hooks(
                isModalOpen: { [weak self] in self?.isModalOpen ?? false },
                isAllGamesOpen: { [weak self] in self?.isAllGamesOpen ?? false },
                isAllGamesTransitioning: { [weak self] in self?.allGamesTransition.isTransitioning ?? false },
                isAllGamesTileSelected: { [weak self] in self?.isAllGamesTileSelected ?? false },
                homeItemCount: { [weak self] in self?.homeItemCount ?? 0 },
                selectedIndex: { [weak self] in self?.selectedIndex ?? 0 },
                setSelectedIndex: { [weak self] idx in self?.selectedIndex = idx },
                cards: { [weak self] in self?.cards ?? [] },
                allGamesTile: { [weak self] in self?.allGamesTile },
                allGamesStage: { [weak self] in self?.allGamesStage ?? AllGamesStageView() },
                homeShelf: { [weak self] in self?.homeShelf ?? HomeShelfCoordinator() },
                heroStage: { [weak self] in self?.heroStage ?? HeroStageCoordinator() },
                topBarNavigator: { [weak self] in
                    guard let self else {
                        return LauncherTopBarNavigator(
                            activeGameBar: ActiveGameBarView(),
                            isSettingsFocused: { false },
                            setSettingsFocused: { _ in },
                            onOpenSettings: {}
                        )
                    }
                    return topBarNavigator
                },
                selectedGame: { [weak self] in self?.selectedGame },
                lastControllerStatus: { [weak self] in self?.chrome.lastControllerStatus },
                onEnterAllGames: { [weak self] animated in self?.library.enterAllGames(animated: animated) },
                onExitAllGames: { [weak self] animated in self?.library.exitAllGames(animated: animated) },
                onRefreshHeroStage: { [weak self] animated in self?.library.refreshHeroStage(animated: animated) },
                onRefreshStatusLabel: { [weak self] in self?.chrome.refreshStatusLabel() },
                onRebuildFooter: { [weak self] in self?.chrome.rebuildFooter() },
                onUpdateAmbientColor: { [weak self] color, animated in
                    self?.chrome.updateAmbientColor(for: color, animated: animated)
                },
                isActiveGameSelected: { [weak self] in self?.isActiveGameSelected ?? false },
                onSelectionChanged: { [weak self] entry in self?.onSelectionChanged?(entry) },
                onCardActivated: { [weak self] in self?.onCardActivated?() },
                onGameOptions: { [weak self] in self?.onGameOptionsAction?() },
                onChooseFolder: { [weak self] in self?.onChooseFolderAction?() }
            )
        )
    }

    private func makeLibraryCoordinator() -> LauncherLibraryCoordinator {
        LauncherLibraryCoordinator(
            hooks: LauncherLibraryCoordinator.Hooks(
                homeShelf: { [weak self] in self?.homeShelf ?? HomeShelfCoordinator() },
                heroStage: { [weak self] in self?.heroStage ?? HeroStageCoordinator() },
                allGamesTransition: { [weak self] in self?.allGamesTransition ?? AllGamesTransitionCoordinator() },
                scrollController: { [weak self] in self?.scrollController ?? LauncherScrollController() },
                emptyStateView: { [weak self] in self?.emptyStateView ?? LauncherEmptyStateView() },
                pageIndicator: { [weak self] in self?.pageIndicator ?? PageIndicatorView() },
                activeRunningGame: { [weak self] in self?.chrome.activeRunningGame },
                isActiveGamePaused: { [weak self] in self?.chrome.isActiveGamePaused ?? false },
                lastPlayedTimestamps: { [weak self] in self?.lastPlayedTimestamps ?? [:] },
                setLastPlayedTimestamps: { [weak self] timestamps in self?.lastPlayedTimestamps = timestamps },
                backgroundStyle: { [weak self] in self?.chrome.backgroundStyle ?? .dynamic },
                currentGlyphs: { [weak self] in self?.chrome.currentGlyphs ?? ControllerGlyphs() },
                isControllerConnected: { [weak self] in self?.chrome.isControllerConnected ?? false },
                isSettingsFocused: { [weak self] in self?.chrome.isSettingsFocused ?? false },
                setSettingsFocused: { [weak self] focused in self?.chrome.setSettingsFocused(focused) },
                isAllGamesTileSelected: { [weak self] in self?.isAllGamesTileSelected ?? false },
                selectedGame: { [weak self] in self?.selectedGame },
                onSelectIndex: { [weak self] idx in self?.navigation.applyNewSelection(idx) },
                onUpdateSelection: { [weak self] animated in self?.navigation.updateSelection(animated: animated) },
                onUpdateAmbientColor: { [weak self] color, animated in
                    self?.chrome.updateAmbientColor(for: color, animated: animated)
                },
                onUpdateCardActiveBadges: { [weak self] in self?.chrome.updateCardActiveBadges() },
                onLayoutGrid: { [weak self] in _ = self?.layoutGrid() },
                onRebuildFooter: { [weak self] in self?.chrome.rebuildFooter() },
                onRefreshStatusLabel: { [weak self] in self?.chrome.refreshStatusLabel() },
                onSelectionChanged: { [weak self] entry in self?.onSelectionChanged?(entry) },
                onCardActivated: { [weak self] in self?.onCardActivated?() },
                onGameOptions: { [weak self] in self?.onGameOptionsAction?() }
            )
        )
    }

    private var scrollController: LauncherScrollController {
        homeShelf.scrollController
    }

    private var cards: [GameCardView] {
        homeShelf.cards
    }

    var selectedIndex: Int {
        get { homeShelf.selectedIndex }
        set { homeShelf.selectedIndex = newValue }
    }

    var isAllGamesOpen: Bool {
        allGamesTransition.isOpen
    }

    var canOpenAllGames: Bool {
        allGamesTile != nil
    }

    private var allGamesStage: AllGamesStageView {
        allGamesTransition.stage
    }

    private var allGamesTile: AllGamesCardView? {
        allGamesTransition.tile
    }

    private var homeItemCount: Int {
        homeShelf.itemCount(allGamesTile: allGamesTile)
    }

    var isAllGamesTileSelected: Bool {
        homeShelf.isAllGamesTileSelected(allGamesTile: allGamesTile)
    }

    var isModalOpen: Bool {
        heroStage.isModalOpen
    }

    var selectedGame: GameEntry? {
        isAllGamesOpen ? allGamesStage.selectedGame
            : (cards.indices.contains(selectedIndex) ? cards[selectedIndex].entry : nil)
    }

    private var currentSelectedCard: GameCardView? {
        isAllGamesOpen ? allGamesStage.selectedCard
            : (cards.indices.contains(selectedIndex) ? cards[selectedIndex] : nil)
    }

    var selectedGameIcon: NSImage? {
        currentSelectedCard?.currentImage
    }

    var isActiveGameSelected: Bool {
        guard let activeRunningGame = chrome.activeRunningGame, let selectedGame else { return false }
        return LauncherState.key(for: activeRunningGame) == LauncherState.key(for: selectedGame)
    }

    var onSelectionChanged: ((GameEntry) -> Void)?
    var onCardActivated: (() -> Void)?
    var onGameOptionsAction: (() -> Void)?
    var onRescanAction: (() -> Void)?
    var onToggleSortAction: (() -> Void)?
    var onToggleViewAction: (() -> Void)?
    var onOpenSettingsAction: (() -> Void)?
    var onOpenProfileAction: (() -> Void)?
    var onChooseFolderAction: (() -> Void)?
    var onQuitAction: (() -> Void)?
    var onConfirmQuitAction: (() -> Void)?
    var onCancelQuitAction: (() -> Void)?
    var onCancelLaunchAction: (() -> Void)?
    var onResumeActiveGameAction: (() -> Void)?
    var onQuitActiveGameAction: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        wantsLayer = true
        layer?.backgroundColor = Theme.background.cgColor
        layer?.masksToBounds = true
        layer?.insertSublayer(ambientBackground, at: 0)

        heroStage.install(in: self, scrollView: scrollController.scrollView, footerView: footerView)
        scrollController.scrollView.onScrollWheel = { [weak self] event in
            self?.navigation.handleScrollWheel(event)
        }
        statusBar.onOpenSettings = { [weak self] in self?.onOpenSettingsAction?() }
        statusBar.onOpenProfile = { [weak self] in self?.onOpenProfileAction?() }
        statusBar.onNotificationExpandedChanged = { [weak self] expanded in
            guard let self else { return }
            activeGameBar.setTemporarilyHidden(expanded)
            setProfilePillElevated(expanded)
        }
        statusBar.profileAvatarButton.isPresentedOverModal = { [weak self] in
            guard let self else { return false }
            return isAnyModalOverlayVisible
        }
        addSubview(statusBar)
        statusBar.installProfilePill(in: self)
        activeGameBar.onResume = { [weak self] in self?.onResumeActiveGameAction?() }
        activeGameBar.onQuit = { [weak self] in self?.onQuitActiveGameAction?() }
        addSubview(activeGameBar)

        emptyStateView.onChooseFolder = { [weak self] in self?.onChooseFolderAction?() }
        emptyStateView.onOpenSettings = { [weak self] in self?.onOpenSettingsAction?() }
        emptyStateView.onRescan = { [weak self] in self?.onRescanAction?() }
        addSubview(emptyStateView)

        setupFooterAndHero()
        homeShelf.install(in: self, statusBar: statusBar, footerView: footerView)
        addSubview(heroStage.detailsView, positioned: .above, relativeTo: scrollController.scrollView)
        allGamesTransition.install(
            in: self,
            scrollView: scrollController.scrollView,
            belowView: statusBar,
            onStageSelectionChanged: { [weak self] entry in
                guard let self else { return }
                chrome.updateAmbientColor(for: allGamesStage.selectedCard?.currentAverageColor, animated: true)
                chrome.refreshStatusLabel()
                onSelectionChanged?(entry)
            },
            onCardActivated: { [weak self] in self?.onCardActivated?() },
            onActivateAllGames: { [weak self] in self?.library.enterAllGames(animated: true) },
            onGameOptions: { [weak self] in self?.onGameOptionsAction?() }
        )

        overlays.onCancelLaunch = { [weak self] in self?.onCancelLaunchAction?() }
        overlays.onConfirmQuit = { [weak self] in self?.onConfirmQuitAction?() }
        overlays.onCancelQuit = { [weak self] in self?.onCancelQuitAction?() }

        let activeBarCenterY = activeGameBar.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor)
        activeBarCenterY.priority = .defaultHigh
        let statusTrailing = statusBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -48)
        let statusHeight = statusBar.heightAnchor.constraint(equalToConstant: 82)
        let activeBarLeading = activeGameBar.leadingAnchor.constraint(
            equalTo: leadingAnchor, constant: 48 + statusBar.idleProfilePillWidth + 16
        )
        let emptyMaxWidth = emptyStateView.widthAnchor.constraint(lessThanOrEqualToConstant: 900)
        statusBarTrailingConstraint = statusTrailing
        statusBarHeightConstraint = statusHeight
        activeBarLeadingConstraint = activeBarLeading
        emptyStateMaxWidthConstraint = emptyMaxWidth

        NSLayoutConstraint.activate([
            statusBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            statusTrailing,
            statusBar.topAnchor.constraint(equalTo: topAnchor),
            statusHeight,

            activeBarLeading,
            activeBarCenterY,
            activeGameBar.topAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.topAnchor, constant: 12),

            emptyStateView.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyStateView.centerYAnchor.constraint(equalTo: centerYAnchor),
            emptyMaxWidth,

            footerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            footerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            footerView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        pageIndicatorVerticalConstraints = [
            pageIndicator.centerXAnchor.constraint(equalTo: scrollController.scrollTrack.centerXAnchor),
            pageIndicator.centerYAnchor.constraint(equalTo: scrollController.scrollView.centerYAnchor),
        ]
        NSLayoutConstraint.activate(pageIndicatorVerticalConstraints)

        chrome.rebuildFooter()
        chrome.refreshStatusLabel()
    }

    private func setupFooterAndHero() {
        heroStage.bindCallbacks(
            onPlay: { [weak self] in self?.handlePrimaryConfirm() },
            onOptions: { [weak self] in self?.onGameOptionsAction?() },
            onOpenDescription: { [weak self] in
                guard let self else { return }
                heroStage.openDescriptionModal(
                    entry: selectedGame, isHero: !isAllGamesTileSelected, status: chrome.lastControllerStatus
                )
            },
            onOpenScreenshot: { [weak self] index in
                guard let self else { return }
                heroStage.openScreenshotLightbox(
                    at: index, isHero: !isAllGamesTileSelected, status: chrome.lastControllerStatus
                )
            },
            onNeedsAmbientFallback: { [weak self] animated in
                guard let self else { return }
                let avg = cards.indices.contains(selectedIndex) ? cards[selectedIndex].currentAverageColor : nil
                chrome.updateAmbientColor(for: avg, animated: animated)
            },
            onFooterNeedsRebuild: { [weak self] in self?.chrome.rebuildFooter() },
            selectedArtworkKey: { [weak self] in self?.selectedGame.map { GameArtworkKey.sanitized(for: $0) } },
            isHeroLayout: { [weak self] in !(self?.isAllGamesOpen ?? true) }
        )

        footerView.onToggleSort = { [weak self] in self?.onToggleSortAction?() }
        footerView.onToggleView = { [weak self] in self?.onToggleViewAction?() }
        footerView.onPrimaryConfirm = { [weak self] in self?.handlePrimaryConfirm() }
        footerView.onSecondaryBack = { [weak self] in _ = self?.handleSecondaryBack() }
        footerView.onCardActivated = { [weak self] in self?.onCardActivated?() }
        footerView.onGameOptions = { [weak self] in self?.onGameOptionsAction?() }
        footerView.onQuitActiveGame = { [weak self] in self?.onQuitActiveGameAction?() }
        footerView.onPageForward = { [weak self] in self?.pageSelection(1) }
        footerView.onSelectPage = { [weak self] page in self?.navigation.jumpToPage(page) }
        footerView.onQuit = { [weak self] in self?.onQuitAction?() }
        addSubview(footerView)

        pageIndicator.translatesAutoresizingMaskIntoConstraints = false
        pageIndicator.isHidden = true
        pageIndicator.onSelectPage = { [weak self] page in self?.navigation.jumpToPage(page) }
        addSubview(pageIndicator)

        overlays.install(in: self)
        heroStage.installModals(in: self)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ambientBackground.frame = bounds
        CATransaction.commit()
        let scale = UIScale.factor(for: bounds.size)
        if abs(scale - lastViewportScale) > 0.01 {
            lastViewportScale = scale
            statusBarTrailingConstraint?.constant = -round(48 * scale)
            statusBarHeightConstraint?.constant = round(82 * scale)
            emptyStateMaxWidthConstraint?.constant = round(900 * scale)
        }
        activeGameBar.updateLayout(for: bounds.size)
        statusBar.updateLayout(for: bounds.size)
        updateActiveBarAnchor()
        heroStage.detailsView.updateLayout(for: bounds.size)
        footerView.updateLayout(for: bounds.size)
        allGamesTransition.sideLabelView.updateLayout(for: bounds.size)
        allGamesTransition.stage.updateLayout(for: bounds.size)
        pageIndicator.updateScale(scale)
        emptyStateView.updateLayout(for: bounds.size)
        if layoutGrid() {
            needsLayout = true
            super.layout()
        }
    }

    @discardableResult
    private func layoutGrid() -> Bool {
        homeShelf.layoutGrid(
            allGamesTile: allGamesTile,
            heroStage: heroStage,
            onAllGamesLabelAnchor: { [weak self] leadingX, centerY in
                self?.allGamesTransition.updateSideLabelAnchor(leadingX: leadingX, centerY: centerY)
            },
            onSelectionUpdated: { [weak self] in
                self?.navigation.updateSelection(animated: false)
            }
        )
    }

    // MARK: - Public Forwarding API

    func setGames(
        _ games: [GameEntry], config: LauncherConfig, selectedKey: String?, sortMode: SortMode, gridLayout: GridLayout
    ) {
        chrome.sortMode = sortMode
        chrome.gridLayout = gridLayout.normalized()
        library.setGames(games, config: config, selectedKey: selectedKey, sortMode: sortMode, gridLayout: gridLayout)
    }

    func resetHomeToFirstSlot() {
        library.resetHomeToFirstSlot()
    }

    func enterAllGames(animated: Bool) {
        library.enterAllGames(animated: animated)
    }

    func exitAllGames(animated: Bool, restoreFocusToAllGames: Bool? = nil) {
        library.exitAllGames(animated: animated, restoreFocusToAllGames: restoreFocusToAllGames)
    }

    func setOnlineMetadataEnabled(_ enabled: Bool) {
        library.setOnlineMetadataEnabled(enabled)
    }

    func setHeroBackdropEnabled(_ enabled: Bool) {
        library.setHeroBackdropEnabled(enabled)
    }

    func resolveInitialHeroBackdropIfNeeded() {
        library.resolveInitialHeroBackdropIfNeeded()
    }

    func updateMetadata(_ metadata: [String: GameMetadata]) {
        library.updateMetadata(metadata)
    }

    func applyRefreshedMetadata(_ metadata: [String: GameMetadata]) {
        library.applyRefreshedMetadata(metadata)
    }

    func updateLastPlayed(_ lastPlayed: [String: Double], playTime: [String: Double]? = nil, reorderShelf: Bool = false) {
        library.updateLastPlayed(lastPlayed, playTime: playTime, reorderShelf: reorderShelf)
    }

    func clearMetadata() {
        library.clearMetadata()
    }

    func handlePrimaryConfirm() {
        navigation.handlePrimaryConfirm()
    }

    func handleSecondaryBack() -> Bool {
        navigation.handleSecondaryBack()
    }

    func moveSelection(_ dir: NavDirection, isRepeat: Bool = false) {
        navigation.moveSelection(dir, isRepeat: isRepeat)
    }

    func pageSelection(_ deltaPages: Int) {
        navigation.pageSelection(deltaPages)
    }

    func selectGame(_ game: GameEntry) {
        navigation.selectGame(game)
    }

    func playLaunchPressIn() {
        navigation.playLaunchPressIn()
    }

    func jumpToEdge(top: Bool) {
        navigation.jumpToEdge(top: top)
    }

    func setQuitPromptVisible(_ visible: Bool, title: String = "Quit nxLaunch?", confirmTitle: String = "Quit") {
        overlays.setQuitPromptVisible(
            visible, title: title, confirmTitle: confirmTitle,
            glyphs: chrome.currentGlyphs, isControllerConnected: chrome.isControllerConnected
        )
    }

    func setSwitchPromptVisible(runningGame: GameEntry?, nextGame: GameEntry?) {
        guard let runningGame, let nextGame else { overlays.setQuitPromptVisible(false); return }
        overlays.setQuitPromptVisible(
            true, title: "Quit \(runningGame.title) and launch \(nextGame.title)?",
            confirmTitle: "Switch Game", cancelTitle: "Cancel",
            glyphs: chrome.currentGlyphs, isControllerConnected: chrome.isControllerConnected
        )
    }

    func setRestartForProfilePromptVisible(
        game: GameEntry?,
        fromProfileName: String?,
        toProfileName: String?
    ) {
        guard let game, let toProfileName else { overlays.setQuitPromptVisible(false); return }
        let subtitle = if let fromProfileName, !fromProfileName.isEmpty {
            "Running as \(fromProfileName). Restarting as \(toProfileName) loses unsaved progress."
        } else {
            "Restarting as \(toProfileName) loses unsaved progress."
        }
        overlays.setQuitPromptVisible(
            true,
            title: "Restart \(game.title)?",
            subtitle: subtitle,
            confirmTitle: "Restart",
            cancelTitle: "Cancel",
            glyphs: chrome.currentGlyphs,
            isControllerConnected: chrome.isControllerConnected
        )
    }

    func setActiveGameBar(_ game: GameEntry?, isPaused: Bool = false) {
        chrome.setActiveGameBar(game, isPaused: isPaused)
    }

    func pulseStatusBadge() {
        footerView.pulseStatusBadge()
    }

    func updateControllerStatus(_ status: ControllerStatus, sortMode: SortMode, gridLayout: GridLayout) {
        chrome.updateControllerStatus(status, sortMode: sortMode, gridLayout: gridLayout)
    }

    func setBatteryDisplayMode(_ mode: BatteryDisplayMode) {
        chrome.setBatteryDisplayMode(mode)
    }

    func setLaunchingGame(_ game: GameEntry?) {
        chrome.setLaunchingGame(game, profile: activeProfile)
    }

    func fadeLaunchContentToBlack() {
        overlays.fadeLaunchContentToBlack()
    }

    func setModalTopAnchor(_ view: NSView) {
        modalTopAnchorView = view
    }

    func setModalOverlays(_ views: [NSView]) {
        modalOverlayViews = views
    }

    private var isAnyModalOverlayVisible: Bool {
        modalOverlayViews.contains { !$0.isHidden && $0.alphaValue > 0.01 }
    }

    func setStartupProfileVisible(_ visible: Bool) {
        statusBar.setProfileVisible(!visible)
        if visible {
            statusBar.clearNotifications(animated: false)
            setProfilePillElevated(false)
        }
    }

    private func setProfilePillElevated(_ elevated: Bool) {
        let pill = statusBar.profileAvatarButton
        if elevated, let modalTopAnchorView {
            addSubview(pill, positioned: .above, relativeTo: modalTopAnchorView)
        } else {
            addSubview(pill, positioned: .above, relativeTo: statusBar)
        }
    }

    private func updateActiveBarAnchor() {
        let scale = lastViewportScale
        activeBarLeadingConstraint?.constant = round(48 * scale) + statusBar.idleProfilePillWidth + round(16 * scale)
    }

    func setScanning(_ scanning: Bool) {
        statusBar.setScanningNotification(scanning)
    }

    func showToast(_ message: String, symbol: String? = nil, style: ToastStyle = .info, duration: TimeInterval = 2.6) {
        statusBar.showNotification(message, symbol: symbol, style: style, duration: duration)
    }

    func showProfileToast(_ message: String, profile: PlayerProfile, duration: TimeInterval = 2.6) {
        statusBar.showProfileNotification(message, profile: profile, duration: duration)
    }

    func setStatusMessage(_ msg: String?) {
        if let msg, !msg.isEmpty {
            statusBar.showNotification(msg, symbol: "exclamationmark.triangle.fill", style: .error, duration: 3.4)
        } else {
            statusBar.dismissNotification()
        }
    }

    func setBackgroundStyle(_ style: LauncherBackgroundStyle, animated: Bool) {
        chrome.setBackgroundStyle(style, animated: animated)
    }

    func releaseIconCaches() {
        chrome.releaseIconCaches()
    }

    func reloadIconCaches() {
        chrome.reloadIconCaches()
    }

    /// Re-renders every surface showing `game` after its custom artwork changes (cards, hero, ambient).
    func reloadArtwork(for game: GameEntry) {
        chrome.reloadArtwork(for: game)
    }

    func screensaverItems(libraryStore: LibraryStore) -> [ScreensaverGameItem] {
        homeShelf.screensaverItems(
            state: libraryStore.state,
            library: libraryStore.visibleGames(for: activeProfile),
            profileSlot: activeProfile.slot
        )
    }

    func pauseClock() {
        statusBar.pauseClock()
    }

    func resumeClock() {
        statusBar.resumeClock()
    }

    func clearSettingsFocus() {
        chrome.setSettingsFocused(false)
    }

    func setActiveProfile(_ profile: PlayerProfile) {
        activeProfile = profile
        statusBar.setProfile(profile)
        updateActiveBarAnchor()
    }

    func animateProfileSwitch() {
        statusBar.pulseProfileBadge()
        let contentView: NSView = isAllGamesOpen ? allGamesStage : scrollController.scrollView
        contentView.alphaValue = 0.35
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            contentView.animator().alphaValue = 1
        }
    }

    func clearProfileFocus() {
        chrome.setProfileFocused(false)
    }
}
