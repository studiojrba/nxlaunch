import AppKit
import Foundation
@testable import nxLaunchCore
import Testing

@Suite("GameArtworkStore")
struct GameArtworkStoreTests {
    @Test("Sets and reads overrides for all four slots with manifest metadata")
    func setAndGetAllSlots() async throws {
        let root = try ArtworkTestSupport.makeTempDirectory("artwork-store")
        defer { ArtworkTestSupport.removeDirectory(root) }
        let store = GameArtworkStore(root: root)
        let key = "0100000000ABCDEF"
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        for slot in GameArtworkSlot.allCases {
            let data = try ArtworkTestSupport.imageData(width: 300, height: 200)
            let stored = try await store.setOverride(slot, gameKey: key, imageData: data, source: .file, now: now)
            #expect(stored.slot == slot)
            #expect(stored.record.source == .file)
            #expect(stored.record.updatedAt == now)
            #expect(stored.record.pixelWidth == 300)
            #expect(stored.record.pixelHeight == 200)
            #expect(FileManager.default.fileExists(atPath: stored.fileURL.path))
        }

        let overrides = await store.overrides(for: key)
        #expect(Set(overrides.keys) == Set(GameArtworkSlot.allCases))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("\(key)/manifest.json").path))
        #expect(await store.customArtwork(for: .logo, gameKey: key)?.pixelSizeText == "300×200")
    }

    @Test("Icon and logo keep alpha as PNG; opaque backgrounds are stored as JPEG")
    func slotEncodings() async throws {
        let root = try ArtworkTestSupport.makeTempDirectory("artwork-encoding")
        defer { ArtworkTestSupport.removeDirectory(root) }
        let store = GameArtworkStore(root: root)
        let jpeg = try ArtworkTestSupport.imageData(width: 64, height: 64, type: .jpeg)
        let translucent = try ArtworkTestSupport.imageData(width: 64, height: 64, alpha: 0.5)

        let icon = try await store.setOverride(.icon, gameKey: "K", imageData: jpeg, source: .file)
        let logo = try await store.setOverride(.logo, gameKey: "K", imageData: translucent, source: .file)
        let background = try await store.setOverride(.background, gameKey: "K", imageData: jpeg, source: .file)
        let cover = try await store.setOverride(.cover, gameKey: "K", imageData: translucent, source: .file)

        #expect(icon.fileURL.pathExtension == "png")
        #expect(logo.fileURL.pathExtension == "png")
        #expect(background.fileURL.pathExtension == "jpg")
        #expect(cover.fileURL.pathExtension == "png")
    }

    @Test("Downsamples oversized sources to each slot's maximum pixel size")
    func downsamplesToSlotLimits() async throws {
        let root = try ArtworkTestSupport.makeTempDirectory("artwork-downsample")
        defer { ArtworkTestSupport.removeDirectory(root) }
        let store = GameArtworkStore(root: root)

        let hugeIcon = try ArtworkTestSupport.imageData(width: 2048, height: 2048)
        let icon = try await store.setOverride(.icon, gameKey: "K", imageData: hugeIcon, source: .file)
        #expect(icon.record.pixelWidth == 1024)
        #expect(icon.record.pixelHeight == 1024)

        let wide = try ArtworkTestSupport.imageData(width: 4000, height: 1000)
        let background = try await store.setOverride(.background, gameKey: "K", imageData: wide, source: .steamGridDB)
        #expect(background.record.pixelWidth == 2560)
        #expect(background.record.pixelHeight == 640)
        #expect(background.record.source == .steamGridDB)
    }

    @Test("Reset clears one slot; resetAll removes the game's artwork folder")
    func resetAndResetAll() async throws {
        let root = try ArtworkTestSupport.makeTempDirectory("artwork-reset")
        defer { ArtworkTestSupport.removeDirectory(root) }
        let store = GameArtworkStore(root: root)
        let data = try ArtworkTestSupport.imageData(width: 64, height: 64)
        let icon = try await store.setOverride(.icon, gameKey: "K", imageData: data, source: .file)
        _ = try await store.setOverride(.logo, gameKey: "K", imageData: data, source: .file)

        try await store.resetOverride(.icon, gameKey: "K")
        #expect(await store.customArtwork(for: .icon, gameKey: "K") == nil)
        #expect(await store.customArtwork(for: .logo, gameKey: "K") != nil)
        #expect(!FileManager.default.fileExists(atPath: icon.fileURL.path))

        try await store.resetAll(gameKey: "K")
        #expect(await store.overrides(for: "K").isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("K").path))

        // Resetting an already-automatic slot is a harmless no-op.
        try await store.resetOverride(.cover, gameKey: "K")
    }

    @Test("Overrides persist across store instances and are isolated per game")
    func persistenceAndIsolation() async throws {
        let root = try ArtworkTestSupport.makeTempDirectory("artwork-persist")
        defer { ArtworkTestSupport.removeDirectory(root) }
        let data = try ArtworkTestSupport.imageData(width: 128, height: 128)
        _ = try await GameArtworkStore(root: root)
            .setOverride(.cover, gameKey: "GAME-A", imageData: data, source: .dragAndDrop)

        let reopened = GameArtworkStore(root: root)
        let cover = try #require(await reopened.customArtwork(for: .cover, gameKey: "GAME-A"))
        #expect(cover.record.source == .dragAndDrop)
        #expect(await reopened.overrides(for: "GAME-B").isEmpty)
    }

    @Test("Metadata cache clearing never touches artwork overrides")
    func isolatedFromMetadataCache() async throws {
        let root = try ArtworkTestSupport.makeTempDirectory("artwork-metadata")
        defer { ArtworkTestSupport.removeDirectory(root) }
        let cachesRoot = root.appendingPathComponent("Caches/nxLaunch", isDirectory: true)
        let artworkRoot = root.appendingPathComponent("Application Support/nxLaunch/artwork", isDirectory: true)
        let store = GameArtworkStore(root: artworkRoot)
        let data = try ArtworkTestSupport.imageData(width: 64, height: 64)
        let stored = try await store.setOverride(.background, gameKey: "0100000000ABCDEF", imageData: data, source: .file)

        let metadata = MetadataService(cacheRoot: cachesRoot)
        try FileManager.default.createDirectory(
            at: cachesRoot.appendingPathComponent("images/0100000000ABCDEF"), withIntermediateDirectories: true
        )
        await metadata.clearCache()
        #expect(!FileManager.default.fileExists(atPath: cachesRoot.appendingPathComponent("images").path))

        #expect(FileManager.default.fileExists(atPath: stored.fileURL.path))
        #expect(await store.customArtwork(for: .background, gameKey: "0100000000ABCDEF") != nil)

        let defaultCaches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        #expect(!GameArtworkStore.shared.root.path.hasPrefix(defaultCaches.path))
        #expect(GameArtworkStore.shared.root.path.contains("Application Support/nxLaunch/artwork"))
    }

    @Test("Rejects data that isn't an image")
    func rejectsInvalidData() async throws {
        let root = try ArtworkTestSupport.makeTempDirectory("artwork-invalid")
        defer { ArtworkTestSupport.removeDirectory(root) }
        let store = GameArtworkStore(root: root)
        await #expect(throws: GameArtworkStoreError.unreadableImage) {
            try await store.setOverride(.icon, gameKey: "K", imageData: Data("nope".utf8), source: .file)
        }
        #expect(await store.overrides(for: "K").isEmpty)
    }

    @Test("Game keys are stable and filesystem-safe")
    func sanitizedKeys() {
        let withTitle = ArtworkTestSupport.game(titleID: "0100abc000def000", appURL: URL(fileURLWithPath: "/Games/A.app"))
        #expect(GameArtworkKey.sanitized(for: withTitle) == "0100ABC000DEF000")

        let appA = ArtworkTestSupport.game(titleID: "", appURL: URL(fileURLWithPath: "/Games/My Game: Deluxe.app"))
        let appB = ArtworkTestSupport.game(titleID: "", appURL: URL(fileURLWithPath: "/Other/My Game: Deluxe.app"))
        let keyA = GameArtworkKey.sanitized(for: appA)
        #expect(keyA == GameArtworkKey.sanitized(for: appA))
        #expect(keyA != GameArtworkKey.sanitized(for: appB))
        #expect(keyA.hasPrefix("My-Game--Deluxe-"))
        #expect(!keyA.contains("/"))
        #expect(!keyA.contains(" "))
    }

    @Test("Icon override invalidates GameAssetStore decodes and persisted colors")
    func iconOverrideInvalidatesAssetStore() async throws {
        let root = try ArtworkTestSupport.makeTempDirectory("artwork-asset-invalidate")
        defer { ArtworkTestSupport.removeDirectory(root) }
        let bundleIcon = root.appendingPathComponent("bundle.png")
        let overrideIcon = root.appendingPathComponent("override.png")
        try ArtworkTestSupport.imageData(width: 64, height: 64, red: 0.9, green: 0.1, blue: 0.1).write(to: bundleIcon)
        try ArtworkTestSupport.imageData(width: 64, height: 64, red: 0.1, green: 0.2, blue: 0.9).write(to: overrideIcon)
        let appURL = root.appendingPathComponent("Game.app")

        let assets = GameAssetStore(cacheRoot: root.appendingPathComponent("cache"), maxCachedImages: 4)
        let original = try #require(await assets.assets(for: appURL, iconURL: bundleIcon))
        #expect(await assets.hasCachedAsset(for: appURL))
        #expect(await assets.hasCachedColors(for: appURL))

        await assets.setIconOverride(overrideIcon, for: appURL)
        #expect(await assets.hasCachedAsset(for: appURL) == false)
        #expect(await assets.hasCachedColors(for: appURL) == false)
        #expect(await assets.effectiveIconURL(for: appURL, iconURL: bundleIcon) == overrideIcon)

        let updated = try #require(await assets.assets(for: appURL, iconURL: bundleIcon))
        let originalBlue = original.averageColor?.usingColorSpace(.sRGB)?.blueComponent ?? 0
        let updatedBlue = updated.averageColor?.usingColorSpace(.sRGB)?.blueComponent ?? 0
        #expect(updatedBlue > originalBlue)

        await assets.setIconOverride(nil, for: appURL)
        #expect(await assets.effectiveIconURL(for: appURL, iconURL: bundleIcon) == bundleIcon)
        #expect(await assets.hasCachedAsset(for: appURL) == false)
    }
}
