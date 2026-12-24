import AppKit
import QuartzCore

/// Manages the 12-item Home shelf scroll view, card layout metrics, and selection state.
@MainActor
final class HomeShelfCoordinator {
    let scrollController = LauncherScrollController()
    var cards: [GameCardView] = []
    var selectedIndex: Int = 0
    var lastGridSize: CGSize = .zero
    var lastGridCardCount: Int = -1
    var lastGridLayout: GridLayout?
    var heroSidePad: CGFloat = LauncherGridLayout.heroPadX
    var heroItemGap: CGFloat = 76

    let homeLayout: GridLayout = .hero

    private var ambientDebounceTask: Task<Void, Never>?

    deinit {
        ambientDebounceTask?.cancel()
    }

    func cancelAmbientDebounce() {
        ambientDebounceTask?.cancel()
    }

    func scheduleAmbientColor(
        isRepeat: Bool,
        onColor: @escaping (NSColor?, Bool) -> Void
    ) {
        ambientDebounceTask?.cancel()
        let current = cards.indices.contains(selectedIndex) ? cards[selectedIndex].currentAverageColor : nil
        guard isRepeat else {
            onColor(current, true)
            return
        }
        ambientDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 95_000_000)
            guard let self, !Task.isCancelled else { return }
            let color = cards.indices.contains(selectedIndex) ? cards[selectedIndex].currentAverageColor : nil
            onColor(color, true)
        }
    }

    func install(in host: NSView, statusBar: NSView, footerView: NSView) {
        host.addSubview(scrollController.scrollView, positioned: .below, relativeTo: statusBar)
        host.addSubview(scrollController.scrollTrack, positioned: .below, relativeTo: statusBar)
        NSLayoutConstraint.activate([
            scrollController.scrollView.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            scrollController.scrollView.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            scrollController.scrollView.topAnchor.constraint(equalTo: statusBar.bottomAnchor, constant: -28),
            scrollController.scrollView.bottomAnchor.constraint(equalTo: footerView.topAnchor, constant: -14),

            scrollController.scrollTrack.leadingAnchor.constraint(equalTo: host.trailingAnchor, constant: -34),
            scrollController.scrollTrack.widthAnchor.constraint(equalToConstant: 3),
            scrollController.scrollTrack.topAnchor.constraint(
                equalTo: scrollController.scrollView.topAnchor, constant: LauncherGridLayout.gridPadY
            ),
            scrollController.scrollTrack.bottomAnchor.constraint(
                equalTo: scrollController.scrollView.bottomAnchor, constant: -LauncherGridLayout.gridPadY
            ),
        ])
    }

    func itemCount(allGamesTile: AllGamesCardView?) -> Int {
        cards.count + (allGamesTile != nil ? 1 : 0)
    }

    func isAllGamesTileSelected(allGamesTile: AllGamesCardView?) -> Bool {
        allGamesTile != nil && selectedIndex == cards.count
    }

    func isPaginated(allGamesTile: AllGamesCardView?) -> Bool {
        itemCount(allGamesTile: allGamesTile) > homeLayout.columns * homeLayout.visibleRows
    }

    @discardableResult
    func layoutGrid(
        allGamesTile: AllGamesCardView?,
        heroStage: HeroStageCoordinator,
        onAllGamesLabelAnchor: ((CGFloat, CGFloat) -> Void)? = nil,
        onSelectionUpdated: () -> Void
    ) -> Bool {
        let count = itemCount(allGamesTile: allGamesTile)
        guard count > 0 else { return false }
        let area = scrollController.scrollView.bounds.size
        guard area.width > 100, area.height > 100,
              area != lastGridSize || count != lastGridCardCount || homeLayout != lastGridLayout
        else { return false }

        lastGridSize = area
        lastGridCardCount = count
        lastGridLayout = homeLayout

        let scale = UIScale.factor(for: scrollController.scrollView.window?.contentView?.bounds.size ?? area)
        let metrics = LauncherGridLayout.computeMetrics(
            area: area,
            cardCount: count,
            gridLayout: homeLayout,
            isPaginated: isPaginated(allGamesTile: allGamesTile),
            scale: scale
        )
        heroSidePad = metrics.heroSidePad
        heroItemGap = metrics.heroItemGap
        if let leadingX = metrics.heroDetailsLeadingX, let restingTop = metrics.heroDetailsRestingTop {
            heroStage.detailsRestingTop = restingTop
            heroStage.detailsLeadingConstraint?.constant = leadingX
            heroStage.detailsTopConstraint?.constant = restingTop
            NSLayoutConstraint.activate(heroStage.detailsConstraints)
        }
        if let labelX = metrics.allGamesTitleLeadingX, let labelY = metrics.allGamesTitleCenterY {
            onAllGamesLabelAnchor?(labelX, labelY)
        }

        scrollController.gridContainer.frame = NSRect(origin: .zero, size: metrics.containerSize)
        for (i, card) in cards.enumerated() where metrics.cardFrames.indices.contains(i) {
            card.updateScale(scale)
            card.frame = metrics.cardFrames[i]
        }
        if let allGamesTile, metrics.cardFrames.indices.contains(cards.count) {
            allGamesTile.frame = metrics.cardFrames[cards.count]
        }
        onSelectionUpdated()
        return true
    }

    func updateSelectionVisuals(allGamesTile: AllGamesCardView?, animated: Bool, previousIndex: Int? = nil) {
        let tileSelected = isAllGamesTileSelected(allGamesTile: allGamesTile)
        if let prev = previousIndex {
            if cards.indices.contains(prev), prev != selectedIndex {
                cards[prev].setSelected(false, shelfLift: true, heroZoom: true, animated: animated)
            } else if prev == cards.count, prev != selectedIndex {
                allGamesTile?.setSelected(false, animated: animated)
            }
            if cards.indices.contains(selectedIndex) {
                cards[selectedIndex].setSelected(true, shelfLift: true, heroZoom: true, animated: animated)
            } else if tileSelected {
                allGamesTile?.setSelected(true, animated: animated)
            }
        } else {
            for (i, card) in cards.enumerated() {
                card.setSelected(i == selectedIndex, shelfLift: true, heroZoom: true, animated: animated)
            }
            allGamesTile?.setSelected(tileSelected, animated: animated)
        }
        var frames = cards.map(\.frame)
        if let allGamesTile {
            frames.append(allGamesTile.frame)
        }
        scrollController.scrollToSelection(
            LauncherScrollController.SelectionScrollContext(
                selectedIndex: selectedIndex,
                cardFrames: frames,
                gridLayout: homeLayout,
                heroSidePad: heroSidePad,
                heroItemGap: heroItemGap,
                isPaginated: isPaginated(allGamesTile: allGamesTile),
                animated: animated
            )
        )
    }

    func updateActiveBadges(activeKey: String?, isPaused: Bool) {
        for card in cards {
            let isRunning = activeKey != nil && LauncherState.key(for: card.entry) == activeKey
            card.setActiveBadge(running: isRunning, paused: isPaused)
        }
    }

    func nextIndex(for direction: NavDirection, allGamesTile: AllGamesCardView?) -> Int {
        LauncherGridLayout.nextIndex(
            for: direction,
            selectedIndex: selectedIndex,
            count: itemCount(allGamesTile: allGamesTile),
            gridLayout: homeLayout
        )
    }

    func index(for game: GameEntry) -> Int? {
        let key = LauncherState.key(for: game)
        return cards.firstIndex(where: { LauncherState.key(for: $0.entry) == key })
    }

    func icon(for game: GameEntry) -> NSImage? {
        let key = LauncherState.key(for: game)
        return cards.first { LauncherState.key(for: $0.entry) == key }?.currentImage
    }

    func jumpToEdge(top: Bool, allGamesTile: AllGamesCardView?) -> Int? {
        let count = itemCount(allGamesTile: allGamesTile)
        guard count > 0 else { return nil }
        return top ? 0 : count - 1
    }

    func shelfScrollStep(for event: NSEvent, allGamesTile: AllGamesCardView?) -> Int? {
        let count = itemCount(allGamesTile: allGamesTile)
        guard count > 0 else { return nil }
        let step = scrollController.shelfScrollStep(for: event)
        guard step != 0 else { return nil }
        let next = max(0, min(count - 1, selectedIndex + step))
        return next != selectedIndex ? next : nil
    }

    func pageTarget(deltaPages: Int, allGamesTile: AllGamesCardView?) -> Int? {
        let count = itemCount(allGamesTile: allGamesTile)
        guard count > 0, deltaPages != 0 else { return nil }
        let pageSize = homeLayout.columns * homeLayout.visibleRows
        return max(0, min(count - 1, selectedIndex + deltaPages * pageSize))
    }

    func jumpToPageTarget(_ page: Int, allGamesTile: AllGamesCardView?) -> Int? {
        let count = itemCount(allGamesTile: allGamesTile)
        guard count > 0 else { return nil }
        let pageSize = max(1, homeLayout.columns * homeLayout.visibleRows)
        let next = max(0, min(count - 1, page * pageSize))
        return next != selectedIndex ? next : nil
    }

    func releaseIconCaches() {
        cards.forEach { $0.releaseIcon() }
    }

    func reloadIconCaches() {
        cards.forEach { $0.loadIcon() }
    }

    func reloadIcon(forAppURL appURL: URL) {
        for card in cards where card.entry.appURL == appURL {
            card.reloadIcon()
        }
    }

    func setUseNeutralBorder(_ neutral: Bool, allGamesTile: AllGamesCardView?, animated: Bool) {
        cards.forEach { $0.setUseNeutralBorder(neutral, animated: animated) }
        allGamesTile?.setUseNeutralBorder(neutral, animated: animated)
    }

    func screensaverItems(
        state: LauncherState,
        library: [GameEntry]? = nil,
        profileSlot: Int = 1
    ) -> [ScreensaverGameItem] {
        let entries = library ?? cards.map(\.entry)
        let cachedCards = Dictionary(
            cards.map { (LauncherState.key(for: $0.entry), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let playTime = state.playTimeSeconds(for: profileSlot)
        return entries.map { entry in
            let key = LauncherState.key(for: entry)
            let card = cachedCards[key]
            return ScreensaverGameItem(
                entry: entry,
                icon: card?.currentImage,
                primaryColor: card?.currentAccentColorIfLoaded,
                playTimeSeconds: playTime[key]
            )
        }
    }

    func refreshStatusLabel(
        footerView: LauncherFooterView,
        pageIndicator: PageIndicatorView,
        lastControllerStatus: ControllerStatus?,
        isAllGamesOpen: Bool,
        allGamesTile: AllGamesCardView?
    ) {
        footerView.refreshInputStatus(status: lastControllerStatus)

        let count = itemCount(allGamesTile: allGamesTile)
        let pageSize = homeLayout.columns * homeLayout.visibleRows
        guard !isAllGamesOpen, count > pageSize else {
            pageIndicator.isHidden = true
            footerView.setPageStatus(currentPage: 0, totalPages: nil)
            return
        }
        let currentPage = selectedIndex / pageSize + 1
        let totalPages = Int(ceil(Double(count) / Double(pageSize)))
        pageIndicator.isHidden = true
        footerView.setPageStatus(currentPage: currentPage, totalPages: totalPages, showDots: true)
    }

    func syncCards(
        homeGames: [GameEntry],
        selectedKey: String?,
        layoutChanged: Bool,
        useNeutralBorder: Bool,
        onSelect: @escaping (GameCardView) -> Void,
        onActivate: @escaping () -> Void,
        onOptions: @escaping () -> Void,
        onIconLoaded: @escaping (GameCardView) -> Void
    ) -> LauncherCardSync.Outcome {
        LauncherCardSync.sync(
            LauncherCardSync.Request(
                games: homeGames,
                existingCards: cards,
                currentSelectedIndex: min(selectedIndex, max(0, homeGames.count - 1)),
                selectedKey: selectedKey,
                layoutChanged: layoutChanged,
                useNeutralBorder: useNeutralBorder,
                container: scrollController.gridContainer,
                callbacks: LauncherCardSync.Callbacks(
                    onSelect: onSelect,
                    onActivate: onActivate,
                    onOptions: onOptions,
                    onIconLoaded: onIconLoaded
                )
            )
        )
    }

    enum SyncAction {
        case unchanged(needsLayout: Bool)
        case reordered(selectedIndex: Int)
        case empty
        case rebuilt(selectedIndex: Int, wasEmpty: Bool)
    }

    func applyOutcome(
        _ outcome: LauncherCardSync.Outcome,
        tileChanged: Bool,
        isAllGamesTileSelected: Bool,
        allGamesTile: AllGamesCardView?
    ) -> SyncAction {
        switch outcome {
        case let .unchanged(changed):
            if changed || tileChanged {
                lastGridCardCount = -1
                return .unchanged(needsLayout: true)
            }
            return .unchanged(needsLayout: false)
        case let .reordered(reorderedCards, nextIndex):
            cards = reorderedCards
            selectedIndex = isAllGamesTileSelected ? cards.count : nextIndex
            lastGridCardCount = -1
            return .reordered(selectedIndex: selectedIndex)
        case let .rebuilt(nextCards, nextIndex, wasEmpty):
            cards = nextCards
            selectedIndex = min(nextIndex, max(0, itemCount(allGamesTile: allGamesTile) - 1))
            lastGridSize = .zero
            if nextCards.isEmpty {
                return .empty
            }
            return .rebuilt(selectedIndex: selectedIndex, wasEmpty: wasEmpty)
        }
    }
}
