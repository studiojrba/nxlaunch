import AppKit

/// Handles async artwork, screenshot, and mosaic backdrop loading for `HeroStageCoordinator`.
@MainActor
final class HeroMediaLoader {
    private var artworkTask: Task<Void, Never>?
    private var mosaicTask: Task<Void, Never>?
    private var squircleTask: Task<Void, Never>?

    private var allGamesPool: [GameEntry] = []
    private var allGamesKeysSignature: [String] = []
    private var cachedAllGamesMosaic: NSImage?
    private var cachedSquircleMosaic: NSImage?
    private var overrideCache: [String: HeroArtworkOverrides] = [:]
    private var overrideOrder: [String] = []
    private let maxCachedOverrides = 3

    var hasActiveArtworkTask: Bool {
        artworkTask != nil
    }

    deinit {
        artworkTask?.cancel()
        mosaicTask?.cancel()
        squircleTask?.cancel()
    }

    func cancelArtworkTask() {
        artworkTask?.cancel()
        artworkTask = nil
    }

    func cancelAllTasks() {
        cancelArtworkTask()
        mosaicTask?.cancel()
        mosaicTask = nil
        squircleTask?.cancel()
        squircleTask = nil
    }

    func cachedMosaic(backdropEnabled: Bool) -> NSImage? {
        backdropEnabled ? cachedAllGamesMosaic : cachedSquircleMosaic
    }

    func setAllGamesPool(
        _ games: [GameEntry],
        backdropEnabled: Bool,
        isHeroLayout: @escaping () -> Bool,
        currentSelectedTitleID: @escaping () -> String?,
        onMosaicReady: @escaping (_ image: NSImage, _ useScrim: Bool, _ direction: CGFloat) -> Void
    ) {
        let nextSignature = games.map { LauncherState.key(for: $0) }
        allGamesPool = games
        if nextSignature != allGamesKeysSignature {
            allGamesKeysSignature = nextSignature
            cachedAllGamesMosaic = nil
            mosaicTask?.cancel()
            mosaicTask = nil
        }
        if games.count > LauncherState.homeShelfLimit {
            prewarmMosaicIfNeeded(
                backdropEnabled: backdropEnabled,
                direction: 0,
                isHeroLayout: isHeroLayout,
                currentSelectedTitleID: currentSelectedTitleID,
                onReady: onMosaicReady
            )
        }
    }

    func prewarmMosaicIfNeeded(
        backdropEnabled: Bool,
        direction: CGFloat,
        isHeroLayout: @escaping () -> Bool,
        currentSelectedTitleID: @escaping () -> String?,
        onReady: @escaping (_ image: NSImage, _ useScrim: Bool, _ direction: CGFloat) -> Void
    ) {
        if backdropEnabled {
            guard cachedAllGamesMosaic == nil, mosaicTask == nil, !allGamesPool.isEmpty else { return }
            let pool = allGamesPool
            mosaicTask = Task { @MainActor [weak self] in
                let mosaic = await AllGamesMosaicBuilder.build(from: pool)
                guard let self, !Task.isCancelled else { return }
                mosaicTask = nil
                cachedAllGamesMosaic = mosaic
                if let mosaic, isHeroLayout(), currentSelectedTitleID() == nil {
                    onReady(mosaic, true, direction)
                }
            }
        } else {
            guard cachedSquircleMosaic == nil, squircleTask == nil else { return }
            squircleTask = Task { @MainActor [weak self] in
                let pattern = await AllGamesMosaicBuilder.buildSquirclePattern()
                guard let self, !Task.isCancelled else { return }
                squircleTask = nil
                cachedSquircleMosaic = pattern
                if let pattern, isHeroLayout(), currentSelectedTitleID() == nil {
                    onReady(pattern, false, direction)
                }
            }
        }
    }

    /// Cached decoded logo override for `gameKey` (lets the hero swap text → logo without a flash).
    func cachedLogo(forGameKey gameKey: String) -> NSImage? {
        overrideCache[gameKey]?.logo
    }

    /// Drops decoded background/logo overrides after the user edits a game's artwork.
    func invalidateOverrides(forGameKey gameKey: String) {
        overrideCache[gameKey] = nil
        overrideOrder.removeAll { $0 == gameKey }
    }

    func releaseOverrideCache() {
        overrideCache.removeAll()
        overrideOrder.removeAll()
    }

    /// Loads metadata artwork (banner + screenshots) for Title ID games, then layers any user
    /// `.background` / `.logo` overrides on top. Overrides never depend on network or metadata state.
    func loadArtwork(
        for game: GameEntry,
        allowNetwork: Bool,
        animated: Bool,
        onLoaded: @escaping (_ artwork: HeroArtwork) -> Void
    ) {
        artworkTask?.cancel()
        let titleID = game.titleID.uppercased()
        let gameKey = GameArtworkKey.sanitized(for: game)
        artworkTask = Task { [weak self] in
            var metadataArtwork: (banner: NSImage?, screenshots: [NSImage]) = (nil, [])
            if !titleID.isEmpty {
                if let cached = await MetadataService.shared.cachedArtwork(for: titleID) {
                    metadataArtwork = cached
                } else {
                    if animated {
                        try? await Task.sleep(nanoseconds: 35_000_000)
                    }
                    guard !Task.isCancelled else { return }
                    metadataArtwork = await MetadataService.shared.loadArtwork(for: titleID, allowNetwork: allowNetwork)
                }
            }
            guard !Task.isCancelled, let self else { return }
            let overrides = await loadOverrides(gameKey: gameKey)
            guard !Task.isCancelled else { return }
            onLoaded(
                HeroArtwork(
                    banner: overrides.background ?? metadataArtwork.banner,
                    screenshots: metadataArtwork.screenshots,
                    logo: overrides.logo
                )
            )
        }
    }

    private func loadOverrides(gameKey: String) async -> HeroArtworkOverrides {
        if let cached = overrideCache[gameKey] {
            return cached
        }
        let records = await GameArtworkStore.shared.overrides(for: gameKey)
        let backgroundURL = records[.background]?.fileURL
        let logoURL = records[.logo]?.fileURL
        var decoded = HeroArtworkOverrides(background: nil, logo: nil)
        if backgroundURL != nil || logoURL != nil {
            decoded = await Task.detached(priority: .userInitiated) {
                HeroArtworkOverrides(
                    background: backgroundURL.flatMap {
                        ArtworkImageNormalizer.previewImage(at: $0, maxPixelSize: GameArtworkSlot.background.maxPixelSize)
                    },
                    logo: logoURL.flatMap {
                        ArtworkImageNormalizer.previewImage(at: $0, maxPixelSize: GameArtworkSlot.logo.maxPixelSize)
                    }
                )
            }.value
        }
        overrideCache[gameKey] = decoded
        overrideOrder.removeAll { $0 == gameKey }
        overrideOrder.append(gameKey)
        while overrideOrder.count > maxCachedOverrides {
            overrideCache[overrideOrder.removeFirst()] = nil
        }
        return decoded
    }
}

/// Resolved hero media for the selected game.
struct HeroArtwork {
    let banner: NSImage?
    let screenshots: [NSImage]
    let logo: NSImage?
}

/// Decoded user artwork overrides relevant to the hero stage.
struct HeroArtworkOverrides {
    let background: NSImage?
    let logo: NSImage?
}
