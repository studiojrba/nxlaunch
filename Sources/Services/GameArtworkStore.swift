import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Manifest metadata for one stored artwork slot.
struct GameArtworkRecord: Codable, Sendable, Equatable {
    let fileName: String
    let source: GameArtworkSource
    let updatedAt: Date
    let pixelWidth: Int
    let pixelHeight: Int
    let sourceURL: String?
}

/// On-disk `manifest.json` for a single game's artwork folder.
struct GameArtworkManifest: Codable, Sendable, Equatable {
    static let currentVersion = 1

    var version: Int = currentVersion
    var slots: [String: GameArtworkRecord] = [:]

    func record(for slot: GameArtworkSlot) -> GameArtworkRecord? {
        slots[slot.rawValue]
    }
}

/// A resolved user override: the persisted file plus its manifest record.
struct GameArtworkOverride: Sendable, Equatable {
    let slot: GameArtworkSlot
    let fileURL: URL
    let record: GameArtworkRecord

    var pixelSizeText: String {
        "\(record.pixelWidth)×\(record.pixelHeight)"
    }
}

enum GameArtworkStoreError: LocalizedError, Equatable {
    case unreadableImage
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .unreadableImage: "The selected file isn't a supported image."
        case .encodingFailed: "The image couldn't be converted for storage."
        }
    }
}

/// Persists per-game artwork overrides under `~/Library/Application Support/nxLaunch/artwork/<game-key>/`.
/// Lives outside the metadata cache root so `MetadataService.clearCache()` and automatic metadata
/// refreshes never touch user-chosen artwork.
actor GameArtworkStore {
    static let shared = GameArtworkStore()

    nonisolated let root: URL
    private var manifestCache: [String: GameArtworkManifest] = [:]

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("nxLaunch", isDirectory: true)
            .appendingPathComponent("artwork", isDirectory: true)
    }

    nonisolated func directory(for gameKey: String) -> URL {
        root.appendingPathComponent(gameKey, isDirectory: true)
    }

    func customArtwork(for slot: GameArtworkSlot, gameKey: String) -> GameArtworkOverride? {
        overrides(for: gameKey)[slot]
    }

    func overrides(for gameKey: String) -> [GameArtworkSlot: GameArtworkOverride] {
        let manifest = loadManifest(gameKey: gameKey)
        let dir = directory(for: gameKey)
        var result: [GameArtworkSlot: GameArtworkOverride] = [:]
        for slot in GameArtworkSlot.allCases {
            guard let record = manifest.record(for: slot) else { continue }
            let fileURL = dir.appendingPathComponent(record.fileName, isDirectory: false)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            result[slot] = GameArtworkOverride(slot: slot, fileURL: fileURL, record: record)
        }
        return result
    }

    /// Maps each game's `appURL` to its custom icon file for games that have an `.icon` override.
    func iconOverrideURLs(for games: [GameEntry]) -> [URL: URL] {
        var result: [URL: URL] = [:]
        for game in games {
            if let icon = customArtwork(for: .icon, gameKey: GameArtworkKey.sanitized(for: game)) {
                result[game.appURL] = icon.fileURL
            }
        }
        return result
    }

    /// Normalizes, downsamples, and persists `imageData` as the override for `slot`.
    @discardableResult
    func setOverride(
        _ slot: GameArtworkSlot,
        gameKey: String,
        imageData: Data,
        source: GameArtworkSource,
        sourceURL: URL? = nil,
        now: Date = Date()
    ) throws -> GameArtworkOverride {
        let normalized = try ArtworkImageNormalizer.normalize(imageData, for: slot)
        let dir = directory(for: gameKey)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var manifest = loadManifest(gameKey: gameKey)
        let fileName = "\(slot.rawValue).\(normalized.fileExtension)"
        let fileURL = dir.appendingPathComponent(fileName, isDirectory: false)
        try normalized.data.write(to: fileURL, options: .atomic)
        if let previous = manifest.record(for: slot), previous.fileName != fileName {
            removeFileIfPresent(dir.appendingPathComponent(previous.fileName, isDirectory: false))
        }

        let record = GameArtworkRecord(
            fileName: fileName,
            source: source,
            updatedAt: now,
            pixelWidth: normalized.pixelWidth,
            pixelHeight: normalized.pixelHeight,
            sourceURL: sourceURL?.absoluteString
        )
        manifest.slots[slot.rawValue] = record
        try saveManifest(manifest, gameKey: gameKey)
        return GameArtworkOverride(slot: slot, fileURL: fileURL, record: record)
    }

    func resetOverride(_ slot: GameArtworkSlot, gameKey: String) throws {
        var manifest = loadManifest(gameKey: gameKey)
        guard let record = manifest.record(for: slot) else { return }
        let dir = directory(for: gameKey)
        removeFileIfPresent(dir.appendingPathComponent(record.fileName, isDirectory: false))
        manifest.slots[slot.rawValue] = nil
        if manifest.slots.isEmpty {
            try removeDirectory(gameKey: gameKey)
        } else {
            try saveManifest(manifest, gameKey: gameKey)
        }
    }

    func resetAll(gameKey: String) throws {
        try removeDirectory(gameKey: gameKey)
    }

    private func removeDirectory(gameKey: String) throws {
        manifestCache[gameKey] = GameArtworkManifest()
        let dir = directory(for: gameKey)
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        try FileManager.default.removeItem(at: dir)
    }

    private func loadManifest(gameKey: String) -> GameArtworkManifest {
        if let cached = manifestCache[gameKey] {
            return cached
        }
        let url = directory(for: gameKey).appendingPathComponent("manifest.json", isDirectory: false)
        guard FileManager.default.fileExists(atPath: url.path) else {
            manifestCache[gameKey] = GameArtworkManifest()
            return GameArtworkManifest()
        }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let manifest = try decoder.decode(GameArtworkManifest.self, from: Data(contentsOf: url))
            manifestCache[gameKey] = manifest
            return manifest
        } catch {
            NSLog("GameArtworkStore: failed to read manifest for %@: %@", gameKey, error.localizedDescription)
            return GameArtworkManifest()
        }
    }

    private func saveManifest(_ manifest: GameArtworkManifest, gameKey: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let url = directory(for: gameKey).appendingPathComponent("manifest.json", isDirectory: false)
        try encoder.encode(manifest).write(to: url, options: .atomic)
        manifestCache[gameKey] = manifest
    }

    private func removeFileIfPresent(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            NSLog("GameArtworkStore: failed to remove %@: %@", url.path, error.localizedDescription)
        }
    }
}

/// Decodes any ImageIO-supported source (PNG, JPEG, WebP, HEIC, TIFF, ICNS) and re-encodes it
/// at the slot's maximum pixel size, preserving alpha where the slot or image needs it.
enum ArtworkImageNormalizer {
    struct Output: Sendable {
        let data: Data
        let fileExtension: String
        let pixelWidth: Int
        let pixelHeight: Int
    }

    static func normalize(_ data: Data, for slot: GameArtworkSlot) throws -> Output {
        guard let cgImage = decodeLargestImage(data, maxPixelSize: slot.maxPixelSize) else {
            throw GameArtworkStoreError.unreadableImage
        }
        let hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(cgImage.alphaInfo)
        let usePNG = slot.requiresAlpha || hasAlpha
        let type = usePNG ? UTType.png : UTType.jpeg
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else {
            throw GameArtworkStoreError.encodingFailed
        }
        let properties: [CFString: Any] = usePNG ? [:] : [kCGImageDestinationLossyCompressionQuality: 0.92]
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw GameArtworkStoreError.encodingFailed
        }
        return Output(
            data: output as Data,
            fileExtension: usePNG ? "png" : "jpg",
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height
        )
    }

    /// Picks the largest representation (important for multi-size `.icns`/`.tiff`) and downsamples it.
    static func decodeLargestImage(_ data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        var bestIndex = 0
        var bestWidth = 0
        for index in 0 ..< count {
            let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let width = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
            if width > bestWidth {
                bestWidth = width
                bestIndex = index
            }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, bestIndex, options as CFDictionary)
    }

    /// Decodes a display-sized preview (call off the main thread).
    static func previewImage(at url: URL, maxPixelSize: Int) -> NSImage? {
        guard let data = try? Data(contentsOf: url),
              let cgImage = decodeLargestImage(data, maxPixelSize: maxPixelSize)
        else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
