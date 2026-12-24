import AppKit

/// Scrollable, frame-laid-out grid of SteamGridDB candidate tiles (TV-style hidden scrollers).
/// Thumbnails download and decode off the main actor with bounded concurrency.
final class ArtworkCandidateGridView: NSView {
    var onHoverTile: ((Int) -> Void)?
    var onActivateTile: ((Int) -> Void)?

    private let scrollView = NSScrollView()
    private let gridView = FlippedView()
    private(set) var tiles: [ArtworkCandidateTileView] = []
    private(set) var columns = 1
    private var slot: GameArtworkSlot = .icon
    private var thumbnailTask: Task<Void, Never>?
    private var generation = 0
    private var uiScale: CGFloat = 1.0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = gridView
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        thumbnailTask?.cancel()
    }

    static func tileBaseSize(for slot: GameArtworkSlot) -> NSSize {
        switch slot {
        case .icon: NSSize(width: 132, height: 132)
        case .background: NSSize(width: 276, height: 96)
        case .cover: NSSize(width: 128, height: 188)
        case .logo: NSSize(width: 228, height: 104)
        }
    }

    func updateScale(_ scale: CGFloat) {
        uiScale = scale
        tiles.forEach { $0.updateScale(scale) }
        needsLayout = true
    }

    func clear() {
        generation += 1
        thumbnailTask?.cancel()
        thumbnailTask = nil
        tiles.forEach { $0.removeFromSuperview() }
        tiles = []
        needsLayout = true
    }

    /// Replaces the grid with `images` and starts loading their thumbnails.
    func setCandidates(_ images: [SteamGridDBImage], slot: GameArtworkSlot, service: SteamGridDBService) {
        clear()
        self.slot = slot
        for (index, image) in images.enumerated() {
            let tile = ArtworkCandidateTileView(candidate: image)
            tile.updateScale(uiScale)
            tile.onHover = { [weak self] in self?.onHoverTile?(index) }
            tile.onActivate = { [weak self] in self?.onActivateTile?(index) }
            gridView.addSubview(tile)
            tiles.append(tile)
        }
        layoutGrid()
        loadThumbnails(service: service, token: generation)
    }

    func setFocusedIndex(_ focused: Int?) {
        for (index, tile) in tiles.enumerated() {
            tile.setFocused(index == focused)
        }
        if let focused, tiles.indices.contains(focused) {
            scrollView.scrollSubviewIntoView(tiles[focused], in: gridView, padding: round(10 * uiScale))
        }
    }

    func setBusy(_ busy: Bool, at index: Int) {
        guard tiles.indices.contains(index) else { return }
        tiles[index].setBusy(busy)
    }

    func clearBusy() {
        tiles.forEach { $0.setBusy(false) }
    }

    override func layout() {
        super.layout()
        layoutGrid()
    }

    private func layoutGrid() {
        let width = scrollView.contentView.bounds.width
        guard width > 0 else { return }
        let spacing = round(12 * uiScale)
        let inset = round(8 * uiScale)
        let base = Self.tileBaseSize(for: slot)
        let tileSize = NSSize(width: round(base.width * uiScale), height: round(base.height * uiScale))
        columns = max(1, Int((width - inset * 2 + spacing) / (tileSize.width + spacing)))
        let rows = (tiles.count + columns - 1) / columns
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, tile) in tiles.enumerated() {
            tile.frame = NSRect(
                x: inset + CGFloat(index % columns) * (tileSize.width + spacing),
                y: inset + CGFloat(index / columns) * (tileSize.height + spacing),
                width: tileSize.width,
                height: tileSize.height
            )
        }
        CATransaction.commit()
        let contentHeight = rows == 0 ? 0 : inset * 2 + CGFloat(rows) * tileSize.height + CGFloat(rows - 1) * spacing
        gridView.frame = NSRect(x: 0, y: 0, width: width, height: max(contentHeight, scrollView.contentView.bounds.height))
    }

    private func loadThumbnails(service: SteamGridDBService, token: Int) {
        let targets = tiles.enumerated().map { ($0.offset, $0.element.candidate.thumb) }
        guard !targets.isEmpty else { return }
        thumbnailTask = Task { [weak self] in
            await withTaskGroup(of: (Int, NSImage?).self) { group in
                var next = 0
                while next < min(6, targets.count) {
                    let (index, url) = targets[next]
                    next += 1
                    group.addTask { await Self.fetchThumbnail(service: service, url: url, index: index) }
                }
                while let (index, image) = await group.next() {
                    if Task.isCancelled {
                        group.cancelAll()
                        break
                    }
                    if let self, generation == token, tiles.indices.contains(index) {
                        tiles[index].setThumbnail(image)
                    }
                    if next < targets.count {
                        let (nextIndex, url) = targets[next]
                        next += 1
                        group.addTask { await Self.fetchThumbnail(service: service, url: url, index: nextIndex) }
                    }
                }
            }
        }
    }

    /// Downloads and decodes a preview thumbnail off the main actor.
    private nonisolated static func fetchThumbnail(
        service: SteamGridDBService,
        url: URL,
        index: Int
    ) async -> (Int, NSImage?) {
        do {
            let data = try await service.downloadImage(url)
            guard let cgImage = ArtworkImageNormalizer.decodeLargestImage(data, maxPixelSize: 480) else {
                return (index, nil)
            }
            return (index, NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height)))
        } catch {
            return (index, nil)
        }
    }
}
