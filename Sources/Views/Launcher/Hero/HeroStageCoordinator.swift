import AppKit
import QuartzCore

enum HeroFocusZone: Equatable {
    case actions(Int)
    case readMore
    case screenshots(Int)
}

@MainActor
final class HeroStageCoordinator {
    let backdropView = HeroBackdropView()
    let detailsView = HeroDetailsView()
    private let mediaLoader = HeroMediaLoader()
    private let modalPresenter = HeroModalPresenter()

    var screenshotLightbox: ScreenshotLightboxView {
        modalPresenter.screenshotLightbox
    }

    var descriptionModal: DescriptionModalView {
        modalPresenter.descriptionModal
    }

    var detailsLeadingConstraint: NSLayoutConstraint?
    var detailsTopConstraint: NSLayoutConstraint?
    var detailsConstraints: [NSLayoutConstraint] = []
    var detailsRestingTop: CGFloat = 260

    private(set) var isExpanded = false
    private(set) var focusZone: HeroFocusZone?
    private(set) var activeScreenshots: [NSImage] = []
    private var activeTotalScreenshotCount = 0
    private var activeTitleID: String? {
        didSet {
            if activeTitleID == nil {
                activeArtworkKey = nil
            }
        }
    }

    private var activeArtworkKey: String?

    var metadataByTitleID: [String: GameMetadata] = [:]
    var lastPlayedByKey: [String: Double] = [:]
    var playTimeByKey: [String: Double] = [:]
    var onlineMetadataEnabled = true
    var backdropEnabled = true
    var awaitingInitialBackdrop = true
    var lastNavDirection: CGFloat = 0

    var isModalOpen: Bool {
        modalPresenter.isModalOpen
    }

    var hasActiveArtworkTask: Bool {
        mediaLoader.hasActiveArtworkTask
    }

    var onNeedsAmbientFallback: ((_ animated: Bool) -> Void)?
    var onFooterNeedsRebuild: (() -> Void)?

    func install(in host: NSView, scrollView: NSView, footerView: NSView) {
        backdropView.frame = host.bounds
        host.addSubview(backdropView)

        detailsView.isHidden = true
        detailsView.setContentHuggingPriority(.required, for: .vertical)
        host.addSubview(detailsView)

        let heroLeading = detailsView.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 56)
        let heroTop = detailsView.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 260)
        let heroTrailing = detailsView.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -48)
        let heroBottom = detailsView.bottomAnchor.constraint(lessThanOrEqualTo: footerView.topAnchor, constant: -20)
        heroBottom.priority = .defaultHigh
        detailsLeadingConstraint = heroLeading
        detailsTopConstraint = heroTop
        detailsConstraints = [heroLeading, heroTop, heroTrailing, heroBottom]
    }

    func installModals(in host: NSView) {
        modalPresenter.install(in: host)
    }

    func bindCallbacks(
        onPlay: @escaping () -> Void,
        onOptions: @escaping () -> Void,
        onOpenDescription: @escaping () -> Void,
        onOpenScreenshot: @escaping (Int) -> Void,
        onNeedsAmbientFallback: @escaping (Bool) -> Void,
        onFooterNeedsRebuild: @escaping () -> Void,
        selectedArtworkKey: @escaping () -> String?,
        isHeroLayout: @escaping () -> Bool
    ) {
        detailsView.onPlay = onPlay
        detailsView.onOptions = onOptions
        detailsView.onOpenDescription = onOpenDescription
        detailsView.onOpenScreenshot = onOpenScreenshot
        self.onNeedsAmbientFallback = onNeedsAmbientFallback
        self.onFooterNeedsRebuild = onFooterNeedsRebuild
        currentSelectedArtworkKeyProvider = selectedArtworkKey
        isHeroLayoutProvider = isHeroLayout
        screenshotLightbox.onClose = { [weak self] in self?.closeScreenshotLightbox() }
        descriptionModal.onClose = { [weak self] in self?.closeDescriptionModal() }
    }

    func cancelTasks() {
        mediaLoader.cancelAllTasks()
    }

    func setAllGamesPool(_ games: [GameEntry]) {
        mediaLoader.setAllGamesPool(
            games,
            backdropEnabled: backdropEnabled,
            isHeroLayout: { [weak self] in self?.isHeroLayoutProvider?() == true },
            currentSelectedTitleID: { [weak self] in self?.currentSelectedArtworkKeyProvider?() },
            onMosaicReady: { [weak self] image, useScrim, direction in
                self?.backdropView.setVisible(
                    true, image: image, animated: true, direction: direction, useScrim: useScrim
                )
            }
        )
    }

    func resetActiveTitle() {
        activeTitleID = nil
    }

    func mergeMetadata(_ metadata: [String: GameMetadata], resetActive: Bool) {
        for (key, value) in metadata {
            metadataByTitleID[key.uppercased()] = value
        }
        if resetActive {
            activeTitleID = nil
        }
    }

    func clearAll(cards: [GameCardView]) {
        metadataByTitleID.removeAll()
        activeTitleID = nil
        detailsView.clearImages()
        backdropView.setVisible(false, image: nil, animated: false)
        collapseDeepDive(cards: cards, selectedIndex: 0, animated: false)
    }

    func releaseCaches(cards: [GameCardView]) {
        cancelTasks()
        mediaLoader.releaseOverrideCache()
        activeTitleID = nil
        activeScreenshots = []
        activeTotalScreenshotCount = 0
        collapseDeepDive(cards: cards, selectedIndex: 0, animated: false)
        modalPresenter.dismissAll()
        detailsView.clearImages()
        backdropView.setVisible(false, image: nil, animated: false)
    }

    func refresh(
        isHero: Bool,
        isAllGamesTileSelected: Bool = false,
        selectedGame: GameEntry?,
        cards: [GameCardView],
        selectedIndex: Int,
        animated: Bool
    ) {
        if isHero, isAllGamesTileSelected {
            if awaitingInitialBackdrop {
                awaitingInitialBackdrop = false
                onNeedsAmbientFallback?(animated)
            }
            mediaLoader.cancelArtworkTask()
            activeTitleID = nil
            activeScreenshots = []
            activeTotalScreenshotCount = 0
            collapseDeepDive(cards: cards, selectedIndex: selectedIndex, animated: false)
            NSLayoutConstraint.deactivate(detailsConstraints)
            detailsView.isHidden = true
            detailsView.clearImages()
            let navDir = lastNavDirection
            lastNavDirection = 0
            if let image = mediaLoader.cachedMosaic(backdropEnabled: backdropEnabled) {
                backdropView.setVisible(
                    true, image: image, animated: animated, direction: navDir, useScrim: backdropEnabled
                )
            } else {
                backdropView.setVisible(false, image: nil, animated: animated)
                mediaLoader.prewarmMosaicIfNeeded(
                    backdropEnabled: backdropEnabled,
                    direction: navDir,
                    isHeroLayout: { [weak self] in self?.isHeroLayoutProvider?() == true },
                    currentSelectedTitleID: { [weak self] in self?.currentSelectedArtworkKeyProvider?() },
                    onReady: { [weak self] image, useScrim, direction in
                        self?.backdropView.setVisible(
                            true, image: image, animated: true, direction: direction, useScrim: useScrim
                        )
                    }
                )
            }
            return
        }
        guard isHero, let entry = selectedGame else {
            if !cards.isEmpty, !isHero, awaitingInitialBackdrop {
                awaitingInitialBackdrop = false
                onNeedsAmbientFallback?(animated)
            }
            cancelTasks()
            activeTitleID = nil
            activeScreenshots = []
            activeTotalScreenshotCount = 0
            collapseDeepDive(cards: cards, selectedIndex: selectedIndex, animated: false)
            NSLayoutConstraint.deactivate(detailsConstraints)
            detailsView.isHidden = true
            detailsView.clearImages()
            backdropView.setVisible(false, image: nil, animated: animated)
            return
        }
        detailsTopConstraint?.constant = detailsRestingTop
        NSLayoutConstraint.activate(detailsConstraints)

        let titleID = entry.titleID.uppercased()
        let meta = (onlineMetadataEnabled && !titleID.isEmpty) ? metadataByTitleID[titleID] : nil
        let fallbackSub: String? = onlineMetadataEnabled ? (titleID.isEmpty ? entry.bundleID : "Title ID \(titleID)") : nil
        let key = LauncherState.key(for: entry)
        let lastPlayedText = onlineMetadataEnabled ? LauncherState.formattedLastPlayed(timestamp: lastPlayedByKey[key]) : nil
        let playTimeText = onlineMetadataEnabled ? LauncherState.formattedPlayTime(seconds: playTimeByKey[key]) : nil
        let navDir = lastNavDirection
        lastNavDirection = 0
        let artworkKey = GameArtworkKey.sanitized(for: entry)
        detailsView.configure(
            title: entry.title,
            metadata: meta,
            fallbackSubtitle: fallbackSub,
            lastPlayedText: lastPlayedText,
            playTimeText: playTimeText,
            showActions: onlineMetadataEnabled,
            transitionDirection: animated ? navDir : 0
        )
        detailsView.setLogo(mediaLoader.cachedLogo(forGameKey: artworkKey))
        detailsView.isHidden = false

        if titleID.isEmpty {
            // No eShop metadata to wait for; only local artwork overrides can supply a backdrop/logo.
            if awaitingInitialBackdrop {
                awaitingInitialBackdrop = false
                onNeedsAmbientFallback?(animated)
            }
        } else if awaitingInitialBackdrop, meta == nil {
            return
        }

        if activeArtworkKey == artworkKey, !backdropEnabled || backdropView.isBackdropVisibleAndLoaded {
            return
        }

        collapseDeepDive(cards: cards, selectedIndex: selectedIndex, animated: false)
        activeScreenshots = []
        activeTotalScreenshotCount = 0
        if titleID.isEmpty {
            activeTitleID = nil
            detailsView.clearImages()
        }
        mediaLoader.loadArtwork(
            for: entry,
            allowNetwork: onlineMetadataEnabled,
            animated: animated,
            onLoaded: { [weak self] artwork in
                self?.finishArtworkLoad(
                    artwork: artwork,
                    titleID: titleID,
                    artworkKey: artworkKey,
                    meta: meta,
                    navDir: navDir
                )
            }
        )
    }

    /// Returns `GameArtworkKey.sanitized(for:)` of the selected game, or `nil` when no game is selected.
    var currentSelectedArtworkKeyProvider: (() -> String?)?
    var isHeroLayoutProvider: (() -> Bool)?

    /// Forces the hero to re-resolve background/logo overrides after the user edits a game's artwork.
    func invalidateArtwork(forGameKey gameKey: String) {
        mediaLoader.invalidateOverrides(forGameKey: gameKey)
        if activeArtworkKey == gameKey {
            activeArtworkKey = nil
        }
    }

    private func finishArtworkLoad(
        artwork: HeroArtwork,
        titleID: String,
        artworkKey: String,
        meta: GameMetadata?,
        navDir: CGFloat
    ) {
        guard isHeroLayoutProvider?() == true,
              currentSelectedArtworkKeyProvider?() == artworkKey
        else { return }
        activeTitleID = titleID.isEmpty ? nil : titleID
        activeArtworkKey = artworkKey
        detailsView.setLogo(artwork.logo)
        let visibleScreenshots = onlineMetadataEnabled ? artwork.screenshots : []
        activeScreenshots = visibleScreenshots
        let totalCount = onlineMetadataEnabled ? max(artwork.screenshots.count, meta?.screenshotURLs.count ?? 0) : 0
        activeTotalScreenshotCount = totalCount
        detailsView.setScreenshots(visibleScreenshots, totalCount: totalCount)
        detailsView.needsLayout = true
        detailsView.superview?.needsLayout = true
        let wasAwaitingInitial = awaitingInitialBackdrop
        awaitingInitialBackdrop = false
        let showBackdrop = backdropEnabled && artwork.banner != nil
        backdropView.setVisible(
            showBackdrop,
            image: showBackdrop ? artwork.banner : nil,
            animated: true,
            direction: navDir
        )
        if wasAwaitingInitial, !showBackdrop {
            onNeedsAmbientFallback?(true)
        }
    }

    func setFocusZone(_ zone: HeroFocusZone?) {
        focusZone = zone
        switch zone {
        case let .actions(idx):
            detailsView.setFocusedAction(idx)
            detailsView.setFocusedReadMore(false)
            detailsView.setFocusedScreenshot(nil)
        case .readMore:
            detailsView.setFocusedAction(nil)
            detailsView.setFocusedReadMore(true)
            detailsView.setFocusedScreenshot(nil)
        case let .screenshots(idx):
            detailsView.setFocusedAction(nil)
            detailsView.setFocusedReadMore(false)
            detailsView.setFocusedScreenshot(idx)
        case nil:
            detailsView.setFocusedAction(nil)
            detailsView.setFocusedReadMore(false)
            detailsView.setFocusedScreenshot(nil)
        }
        if isExpanded {
            onFooterNeedsRebuild?()
        }
    }

    func expandDeepDive(cards: [GameCardView], selectedIndex: Int, animated: Bool) {
        guard onlineMetadataEnabled, !isExpanded else { return }
        isExpanded = true
        setFocusZone(.actions(0))
        detailsTopConstraint?.constant = detailsRestingTop

        let apply = {
            for (i, card) in cards.enumerated() {
                card.alphaValue = (i == selectedIndex) ? 1.0 : 0.22
            }
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.allowsImplicitAnimation = true
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                apply()
            }
        } else {
            apply()
        }
        onFooterNeedsRebuild?()
    }

    func collapseDeepDive(cards: [GameCardView], selectedIndex _: Int, animated: Bool) {
        let hasDimmedCards = cards.contains { $0.alphaValue < 0.99 }
        guard isExpanded || focusZone != nil || hasDimmedCards else { return }
        isExpanded = false
        setFocusZone(nil)
        detailsTopConstraint?.constant = detailsRestingTop

        let apply = {
            for card in cards {
                card.alphaValue = 1.0
            }
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.allowsImplicitAnimation = true
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                apply()
            }
        } else {
            apply()
        }
        onFooterNeedsRebuild?()
    }

    func handleExpandedNavigation(_ dir: NavDirection, cards: [GameCardView], selectedIndex: Int) {
        switch (focusZone, dir) {
        case (.actions, .up), (nil, .up):
            collapseDeepDive(cards: cards, selectedIndex: selectedIndex, animated: true)
            SoundFX.play(.hover)
            Haptics.play(.tick)
        case let (.actions(idx), .left):
            if idx > 0 {
                setFocusZone(.actions(idx - 1))
                SoundFX.play(.hover)
                Haptics.play(.tick)
            } else {
                SoundFX.play(.blocked)
                Haptics.play(.bump)
            }
        case let (.actions(idx), .right):
            let maxIdx = detailsView.isOptionsButtonVisible ? 1 : 0
            if idx < maxIdx {
                setFocusZone(.actions(idx + 1))
                SoundFX.play(.hover)
                Haptics.play(.tick)
            } else {
                SoundFX.play(.blocked)
                Haptics.play(.bump)
            }
        case (.actions, .down):
            if detailsView.hasReadMore {
                setFocusZone(.readMore)
                SoundFX.play(.hover)
                Haptics.play(.tick)
            } else if !activeScreenshots.isEmpty {
                setFocusZone(.screenshots(0))
                SoundFX.play(.hover)
                Haptics.play(.tick)
            } else {
                SoundFX.play(.blocked)
                Haptics.play(.bump)
            }
        case (.readMore, .up):
            setFocusZone(.actions(0))
            SoundFX.play(.hover)
            Haptics.play(.tick)
        case (.readMore, .down):
            if !activeScreenshots.isEmpty {
                setFocusZone(.screenshots(0))
                SoundFX.play(.hover)
                Haptics.play(.tick)
            } else {
                SoundFX.play(.blocked)
                Haptics.play(.bump)
            }
        case (.readMore, .left), (.readMore, .right):
            break
        case (.screenshots, .up):
            setFocusZone(detailsView.hasReadMore ? .readMore : .actions(0))
            SoundFX.play(.hover)
            Haptics.play(.tick)
        case (.screenshots, .left):
            stepFocusedScreenshot(-1)
        case (.screenshots, .right):
            stepFocusedScreenshot(1)
        case (.screenshots, .down), (nil, .left), (nil, .right), (nil, .down):
            break
        }
    }

    private func stepFocusedScreenshot(_ delta: Int) {
        guard !activeScreenshots.isEmpty else {
            SoundFX.play(.blocked)
            Haptics.play(.bump)
            return
        }
        let current: Int = if case let .screenshots(idx) = focusZone {
            idx
        } else {
            0
        }
        let next = current + delta
        guard next >= 0, next < activeScreenshots.count else {
            SoundFX.play(.blocked)
            Haptics.play(.bump)
            return
        }
        setFocusZone(.screenshots(next))
        SoundFX.play(.hover)
        Haptics.play(.tick)
    }

    func openDescriptionModal(entry: GameEntry?, isHero: Bool, status: ControllerStatus?) {
        guard let entry else { return }
        let titleID = entry.titleID.uppercased()
        guard let desc = metadataByTitleID[titleID]?.cleanDescription, !desc.isEmpty else { return }
        if isHero, isExpanded {
            setFocusZone(.readMore)
        }
        modalPresenter.openDescriptionModal(title: entry.title, description: desc, status: status)
    }

    func closeDescriptionModal() {
        modalPresenter.closeDescriptionModal()
    }

    func openScreenshotLightbox(at index: Int, isHero: Bool, status: ControllerStatus?) {
        guard activeScreenshots.indices.contains(index) else { return }
        if isHero, isExpanded {
            setFocusZone(.screenshots(index))
        }
        modalPresenter.openScreenshotLightbox(
            at: index,
            screenshots: activeScreenshots,
            totalCount: activeTotalScreenshotCount,
            titleID: activeTitleID ?? "",
            allowNetwork: onlineMetadataEnabled,
            status: status
        )
    }

    func closeScreenshotLightbox() {
        modalPresenter.closeScreenshotLightbox()
    }

    func handleExpandedConfirm(
        entry: GameEntry?,
        isHero: Bool,
        status: ControllerStatus?,
        onPlay: (() -> Void)?,
        onOptions: (() -> Void)?
    ) -> Bool {
        guard isHero, isExpanded, let zone = focusZone else { return false }
        switch zone {
        case .actions(0): onPlay?()
        case .actions(1): onOptions?()
        case .actions: break
        case .readMore: openDescriptionModal(entry: entry, isHero: isHero, status: status)
        case let .screenshots(idx):
            if activeScreenshots.indices.contains(idx) {
                openScreenshotLightbox(at: idx, isHero: isHero, status: status)
            }
        }
        return true
    }

    func handleSecondaryBack(cards: [GameCardView], selectedIndex: Int, isHero: Bool) -> Bool {
        if !screenshotLightbox.isHidden {
            closeScreenshotLightbox()
            return true
        }
        if !descriptionModal.isHidden {
            closeDescriptionModal()
            return true
        }
        if isHero, isExpanded {
            collapseDeepDive(cards: cards, selectedIndex: selectedIndex, animated: true)
            SoundFX.play(.collapse)
            Haptics.play(.tick)
            return true
        }
        return false
    }

    func handleModalNavigation(_ dir: NavDirection) -> Bool {
        modalPresenter.handleModalNavigation(dir)
    }
}
