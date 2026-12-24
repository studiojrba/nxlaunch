import AppKit
import Foundation
@testable import nxLaunchCore
import Testing

@MainActor
private func waitUntil(timeout: TimeInterval = 10, _ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline {
            return false
        }
        try? await Task.sleep(nanoseconds: 20_000_000)
    }
    return true
}

/// Isolated editor stack: temp artwork/asset stores, in-memory API key, and a bundle-icon writer that
/// is routed to the Finder-icon path with a recording setter, so no real bundle is ever modified.
@MainActor
private struct EditorHarness {
    let root: URL
    let game: GameEntry
    let setter: RecordingIconSetter
    let artworkStore: GameArtworkStore
    let assetStore: GameAssetStore
    let coordinator: GameArtworkCoordinator
    let editor: GameArtworkEditorView

    init() throws {
        root = try ArtworkTestSupport.makeTempDirectory("artwork-editor")
        let appURL = root.appendingPathComponent("Editor Game.app")
        game = ArtworkTestSupport.game(title: "Editor Game", titleID: "", appURL: appURL)
        artworkStore = GameArtworkStore(root: root.appendingPathComponent("artwork"))
        assetStore = GameAssetStore(cacheRoot: root.appendingPathComponent("cache"), maxCachedImages: 8)
        let backups = root.appendingPathComponent("app-icons")
        let setter = RecordingIconSetter()
        self.setter = setter
        let developer = CommandResult(status: 0, output: "Authority=Developer ID Application\nTeamIdentifier=ABCDE12345")
        coordinator = GameArtworkCoordinator(
            artworkStore: artworkStore,
            assetStore: assetStore,
            makeIconWriter: {
                AppBundleIconWriter(
                    backupsRoot: backups,
                    runner: ScriptedCommandRunner(codesignDisplayOverride: developer),
                    iconSetter: setter
                )
            }
        )
        editor = GameArtworkEditorView(
            frame: NSRect(x: 0, y: 0, width: 1920, height: 1080),
            service: SteamGridDBService(http: URLSessionDataLoader(), keyStore: InMemoryKeyStore()),
            keyManager: SteamGridDBKeyManager(store: InMemoryKeyStore())
        )
    }

    func present() {
        editor.present(
            for: game,
            coordinator: coordinator,
            controllerStatus: ControllerStatus(connected: false, batteryText: nil, glyphs: ControllerGlyphs())
        )
        editor.layoutSubtreeIfNeeded()
    }
}

@Suite("Artwork editor UI state")
struct GameArtworkEditorViewTests {
    @MainActor
    @Test("Hero shows the logo in place of the title and falls back to text when absent")
    func heroLogoFallback() {
        let details = HeroDetailsView()
        details.updateLayout(for: CGSize(width: 1920, height: 1080))
        details.configure(title: "Logo Game", metadata: nil, fallbackSubtitle: nil, lastPlayedText: nil)
        #expect(details.isShowingLogo == false)
        #expect(details.displayedTitle == "Logo Game")

        let logo = NSImage(size: NSSize(width: 800, height: 200))
        details.setLogo(logo)
        #expect(details.isShowingLogo)

        // Re-configuring the same title keeps the logo; switching games falls back to text.
        details.configure(title: "Logo Game", metadata: nil, fallbackSubtitle: nil, lastPlayedText: nil)
        #expect(details.isShowingLogo)
        details.configure(title: "Other Game", metadata: nil, fallbackSubtitle: nil, lastPlayedText: nil)
        #expect(details.isShowingLogo == false)
        #expect(details.displayedTitle == "Other Game")

        details.setLogo(logo)
        details.setLogo(nil)
        #expect(details.isShowingLogo == false)
    }

    @MainActor
    @Test("Tabs cycle with L1/R1-style deltas and Q/E keys; Esc closes from the actions view")
    func tabsAndKeyboard() throws {
        let harness = try EditorHarness()
        defer { ArtworkTestSupport.removeDirectory(harness.root) }
        harness.present()
        let editor = harness.editor

        #expect(editor.activeSlot == .icon)
        #expect(editor.mode == .actions)
        #expect(editor.banner.text.contains(".app bundle"))
        editor.switchTab(1)
        #expect(editor.activeSlot == .background)
        #expect(editor.banner.text == GameArtworkSlot.background.helpText)
        editor.switchTab(-2)
        #expect(editor.activeSlot == .logo)
        #expect(editor.handleKeyDown(keyCode: 14, chars: "e", isRepeat: false) == .handled)
        #expect(editor.activeSlot == .icon)
        #expect(editor.handleKeyDown(keyCode: 12, chars: "q", isRepeat: false) == .handled)
        #expect(editor.activeSlot == .logo)

        #expect(editor.slotPanel.selectedAction == .chooseFile)
        _ = editor.handleKeyDown(keyCode: 125, chars: nil, isRepeat: false)
        #expect(editor.slotPanel.selectedAction == .browse)
        #expect(editor.handleBack() == false)
        #expect(editor.handleKeyDown(keyCode: 53, chars: nil, isRepeat: false) == .close)
        editor.dismiss()
    }

    @MainActor
    @Test("Browse without an API key shows the inline key prompt and Back returns to actions")
    func browseNeedsKey() throws {
        let harness = try EditorHarness()
        defer { ArtworkTestSupport.removeDirectory(harness.root) }
        harness.present()
        let editor = harness.editor

        editor.slotPanel.select(.browse)
        editor.confirmCurrent()
        #expect(editor.mode == .browse)
        #expect(editor.browser.hasAPIKey == false)
        #expect(editor.browser.focus == .keyField)

        #expect(editor.handleBack())
        #expect(editor.mode == .actions)
        editor.dismiss()
    }

    @MainActor
    @Test("Applying a dropped file sets the override, updates caches, and syncs the bundle icon")
    func applyAndResetFlow() async throws {
        let harness = try EditorHarness()
        defer { ArtworkTestSupport.removeDirectory(harness.root) }
        harness.present()
        let editor = harness.editor
        #expect(await waitUntil { editor.slotPanel.preview.currentStateDescription != "loading" })
        #expect(editor.slotPanel.isEnabled(.resetSlot) == false)
        #expect(editor.slotPanel.isEnabled(.resetAll) == false)

        let fileURL = harness.root.appendingPathComponent("dropped.png")
        try ArtworkTestSupport.imageData(width: 600, height: 600).write(to: fileURL)
        editor.applyFile(fileURL, source: .dragAndDrop)

        #expect(await waitUntil { editor.overrides[.icon] != nil && !editor.isApplying })
        #expect(editor.overrides[.icon]?.record.source == .dragAndDrop)
        #expect(editor.slotPanel.isEnabled(.resetSlot))
        #expect(await waitUntil { editor.slotPanel.preview.currentStateDescription == "custom" })
        #expect(editor.slotPanel.preview.badgeText == "Custom")
        #expect(editor.slotPanel.preview.sizeText == "600×600")
        let overrideURL = try #require(editor.overrides[.icon]?.fileURL)
        #expect(await harness.assetStore.effectiveIconURL(for: harness.game.appURL, iconURL: nil) == overrideURL)

        await harness.coordinator.waitForBundleSync(for: harness.game)
        #expect(harness.coordinator.status(for: harness.game) == .succeeded("macOS app icon updated · Finder custom icon"))
        #expect(harness.setter.recordedCalls.count == 1)

        editor.resetCurrentSlot()
        #expect(await waitUntil { editor.overrides[.icon] == nil && !editor.isApplying })
        #expect(await harness.assetStore.effectiveIconURL(for: harness.game.appURL, iconURL: nil) == nil)
        await harness.coordinator.waitForBundleSync(for: harness.game)
        #expect(harness.setter.recordedCalls.last == .some(nil))
        #expect(await harness.artworkStore.overrides(for: GameArtworkKey.sanitized(for: harness.game)).isEmpty)
        editor.dismiss()
    }

    @MainActor
    @Test("Game Options lists the Artwork & App Icon row beside Save Data")
    func gameOptionsArtworkRow() async throws {
        let root = try ArtworkTestSupport.makeTempDirectory("options-row")
        defer { ArtworkTestSupport.removeDirectory(root) }
        let appURL = try ArtworkTestSupport.makeTestApp(in: root, name: "OptionsGame", adhocSign: false)
        let game = ArtworkTestSupport.game(title: "Options Game", titleID: "", appURL: appURL)
        let options = GameOptionsView(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080))
        var requested: GameEntry?
        options.onEditArtwork = { requested = $0 }

        options.present(
            for: game,
            icon: nil,
            controllerStatus: ControllerStatus(connected: false, batteryText: nil, glyphs: ControllerGlyphs())
        )

        #expect(await waitUntil { options.actionRowTitles.contains(GameOptionsView.artworkRowTitle) })
        options.confirmCurrentRow()
        #expect(requested == game)
        options.dismiss()
    }
}
