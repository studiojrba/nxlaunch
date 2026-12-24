import AppKit
@testable import nxLaunchCore
import Testing

@Suite("SettingsView")
struct SettingsViewTests {
    @MainActor
    @Test("All tabs fit on 1080p without scrolling")
    func allTabsFitOn1080pWithoutScrolling() {
        let size = NSSize(width: 1920, height: 1080)
        let host = NSView(frame: NSRect(origin: .zero, size: size))
        let settings = SettingsView(frame: host.bounds)
        settings.autoresizingMask = [.width, .height]
        host.addSubview(settings)

        var expectedCardFrame: NSRect?
        for tab in SettingsView.Tab.allCases {
            settings.present(
                with: LauncherConfig.defaultConfig,
                controllerStatus: ControllerStatus(connected: false, glyphs: ControllerGlyphs()),
                tab: tab
            )
            host.layoutSubtreeIfNeeded()
            settings.layoutSubtreeIfNeeded()

            let expectedRadius = round(24 * UIScale.factor(for: size))
            let card = findCard(in: settings, cornerRadius: expectedRadius)
            let scrollView = card?.subviews.compactMap { $0 as? NSScrollView }.first
            #expect(card != nil)
            #expect(scrollView != nil)

            if let card, let scrollView, let docView = scrollView.documentView {
                if let expectedCardFrame {
                    #expect(card.frame == expectedCardFrame, "Tab \(tab) shifted card frame from \(expectedCardFrame) to \(card.frame)")
                } else {
                    expectedCardFrame = card.frame
                }
                #expect(card.frame.height <= size.height - 48 + 0.5, "Tab \(tab) exceeded 1080p cap")
                #expect(
                    scrollView.contentView.bounds.height + 0.5 >= docView.frame.height,
                    "Tab \(tab) required scrolling on 1080p (viewport \(scrollView.contentView.bounds.height) < content \(docView.frame.height))"
                )
            }
        }
    }

    @MainActor
    @Test("Clamps card height within viewport at 1080p, 720p, and minimum window size")
    func clampsCardHeightWithinViewport() {
        for size in [NSSize(width: 1920, height: 1080), NSSize(width: 1280, height: 720), NSSize(width: 800, height: 540)] {
            let host = NSView(frame: NSRect(origin: .zero, size: size))
            let settings = SettingsView(frame: host.bounds)
            settings.autoresizingMask = [.width, .height]
            host.addSubview(settings)

            host.layoutSubtreeIfNeeded()
            settings.layoutSubtreeIfNeeded()

            let expectedRadius = round(24 * UIScale.factor(for: size))
            let card = findCard(in: settings, cornerRadius: expectedRadius)
            #expect(card != nil)
            if let card {
                #expect(card.frame.minY >= 0, "Card minY \(card.frame.minY) clipped below 0 at \(size)")
                #expect(card.frame.maxY <= size.height, "Card maxY \(card.frame.maxY) clipped above \(size.height) at \(size)")
                #expect(card.frame.height <= size.height - 48 + 0.5)
            }
        }
    }

    @MainActor
    @Test("Opening with screensaverStyle initialRow selects the Appearance tab")
    func initialRowSelectsOwningTab() {
        let settings = SettingsView(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080))
        settings.present(
            with: LauncherConfig.defaultConfig,
            controllerStatus: ControllerStatus(connected: false, glyphs: ControllerGlyphs()),
            initialRow: .screensaverStyle
        )
        #expect(settings.activeTab == .appearance)
    }

    @MainActor
    @Test("Startup profile picker toggle belongs to Library tab and flips config cleanly")
    func startupProfilePickerToggle() {
        #expect(SettingsView.Row.showStartupProfilePicker.tab == .library)
        var config = LauncherConfig.defaultConfig
        #expect(config.showStartupProfilePicker == true)
        let first = SettingsConfigController.toggle(row: .showStartupProfilePicker, config: &config)
        #expect(first?.needsRescan == false)
        #expect(first?.sound == .toggleOff)
        #expect(config.showStartupProfilePicker == false)
        let second = SettingsConfigController.toggle(row: .showStartupProfilePicker, config: &config)
        #expect(second?.sound == .toggleOn)
        #expect(config.showStartupProfilePicker == true)
    }

    @MainActor
    @Test("Quick-Return Shortcut and Pause Game in Background belong to Controls tab")
    func inGameSwitcherRowsBelongToControllersTab() {
        #expect(SettingsView.Row.returnChordMode.tab == .controllers)
        #expect(SettingsView.Row.pauseGameInBackground.tab == .controllers)

        let totalItems = SettingsConfigController.sections.reduce(0) { $0 + $1.items.count }
        #expect(totalItems == SettingsView.Row.allCases.count)
    }

    @MainActor
    @Test("Intercept Home Button row is the last Controls row and toggles config")
    func interceptHomeButtonRow() {
        #expect(SettingsView.Row.interceptHomeButton.tab == .controllers)
        let titles = SettingsConfigController.sections.flatMap(\.items)
        #expect(titles.count == SettingsView.Row.allCases.count)
        #expect(titles[SettingsView.Row.interceptHomeButton.rawValue] == "Intercept Home Button (Replace Apple Games)")
        #expect(titles[SettingsView.Row.pauseGameInBackground.rawValue] == "Pause Game in Background")

        var config = LauncherConfig.defaultConfig
        let off = SettingsConfigController.toggle(row: .interceptHomeButton, config: &config)
        #expect(off?.needsRescan == false)
        #expect(off?.sound == .toggleOff)
        #expect(config.interceptHomeButton == false)

        var lastCustomDir: String?
        let on = SettingsConfigController.cycle(
            row: .interceptHomeButton, step: 1, isRepeat: false, config: &config, lastCustomGamesDir: &lastCustomDir
        )
        #expect(on?.sound == .toggleOn)
        #expect(config.interceptHomeButton == true)
    }

    @MainActor
    @Test("Fullscreen Mode and UI Sounds live in Display & Audio tab")
    func displayAndAudioTabOwnsFullscreenAndSounds() {
        let videoRows = VideoOptionsView.Row.allCases
        #expect(videoRows.contains(.fullscreen))
        #expect(videoRows.contains(.uiSounds))
        #expect(SettingsView.Tab.allCases == [.library, .saves, .video, .appearance, .controllers])
    }

    @MainActor
    @Test("Pause Game in Background is disabled and cannot toggle on when Quick-Return is Off")
    func pauseGameInBackgroundDisabledWhenQuickReturnOff() {
        var config = LauncherConfig.defaultConfig
        config.returnChordMode = .off
        config.pauseGameInBackground = false

        let blockedResult = SettingsConfigController.toggle(row: .pauseGameInBackground, config: &config)
        #expect(blockedResult?.sound == .blocked)
        #expect(config.pauseGameInBackground == false)

        config.returnChordMode = .home
        let enabledResult = SettingsConfigController.toggle(row: .pauseGameInBackground, config: &config)
        #expect(enabledResult?.sound == .toggleOn)
        #expect(config.pauseGameInBackground == true)

        // Cycling from .home forward (+1) moves to .off and clears pauseGameInBackground
        var lastCustomDir: String?
        _ = SettingsConfigController.cycle(
            row: .returnChordMode,
            step: 1,
            isRepeat: false,
            config: &config,
            lastCustomGamesDir: &lastCustomDir
        )
        #expect(config.returnChordMode == .off)
        #expect(config.pauseGameInBackground == false)
    }

    @MainActor
    private func findCard(in view: NSView, cornerRadius: CGFloat) -> NSView? {
        for subview in view.subviews {
            if subview.layer?.cornerRadius == cornerRadius {
                return subview
            }
            if let nested = findCard(in: subview, cornerRadius: cornerRadius) {
                return nested
            }
        }
        return nil
    }
}
