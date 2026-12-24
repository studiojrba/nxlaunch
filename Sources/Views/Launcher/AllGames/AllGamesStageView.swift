import AppKit
import QuartzCore

/// Full-library grid view presented when entering "All Games" from the Home shelf.
final class AllGamesStageView: NSView {
    private let scrollController = LauncherScrollController()
    private let pageIndicator = PageIndicatorView()

    private var cards: [GameCardView] = []
    private(set) var selectedIndex: Int = 0
    private(set) var gridLayout: GridLayout = .cozy
    private(set) var sortMode: SortMode = .recent
    private var lastGridSize: CGSize = .zero
    private var lastGridCardCount: Int = -1
    private var lastGridLayout: GridLayout?
    private var currentScale: CGFloat = 1.0
    private var scrollTopConstraint: NSLayoutConstraint?
    private var scrollLeadingConstraint: NSLayoutConstraint?
    private var scrollTrailingConstraint: NSLayoutConstraint?
    private var scrollBottomConstraint: NSLayoutConstraint?
    private var trackTrailingConstraint: NSLayoutConstraint?
    private var trackTopConstraint: NSLayoutConstraint?
    private var trackBottomConstraint: NSLayoutConstraint?
    private var trackWidthConstraint: NSLayoutConstraint?

    var onSelectionChanged: ((GameEntry) -> Void)?
    var onCardActivated: (() -> Void)?
    var onGameOptionsAction: (() -> Void)?
    var onToggleSortAction: (() -> Void)?
    var onToggleViewAction: (() -> Void)?

    var selectedGame: GameEntry? {
        cards.indices.contains(selectedIndex) ? cards[selectedIndex].entry : nil
    }

    var selectedCard: GameCardView? {
        cards.indices.contains(selectedIndex) ? cards[selectedIndex] : nil
    }

    var isPaginated: Bool {
        cards.count > gridLayout.columns * gridLayout.visibleRows
    }

    var currentPage: Int {
        guard !cards.isEmpty else { return 0 }
        let pageSize = max(1, gridLayout.columns * gridLayout.visibleRows)
        return selectedIndex / pageSize
    }

    var totalPages: Int {
        guard !cards.isEmpty else { return 0 }
        let pageSize = max(1, gridLayout.columns * gridLayout.visibleRows)
        return Int(ceil(Double(cards.count) / Double(pageSize)))
    }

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
        isHidden = true
        autoresizingMask = [.width, .height]

        scrollController.scrollView.onScrollWheel = { [weak self] event in
            self?.handleScrollWheel(event)
        }
        addSubview(scrollController.scrollView)
        addSubview(scrollController.scrollTrack)

        pageIndicator.translatesAutoresizingMaskIntoConstraints = false
        pageIndicator.onSelectPage = { [weak self] page in
            self?.jumpToPage(page)
        }
        addSubview(pageIndicator)

        let scrollTop = scrollController.scrollView.topAnchor.constraint(equalTo: topAnchor, constant: 86)
        let scrollLeading = scrollController.scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20)
        let scrollTrailing = scrollController.scrollView.trailingAnchor.constraint(
            equalTo: trailingAnchor, constant: -20
        )
        let scrollBottom = scrollController.scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -76)
        let trackTrailing = scrollController.scrollTrack.trailingAnchor.constraint(
            equalTo: trailingAnchor, constant: -24
        )
        let trackTop = scrollController.scrollTrack.topAnchor.constraint(
            equalTo: scrollController.scrollView.topAnchor, constant: 24
        )
        let trackBottom = scrollController.scrollTrack.bottomAnchor.constraint(
            equalTo: scrollController.scrollView.bottomAnchor, constant: -24
        )
        let trackWidth = scrollController.scrollTrack.widthAnchor.constraint(equalToConstant: 4)
        scrollTopConstraint = scrollTop
        scrollLeadingConstraint = scrollLeading
        scrollTrailingConstraint = scrollTrailing
        scrollBottomConstraint = scrollBottom
        trackTrailingConstraint = trackTrailing
        trackTopConstraint = trackTop
        trackBottomConstraint = trackBottom
        trackWidthConstraint = trackWidth

        NSLayoutConstraint.activate([
            scrollTop,
            scrollLeading,
            scrollTrailing,
            scrollBottom,

            trackTrailing,
            trackTop,
            trackBottom,
            trackWidth,

            pageIndicator.centerXAnchor.constraint(equalTo: scrollController.scrollTrack.centerXAnchor),
            pageIndicator.centerYAnchor.constraint(equalTo: scrollController.scrollView.centerYAnchor),
        ])
    }

    func updateLayout(for viewportSize: CGSize) {
        let scale = UIScale.factor(for: viewportSize)
        guard abs(scale - currentScale) > 0.01 else { return }
        currentScale = scale

        scrollTopConstraint?.constant = round(86 * scale)
        scrollLeadingConstraint?.constant = round(20 * scale)
        scrollTrailingConstraint?.constant = -round(20 * scale)
        scrollBottomConstraint?.constant = -round(76 * scale)
        trackTrailingConstraint?.constant = -round(24 * scale)
        trackTopConstraint?.constant = round(24 * scale)
        trackBottomConstraint?.constant = -round(24 * scale)
        trackWidthConstraint?.constant = max(4, round(4 * scale))
        pageIndicator.updateScale(scale)
        for card in cards {
            card.updateScale(scale)
        }
        lastGridSize = .zero
        needsLayout = true
    }

    func setGames(
        _ games: [GameEntry],
        selectedKey: String?,
        sortMode: SortMode,
        gridLayout: GridLayout,
        useNeutralBorder: Bool,
        activeKey: String?,
        isActivePaused: Bool
    ) {
        self.sortMode = sortMode
        self.gridLayout = .cozy

        let layoutChanged = lastGridLayout != self.gridLayout
        let outcome = LauncherCardSync.sync(
            LauncherCardSync.Request(
                games: games,
                existingCards: cards,
                currentSelectedIndex: selectedIndex,
                selectedKey: selectedKey,
                layoutChanged: layoutChanged,
                useNeutralBorder: useNeutralBorder,
                container: scrollController.gridContainer,
                callbacks: LauncherCardSync.Callbacks(
                    onSelect: { [weak self] card in
                        guard let self, let index = cards.firstIndex(where: { $0 === card }) else { return }
                        selectIndex(index, animated: true, notify: true)
                    },
                    onActivate: { [weak self] in self?.onCardActivated?() },
                    onOptions: { [weak self] in self?.onGameOptionsAction?() },
                    onIconLoaded: { _ in }
                )
            )
        )

        switch outcome {
        case let .unchanged(changed):
            if changed {
                lastGridSize = .zero
                needsLayout = true
            }
        case let .reordered(reorderedCards, nextIndex):
            cards = reorderedCards
            selectedIndex = nextIndex
            lastGridSize = .zero
            needsLayout = true
            layoutSubtreeIfNeeded()
            updateSelectionVisuals(animated: false)
            scrollToSelected(animated: false)
            LauncherGridLayout.animateSortTransition(container: scrollController.gridContainer)
        case let .rebuilt(nextCards, nextIndex, _):
            cards = nextCards
            selectedIndex = nextIndex
            lastGridSize = .zero
            needsLayout = true
            layoutSubtreeIfNeeded()
            updateSelectionVisuals(animated: false)
            scrollToSelected(animated: false)
        }

        updateActiveBadge(activeKey: activeKey, isPaused: isActivePaused)
        updatePageIndicator()
    }

    func reloadIcon(forAppURL appURL: URL) {
        for card in cards where card.entry.appURL == appURL {
            card.reloadIcon()
        }
    }

    func setUseNeutralBorder(_ neutral: Bool, animated: Bool) {
        for card in cards {
            card.setUseNeutralBorder(neutral, animated: animated)
        }
    }

    func updateActiveBadge(activeKey: String?, isPaused: Bool) {
        for card in cards {
            let isRunning = activeKey != nil && LauncherState.key(for: card.entry) == activeKey
            card.setActiveBadge(running: isRunning, paused: isPaused)
        }
    }

    func animateEntrance() {
        let visibleLimit = min(cards.count, gridLayout.columns * gridLayout.visibleRows)
        if visibleLimit > 0 {
            LauncherGridLayout.animateGridEntrance(cards: Array(cards.prefix(visibleLimit)))
        }
    }

    func selectFirst() {
        guard !cards.isEmpty else { return }
        selectedIndex = 0
        updateSelectionVisuals(animated: false)
        scrollToSelected(animated: false)
        updatePageIndicator()
    }

    @discardableResult
    func navigate(_ direction: NavDirection) -> Bool {
        guard !cards.isEmpty else { return false }
        let next = LauncherGridLayout.nextIndex(
            for: direction,
            selectedIndex: selectedIndex,
            count: cards.count,
            gridLayout: gridLayout
        )
        guard next != selectedIndex else { return false }
        selectIndex(next, animated: true, notify: true)
        return true
    }

    @discardableResult
    func page(deltaPages: Int) -> Bool {
        guard !cards.isEmpty, deltaPages != 0 else { return false }
        let pageSize = max(1, gridLayout.columns * gridLayout.visibleRows)
        let next = max(0, min(cards.count - 1, selectedIndex + deltaPages * pageSize))
        guard next != selectedIndex else { return false }
        selectIndex(next, animated: true, notify: true)
        return true
    }

    func jumpToPage(_ page: Int) {
        guard !cards.isEmpty else { return }
        let pageSize = max(1, gridLayout.columns * gridLayout.visibleRows)
        let target = min(max(0, page * pageSize), cards.count - 1)
        selectIndex(target, animated: true, notify: true)
    }

    private func selectIndex(_ index: Int, animated: Bool, notify: Bool) {
        guard cards.indices.contains(index) else { return }
        let previous = selectedIndex
        selectedIndex = index
        if cards.indices.contains(previous), previous != index {
            cards[previous].setSelected(false, shelfLift: false, heroZoom: false, animated: animated)
        }
        cards[index].setSelected(true, shelfLift: false, heroZoom: false, animated: animated)
        scrollToSelected(animated: animated)
        updatePageIndicator()
        if notify {
            onSelectionChanged?(cards[index].entry)
        }
    }

    private func updatePageIndicator() {
        if isPaginated, totalPages > 1 {
            pageIndicator.update(currentPage: currentPage, totalPages: totalPages, axis: .vertical)
        } else {
            pageIndicator.isHidden = true
        }
    }

    private func updateSelectionVisuals(animated: Bool) {
        for (i, card) in cards.enumerated() {
            card.setSelected(i == selectedIndex, shelfLift: false, heroZoom: false, animated: animated)
        }
    }

    override func layout() {
        super.layout()
        let area = scrollController.scrollView.bounds.size
        guard area.width > 10, area.height > 10 else { return }
        if lastGridSize != area || lastGridCardCount != cards.count || lastGridLayout != gridLayout {
            lastGridSize = area
            lastGridCardCount = cards.count
            lastGridLayout = gridLayout

            let metrics = LauncherGridLayout.computeMetrics(
                area: area,
                cardCount: cards.count,
                gridLayout: gridLayout,
                isPaginated: isPaginated,
                scale: currentScale
            )
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            scrollController.gridContainer.frame = NSRect(origin: .zero, size: metrics.containerSize)
            for (i, card) in cards.enumerated() where i < metrics.cardFrames.count {
                card.updateScale(currentScale)
                card.frame = metrics.cardFrames[i]
            }
            CATransaction.commit()
            scrollController.updateTrackVisibility(
                isPaginated: isPaginated,
                isShelf: false,
                totalHeight: metrics.containerSize.height,
                viewHeight: area.height
            )
        }
    }

    private func scrollToSelected(animated: Bool) {
        guard cards.indices.contains(selectedIndex) else { return }
        let area = scrollController.scrollView.bounds.size
        guard area.height > 10 else { return }
        let maxY = max(0, scrollController.gridContainer.frame.height - area.height)
        let cardFrame = cards[selectedIndex].frame
        let currentY = scrollController.scrollView.contentView.bounds.origin.y
        let targetY = LauncherGridLayout.gridTargetOriginY(
            cardFrame: cardFrame,
            viewHeight: area.height,
            maxScrollY: maxY,
            currentY: currentY,
            isPaginated: isPaginated,
            scale: currentScale
        )
        scrollController.scrollTo(
            LauncherScrollController.ScrollRequest(
                targetOrigin: NSPoint(x: 0, y: targetY),
                maxExtent: maxY,
                selectedCardEdge: cardFrame.maxY,
                isShelf: false,
                gridPadY: round(LauncherGridLayout.gridPadY * currentScale),
                animated: animated,
                flashIndicator: !isPaginated
            )
        )
    }

    private func handleScrollWheel(_ event: NSEvent) {
        guard !cards.isEmpty else { return }
        let area = scrollController.scrollView.bounds.size
        let maxY = max(0, scrollController.gridContainer.frame.height - area.height)
        guard maxY > 1 else { return }
        let delta = event.scrollingDeltaY
        let currentY = scrollController.scrollView.contentView.bounds.origin.y
        let nextY = min(maxY, max(0, currentY - delta))
        scrollController.scrollTo(
            LauncherScrollController.ScrollRequest(
                targetOrigin: NSPoint(x: 0, y: nextY),
                maxExtent: maxY,
                selectedCardEdge: nextY,
                isShelf: false,
                gridPadY: round(LauncherGridLayout.gridPadY * currentScale),
                animated: false,
                flashIndicator: !isPaginated
            )
        )
    }
}
