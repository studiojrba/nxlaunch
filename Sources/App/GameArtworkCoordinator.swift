import AppKit

/// Live state of the macOS `.app` bundle icon sync shown on the Artwork Editor's Icon tab.
enum BundleIconSyncStatus: Equatable {
    case idle
    case applying
    case restoring
    case succeeded(String)
    case failed(String)

    var isBusy: Bool {
        self == .applying || self == .restoring
    }

    static func from(_ result: Result<AppBundleIconOutcome, Error>) -> BundleIconSyncStatus {
        switch result {
        case let .success(outcome): .succeeded(message(for: outcome))
        case let .failure(error): .failed(error.localizedDescription)
        }
    }

    private static func message(for outcome: AppBundleIconOutcome) -> String {
        switch outcome {
        case .bundleIconWritten(resigned: true): "macOS app icon updated · re-signed ad-hoc"
        case .bundleIconWritten(resigned: false): "macOS app icon updated"
        case .bundleIconRestored: "Original macOS app icon restored"
        case .finderIconApplied: "macOS app icon updated · Finder custom icon"
        case .finderIconCleared: "Finder custom icon removed"
        case .unchanged: "macOS app icon is already automatic"
        }
    }
}

/// Owns every artwork mutation: persists overrides, invalidates `GameAssetStore` caches, notifies the
/// launcher to refresh, and serializes background `.app` bundle icon writes per game.
@MainActor
final class GameArtworkCoordinator {
    typealias IconWriterFactory = @Sendable () -> AppBundleIconWriter

    let artworkStore: GameArtworkStore
    let assetStore: GameAssetStore
    private let makeIconWriter: IconWriterFactory
    private var bundleTasks: [URL: (id: UUID, task: Task<Void, Never>)] = [:]
    private(set) var bundleStatus: [URL: BundleIconSyncStatus] = [:]

    /// Fired after any slot changes (`nil` slot = all slots reset) so every launcher surface refreshes.
    var onArtworkChanged: ((GameEntry, GameArtworkSlot?) -> Void)?
    var onBundleIconStatusChanged: ((GameEntry, BundleIconSyncStatus) -> Void)?

    init(
        artworkStore: GameArtworkStore = .shared,
        assetStore: GameAssetStore = .shared,
        makeIconWriter: @escaping IconWriterFactory = { AppBundleIconWriter() }
    ) {
        self.artworkStore = artworkStore
        self.assetStore = assetStore
        self.makeIconWriter = makeIconWriter
    }

    deinit {
        for entry in bundleTasks.values {
            entry.task.cancel()
        }
    }

    func overrides(for game: GameEntry) async -> [GameArtworkSlot: GameArtworkOverride] {
        await artworkStore.overrides(for: GameArtworkKey.sanitized(for: game))
    }

    func status(for game: GameEntry) -> BundleIconSyncStatus {
        bundleStatus[game.appURL] ?? .idle
    }

    @discardableResult
    func apply(
        imageData: Data,
        to slot: GameArtworkSlot,
        for game: GameEntry,
        source: GameArtworkSource,
        sourceURL: URL? = nil
    ) async throws -> GameArtworkOverride {
        let stored = try await artworkStore.setOverride(
            slot,
            gameKey: GameArtworkKey.sanitized(for: game),
            imageData: imageData,
            source: source,
            sourceURL: sourceURL
        )
        if slot == .icon {
            await assetStore.setIconOverride(stored.fileURL, for: game.appURL)
            syncBundleIcon(for: game, iconFileURL: stored.fileURL)
        }
        onArtworkChanged?(game, slot)
        return stored
    }

    func reset(_ slot: GameArtworkSlot, for game: GameEntry) async throws {
        try await artworkStore.resetOverride(slot, gameKey: GameArtworkKey.sanitized(for: game))
        if slot == .icon {
            await assetStore.setIconOverride(nil, for: game.appURL)
            syncBundleIcon(for: game, iconFileURL: nil)
        }
        onArtworkChanged?(game, slot)
    }

    func resetAll(for game: GameEntry) async throws {
        try await artworkStore.resetAll(gameKey: GameArtworkKey.sanitized(for: game))
        await assetStore.setIconOverride(nil, for: game.appURL)
        syncBundleIcon(for: game, iconFileURL: nil)
        onArtworkChanged?(game, nil)
    }

    /// Waits for any queued bundle icon write for `game` (used by tests and orderly shutdown).
    func waitForBundleSync(for game: GameEntry) async {
        await bundleTasks[game.appURL]?.task.value
    }

    /// Queues an apply (`iconFileURL != nil`) or restore after any in-flight write for the same bundle,
    /// so rapid edits can never interleave `Info.plist` / signature mutations.
    private func syncBundleIcon(for game: GameEntry, iconFileURL: URL?) {
        let appURL = game.appURL
        let gameKey = GameArtworkKey.sanitized(for: game)
        let factory = makeIconWriter
        let previous = bundleTasks[appURL]?.task
        let token = UUID()
        updateStatus(iconFileURL == nil ? .restoring : .applying, for: game)

        let task = Task { [weak self] in
            await previous?.value
            let result = await Task.detached(priority: .utility) { () -> Result<AppBundleIconOutcome, Error> in
                let writer = factory()
                do {
                    if let iconFileURL {
                        let data = try Data(contentsOf: iconFileURL)
                        return try .success(writer.applyIcon(imageData: data, to: appURL, gameKey: gameKey))
                    }
                    return try .success(writer.resetIcon(for: appURL, gameKey: gameKey))
                } catch {
                    return .failure(error)
                }
            }.value
            guard let self else { return }
            // The bundle's own icon changed on disk; drop cached decodes so automatic icons re-sample.
            await assetStore.invalidate(appURL: appURL)
            updateStatus(BundleIconSyncStatus.from(result), for: game)
            onArtworkChanged?(game, .icon)
            if bundleTasks[appURL]?.id == token {
                bundleTasks[appURL] = nil
            }
        }
        bundleTasks[appURL] = (token, task)
    }

    private func updateStatus(_ status: BundleIconSyncStatus, for game: GameEntry) {
        bundleStatus[game.appURL] = status
        onBundleIconStatusChanged?(game, status)
    }
}
