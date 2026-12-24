import Foundation
@testable import nxLaunchCore
import Testing

@Suite("Config")
struct ConfigTests {
    @Test("Background style decodes known values and falls back to dynamic")
    func backgroundStyleDecoding() throws {
        let json = #"["dynamic", "black", "pink", "unknown_theme"]"#
        let data = try #require(json.data(using: .utf8))
        let decoded = try JSONDecoder().decode([LauncherBackgroundStyle].self, from: data)
        #expect(decoded == [.dynamic, .black, .pink, .dynamic])
    }

    @Test("Background style neutral border and swatch tokens")
    func backgroundStyleProperties() {
        #expect(!LauncherBackgroundStyle.dynamic.usesNeutralBorder)
        #expect(!LauncherBackgroundStyle.black.usesNeutralBorder)
        #expect(!LauncherBackgroundStyle.slate.usesNeutralBorder)
        #expect(LauncherBackgroundStyle.red.usesNeutralBorder)
        #expect(LauncherBackgroundStyle.yellow.usesNeutralBorder)
        #expect(LauncherBackgroundStyle.pink.usesNeutralBorder)

        #expect(LauncherBackgroundStyle.dynamic.swatchColor == nil)
        for style in LauncherBackgroundStyle.allCases where style != .dynamic {
            #expect(style.swatchColor != nil)
        }
    }

    @Test("LauncherConfig decodes partial JSON with defaults")
    func configPartialDecode() throws {
        let json = #"{"only_nxnative": false, "background_style": "blue"}"#
        let data = try #require(json.data(using: .utf8))
        let config = try JSONDecoder().decode(LauncherConfig.self, from: data)

        #expect(config.gamesDir == ["~/Applications/nxnative"])
        #expect(config.onlyNxnative == false)
        #expect(config.soundsEnabled == true)
        #expect(config.hapticsEnabled == true)
        #expect(config.keepScreenAwake == true)
        #expect(config.batteryDisplayMode == .battery)
        #expect(config.returnChordMode == .startSelect)
        #expect(config.pauseGameInBackground == false)
        #expect(config.fullscreen == true)
        #expect(config.backgroundStyle == .blue)
        #expect(config.onlineMetadataEnabled == true)
        #expect(config.heroBackdropEnabled == true)
        #expect(config.screensaverTimeout == .fiveMinutes)
        #expect(config.screensaverStyle == .constellation)
        #expect(config.restoreDisplayOnQuit == true)
        #expect(config.showStartupProfilePicker == true)
    }

    @Test("showStartupProfilePicker decodes explicit false and round-trips")
    func showStartupProfilePickerDecoding() throws {
        let json = #"{"show_startup_profile_picker": false}"#
        let data = try #require(json.data(using: .utf8))
        let config = try JSONDecoder().decode(LauncherConfig.self, from: data)
        #expect(config.showStartupProfilePicker == false)

        let roundTripped = try JSONDecoder().decode(LauncherConfig.self, from: JSONEncoder().encode(config))
        #expect(roundTripped.showStartupProfilePicker == false)
        #expect(LauncherConfig.defaultConfig.showStartupProfilePicker == true)
    }

    @Test("ReturnChordMode decodes known values, falls back on unknown, and cycles cleanly")
    func returnChordModeBehavior() throws {
        let json = #"["start_select", "home", "off", "unknown_chord"]"#
        let data = try #require(json.data(using: .utf8))
        let decoded = try JSONDecoder().decode([ReturnChordMode].self, from: data)
        #expect(decoded == [.startSelect, .home, .off, .startSelect])

        #expect(ReturnChordMode.startSelect.cycled(by: 1) == .home)
        #expect(ReturnChordMode.home.cycled(by: 1) == .off)
        #expect(ReturnChordMode.off.cycled(by: 1) == .startSelect)
        #expect(ReturnChordMode.startSelect.cycled(by: -1) == .off)
    }

    @Test("pauseGameInBackground decodes explicit true and round-trips")
    func pauseGameInBackgroundDecoding() throws {
        let json = #"{"pause_game_in_background": true}"#
        let data = try #require(json.data(using: .utf8))
        let config = try JSONDecoder().decode(LauncherConfig.self, from: data)
        #expect(config.pauseGameInBackground == true)

        let roundTripped = try JSONDecoder().decode(LauncherConfig.self, from: JSONEncoder().encode(config))
        #expect(roundTripped.pauseGameInBackground == true)
        #expect(LauncherConfig.defaultConfig.pauseGameInBackground == false)
    }

    @Test("interceptHomeButton defaults on, decodes explicit false, and round-trips")
    func interceptHomeButtonDecoding() throws {
        #expect(LauncherConfig.defaultConfig.interceptHomeButton == true)

        let legacy = try JSONDecoder().decode(LauncherConfig.self, from: Data(#"{"only_nxnative": true}"#.utf8))
        #expect(legacy.interceptHomeButton == true)

        let json = #"{"intercept_home_button": false}"#
        let data = try #require(json.data(using: .utf8))
        let config = try JSONDecoder().decode(LauncherConfig.self, from: data)
        #expect(config.interceptHomeButton == false)

        let encoded = try JSONEncoder().encode(config)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["intercept_home_button"] as? Bool == false)

        let roundTripped = try JSONDecoder().decode(LauncherConfig.self, from: encoded)
        #expect(roundTripped.interceptHomeButton == false)
    }

    @Test("restoreDisplayOnQuit decodes explicit false and round-trips")
    func restoreDisplayOnQuitDecoding() throws {
        let json = #"{"restore_display_on_quit": false}"#
        let data = try #require(json.data(using: .utf8))
        let config = try JSONDecoder().decode(LauncherConfig.self, from: data)
        #expect(config.restoreDisplayOnQuit == false)

        let roundTripped = try JSONDecoder().decode(LauncherConfig.self, from: JSONEncoder().encode(config))
        #expect(roundTripped.restoreDisplayOnQuit == false)
        #expect(LauncherConfig.defaultConfig.restoreDisplayOnQuit == true)
    }

    @Test("ScreensaverStyle decodes known values, falls back on unknown, cycles, and resolves random")
    func screensaverStyleBehavior() throws {
        let json = #"["constellation", "iconBounce", "attractMode", "pixelDust", "starfield", "mosaicWall", "colorAura", "waves", "kaleidoscope", "fireworks", "random", "unknown_style"]"#
        let data = try #require(json.data(using: .utf8))
        let decoded = try JSONDecoder().decode([ScreensaverStyle].self, from: data)
        #expect(decoded == [.constellation, .iconBounce, .attractMode, .pixelDust, .starfield, .mosaicWall, .colorAura, .waves, .kaleidoscope, .fireworks, .random, .constellation])

        #expect(ScreensaverStyle.constellation.cycled(by: 1) == .iconBounce)
        #expect(ScreensaverStyle.iconBounce.cycled(by: 1) == .attractMode)
        #expect(ScreensaverStyle.attractMode.cycled(by: 1) == .pixelDust)
        #expect(ScreensaverStyle.pixelDust.cycled(by: 1) == .starfield)
        #expect(ScreensaverStyle.starfield.cycled(by: 1) == .mosaicWall)
        #expect(ScreensaverStyle.mosaicWall.cycled(by: 1) == .colorAura)
        #expect(ScreensaverStyle.colorAura.cycled(by: 1) == .waves)
        #expect(ScreensaverStyle.waves.cycled(by: 1) == .kaleidoscope)
        #expect(ScreensaverStyle.kaleidoscope.cycled(by: 1) == .fireworks)
        #expect(ScreensaverStyle.fireworks.cycled(by: 1) == .random)
        #expect(ScreensaverStyle.random.cycled(by: 1) == .constellation)
        #expect(ScreensaverStyle.constellation.cycled(by: -1) == .random)

        #expect(ScreensaverStyle.iconBounce.resolved() == .iconBounce)
        for _ in 0 ..< 10 {
            #expect(ScreensaverStyle.random.resolved() != .random)
        }
    }

    @Test("ScreensaverTimeout decodes known values, falls back on unknown, and cycles cleanly")
    func screensaverTimeoutBehavior() throws {
        let json = #"[0, 120, 300, 600, 999]"#
        let data = try #require(json.data(using: .utf8))
        let decoded = try JSONDecoder().decode([ScreensaverTimeout].self, from: data)
        #expect(decoded == [.off, .twoMinutes, .fiveMinutes, .tenMinutes, .fiveMinutes])

        #expect(ScreensaverTimeout.off.seconds == nil)
        #expect(ScreensaverTimeout.twoMinutes.seconds == 120)
        #expect(ScreensaverTimeout.off.cycled(by: 1) == .twoMinutes)
        #expect(ScreensaverTimeout.off.cycled(by: -1) == .tenMinutes)
        #expect(ScreensaverTimeout.tenMinutes.cycled(by: 1) == .off)
    }

    @Test("LauncherConfig round-trips and expands tilde directories")
    func configRoundTripAndExpand() throws {
        let original = LauncherConfig(
            gamesDir: ["~/Games", "/Applications/Games"],
            onlyNxnative: false,
            soundsEnabled: false,
            hapticsEnabled: false,
            keepScreenAwake: false,
            batteryDisplayMode: .percentage,
            fullscreen: false,
            backgroundStyle: .purple,
            onlineMetadataEnabled: false,
            heroBackdropEnabled: false,
            screensaverTimeout: .tenMinutes,
            screensaverStyle: .iconBounce
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(LauncherConfig.self, from: data)

        #expect(decoded.gamesDir == original.gamesDir)
        #expect(decoded.onlyNxnative == false)
        #expect(decoded.soundsEnabled == false)
        #expect(decoded.hapticsEnabled == false)
        #expect(decoded.keepScreenAwake == false)
        #expect(decoded.batteryDisplayMode == .percentage)
        #expect(decoded.fullscreen == false)
        #expect(decoded.backgroundStyle == .purple)
        #expect(decoded.onlineMetadataEnabled == false)
        #expect(decoded.heroBackdropEnabled == false)
        #expect(decoded.screensaverTimeout == .tenMinutes)
        #expect(decoded.screensaverStyle == .iconBounce)

        let expanded = decoded.expandedDirectories()
        #expect(expanded.count == 2)
        #expect(!expanded[0].path.contains("~"))
        #expect(expanded[1].path == "/Applications/Games")
    }

    @Test("nxCompile bundle ID is com.nxcompile.app and resolves custom gamesRootPath")
    func nxCompileDefaultsResolution() throws {
        #expect(LauncherConfig.compileBundleID == "com.nxcompile.app")

        let suiteName = "com.nxlaunch.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        #expect(LauncherConfig.compileGamesDir(from: defaults) == "/Applications")

        defaults.set("custom", forKey: "outputMode")
        defaults.set("  /Volumes/Development/Games  ", forKey: "gamesRootPath")
        #expect(LauncherConfig.compileGamesDir(from: defaults) == "/Volumes/Development/Games")

        defaults.set("applications", forKey: "outputMode")
        #expect(LauncherConfig.compileGamesDir(from: defaults) == "/Applications")
    }

    @Test("Round-trips saved display and audio preferences and defaults cleanly when omitted")
    func savedDisplayAndAudioPreferences() throws {
        let displayPref = SavedDisplayPreference(
            identity: DisplayIdentity(vendorNumber: 1552, modelNumber: 4096, serialNumber: 42),
            width: 3840,
            height: 2160,
            pixelWidth: 3840,
            pixelHeight: 2160,
            refreshRate: 120,
            hdrEnabled: true
        )
        let audioPref = SavedAudioPreference(uid: "AppleUSBAudioEngine:123", name: "USB DAC")
        let original = LauncherConfig(
            gamesDir: ["~/Applications/nxnative"],
            onlyNxnative: true,
            savedDisplayPreferences: [displayPref],
            savedAudioPreference: audioPref
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(LauncherConfig.self, from: data)
        #expect(decoded.savedDisplayPreferences == [displayPref])
        #expect(decoded.savedAudioPreference == audioPref)

        let legacyData = Data(#"{ "only_nxnative": true }"#.utf8)
        let legacyDecoded = try JSONDecoder().decode(LauncherConfig.self, from: legacyData)
        #expect(legacyDecoded.savedDisplayPreferences.isEmpty)
        #expect(legacyDecoded.savedAudioPreference == nil)
    }

    @MainActor
    @Test("Matches mirrored display preferences without leaking to unmirrored desktop display")
    func mirroredDisplayPreferenceMatching() {
        let desktop = DisplayIdentity(vendorNumber: 1, modelNumber: 1, serialNumber: 1, isMirrored: false)
        let desktopMirrored = DisplayIdentity(vendorNumber: 1, modelNumber: 1, serialNumber: 1, isMirrored: true)
        let tv = DisplayIdentity(vendorNumber: 20972, modelNumber: 38483, serialNumber: 65536, isMirrored: false)

        let tvPref = SavedDisplayPreference(
            identity: tv,
            width: 1920,
            height: 1080,
            pixelWidth: 1920,
            pixelHeight: 1080,
            refreshRate: 120,
            hdrEnabled: false
        )

        #expect(DisplayManager.matchingPreference(for: desktop, mirrorMemberIdentities: [], in: [tvPref]) == nil)
        #expect(DisplayManager.matchingPreference(for: desktopMirrored, mirrorMemberIdentities: [tv], in: [tvPref]) == tvPref)
    }
}
