import AppKit

enum LauncherBackgroundStyle: String, Codable, CaseIterable {
    case dynamic
    case black
    case slate
    case red
    case blue
    case green
    case orange
    case yellow
    case purple
    case pink

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = LauncherBackgroundStyle(rawValue: raw) ?? .dynamic
    }

    var usesNeutralBorder: Bool {
        switch self {
        case .dynamic, .black, .slate: false
        case .red, .blue, .green, .orange, .yellow, .purple, .pink: true
        }
    }

    var swatchColor: NSColor? {
        switch self {
        case .dynamic: nil
        case .black: NSColor.black
        case .slate: NSColor(srgbRed: 0.32, green: 0.35, blue: 0.41, alpha: 1.0)
        case .red: NSColor(srgbRed: 0.86, green: 0.16, blue: 0.18, alpha: 1.0)
        case .blue: NSColor(srgbRed: 0.15, green: 0.42, blue: 0.94, alpha: 1.0)
        case .green: NSColor(srgbRed: 0.10, green: 0.66, blue: 0.32, alpha: 1.0)
        case .orange: NSColor(srgbRed: 0.94, green: 0.48, blue: 0.12, alpha: 1.0)
        case .yellow: NSColor(srgbRed: 0.93, green: 0.76, blue: 0.14, alpha: 1.0)
        case .purple: NSColor(srgbRed: 0.54, green: 0.25, blue: 0.92, alpha: 1.0)
        case .pink: NSColor(srgbRed: 0.92, green: 0.28, blue: 0.60, alpha: 1.0)
        }
    }
}

enum ScreensaverTimeout: Int, Codable, CaseIterable, Equatable {
    case off = 0
    case twoMinutes = 120
    case fiveMinutes = 300
    case tenMinutes = 600

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(Int.self)
        self = ScreensaverTimeout(rawValue: raw) ?? .fiveMinutes
    }

    var seconds: TimeInterval? {
        self == .off ? nil : TimeInterval(rawValue)
    }

    var displayName: String {
        switch self {
        case .off: "Off"
        case .twoMinutes: "2 min"
        case .fiveMinutes: "5 min"
        case .tenMinutes: "10 min"
        }
    }

    func cycled(by step: Int) -> ScreensaverTimeout {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .fiveMinutes }
        let nextIndex = (index + step + all.count) % all.count
        return all[nextIndex]
    }
}

enum ScreensaverStyle: String, Codable, CaseIterable, Equatable {
    case constellation
    case iconBounce
    case attractMode
    case pixelDust
    case starfield
    case mosaicWall
    case colorAura
    case waves
    case kaleidoscope
    case fireworks
    case random

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ScreensaverStyle(rawValue: raw) ?? .constellation
    }

    var displayName: String {
        switch self {
        case .constellation: "Constellation"
        case .iconBounce: "Icon Bounce"
        case .attractMode: "Attract Mode"
        case .pixelDust: "Pixel Dust"
        case .starfield: "Starfield"
        case .mosaicWall: "Mosaic Wall"
        case .colorAura: "Color Aura"
        case .waves: "Waves"
        case .kaleidoscope: "Kaleidoscope"
        case .fireworks: "Fireworks"
        case .random: "Random"
        }
    }

    func resolved() -> ScreensaverStyle {
        guard self == .random else { return self }
        let concrete: [ScreensaverStyle] = [
            .constellation,
            .iconBounce,
            .attractMode,
            .pixelDust,
            .starfield,
            .mosaicWall,
            .colorAura,
            .waves,
            .kaleidoscope,
            .fireworks,
        ]
        return concrete.randomElement() ?? .constellation
    }

    func cycled(by step: Int) -> ScreensaverStyle {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .constellation }
        let nextIndex = (index + step + all.count) % all.count
        return all[nextIndex]
    }
}

struct DisplayIdentity: Codable, Equatable, Hashable, Sendable {
    var vendorNumber: UInt32
    var modelNumber: UInt32
    var serialNumber: UInt32
    var isMirrored: Bool = false

    enum CodingKeys: String, CodingKey {
        case vendorNumber = "vendor_number"
        case modelNumber = "model_number"
        case serialNumber = "serial_number"
        case isMirrored = "is_mirrored"
    }

    init(vendorNumber: UInt32, modelNumber: UInt32, serialNumber: UInt32, isMirrored: Bool = false) {
        self.vendorNumber = vendorNumber
        self.modelNumber = modelNumber
        self.serialNumber = serialNumber
        self.isMirrored = isMirrored
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        vendorNumber = try container.decode(UInt32.self, forKey: .vendorNumber)
        modelNumber = try container.decode(UInt32.self, forKey: .modelNumber)
        serialNumber = try container.decode(UInt32.self, forKey: .serialNumber)
        isMirrored = try container.decodeIfPresent(Bool.self, forKey: .isMirrored) ?? false
    }
}

struct SavedDisplayPreference: Codable, Equatable, Sendable {
    var identity: DisplayIdentity
    var width: Int
    var height: Int
    var pixelWidth: Int
    var pixelHeight: Int
    var refreshRate: Double
    var hdrEnabled: Bool?

    enum CodingKeys: String, CodingKey {
        case identity
        case width
        case height
        case pixelWidth = "pixel_width"
        case pixelHeight = "pixel_height"
        case refreshRate = "refresh_rate"
        case hdrEnabled = "hdr_enabled"
    }
}

enum BatteryDisplayMode: String, Codable, CaseIterable, Equatable, Sendable {
    case off
    case battery
    case percentage

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = BatteryDisplayMode(rawValue: raw) ?? .battery
    }

    var displayName: String {
        switch self {
        case .off: "Off"
        case .battery: "Icon"
        case .percentage: "%"
        }
    }

    func cycled(by step: Int) -> BatteryDisplayMode {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .battery }
        return all[(index + step + all.count) % all.count]
    }
}

enum ReturnChordMode: String, Codable, CaseIterable, Equatable, Sendable {
    case startSelect = "start_select"
    case home
    case off

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ReturnChordMode(rawValue: raw) ?? .startSelect
    }

    var displayName: String {
        switch self {
        case .startSelect: "Start + Select"
        case .home: "Home"
        case .off: "Off"
        }
    }

    func cycled(by step: Int) -> ReturnChordMode {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .startSelect }
        return all[(index + step + all.count) % all.count]
    }
}

struct SavedAudioPreference: Codable, Equatable, Sendable {
    var uid: String?
    var name: String
}

struct LauncherConfig: Codable {
    static let compileSentinel = "@nxcompile"
    static let compileBundleID = "com.nxcompile.app"
    static let compileAppName = "nxCompile.app"

    var gamesDir: [String]
    var onlyNxnative: Bool
    var soundsEnabled: Bool
    var hapticsEnabled: Bool
    var keepScreenAwake: Bool
    var batteryDisplayMode: BatteryDisplayMode
    var returnChordMode: ReturnChordMode
    var pauseGameInBackground: Bool
    /// Closes Apple Games when the controller Home button launches it and shows nxLaunch instead.
    var interceptHomeButton: Bool
    var fullscreen: Bool
    var backgroundStyle: LauncherBackgroundStyle
    var onlineMetadataEnabled: Bool
    var heroBackdropEnabled: Bool
    var screensaverTimeout: ScreensaverTimeout
    var screensaverStyle: ScreensaverStyle
    var restoreDisplayOnQuit: Bool
    var showStartupProfilePicker: Bool
    var saveBackupDir: String?
    var savedDisplayPreferences: [SavedDisplayPreference]
    var savedAudioPreference: SavedAudioPreference?

    enum CodingKeys: String, CodingKey {
        case gamesDir = "games_dir"
        case onlyNxnative = "only_nxnative"
        case soundsEnabled = "sounds_enabled"
        case hapticsEnabled = "haptics_enabled"
        case keepScreenAwake = "keep_screen_awake"
        case batteryDisplayMode = "battery_display_mode"
        case returnChordMode = "return_chord_mode"
        case pauseGameInBackground = "pause_game_in_background"
        case interceptHomeButton = "intercept_home_button"
        case fullscreen
        case backgroundStyle = "background_style"
        case onlineMetadataEnabled = "online_metadata_enabled"
        case heroBackdropEnabled = "hero_backdrop_enabled"
        case screensaverTimeout = "screensaver_timeout"
        case screensaverStyle = "screensaver_style"
        case restoreDisplayOnQuit = "restore_display_on_quit"
        case showStartupProfilePicker = "show_startup_profile_picker"
        case saveBackupDir = "save_backup_dir"
        case savedDisplayPreferences = "saved_display_preferences"
        case savedAudioPreference = "saved_audio_preference"
    }

    private enum LegacyCodingKeys: String, CodingKey {
        case showBatteryPercentage = "show_battery_percentage"
    }

    static let defaultConfig = LauncherConfig(
        gamesDir: ["~/Applications/nxnative"],
        onlyNxnative: true,
        soundsEnabled: true,
        hapticsEnabled: true,
        keepScreenAwake: true,
        batteryDisplayMode: .battery,
        returnChordMode: .startSelect,
        pauseGameInBackground: false,
        interceptHomeButton: true,
        fullscreen: true,
        backgroundStyle: .dynamic,
        onlineMetadataEnabled: true,
        heroBackdropEnabled: true,
        screensaverTimeout: .fiveMinutes,
        screensaverStyle: .constellation,
        restoreDisplayOnQuit: true,
        showStartupProfilePicker: true,
        saveBackupDir: nil,
        savedDisplayPreferences: [],
        savedAudioPreference: nil
    )

    init(
        gamesDir: [String],
        onlyNxnative: Bool,
        soundsEnabled: Bool = true,
        hapticsEnabled: Bool = true,
        keepScreenAwake: Bool = true,
        batteryDisplayMode: BatteryDisplayMode = .battery,
        returnChordMode: ReturnChordMode = .startSelect,
        pauseGameInBackground: Bool = false,
        interceptHomeButton: Bool = true,
        fullscreen: Bool = true,
        backgroundStyle: LauncherBackgroundStyle = .dynamic,
        onlineMetadataEnabled: Bool = true,
        heroBackdropEnabled: Bool = true,
        screensaverTimeout: ScreensaverTimeout = .fiveMinutes,
        screensaverStyle: ScreensaverStyle = .constellation,
        restoreDisplayOnQuit: Bool = true,
        showStartupProfilePicker: Bool = true,
        saveBackupDir: String? = nil,
        savedDisplayPreferences: [SavedDisplayPreference] = [],
        savedAudioPreference: SavedAudioPreference? = nil
    ) {
        self.gamesDir = gamesDir
        self.onlyNxnative = onlyNxnative
        self.soundsEnabled = soundsEnabled
        self.hapticsEnabled = hapticsEnabled
        self.keepScreenAwake = keepScreenAwake
        self.batteryDisplayMode = batteryDisplayMode
        self.returnChordMode = returnChordMode
        self.pauseGameInBackground = pauseGameInBackground
        self.interceptHomeButton = interceptHomeButton
        self.fullscreen = fullscreen
        self.backgroundStyle = backgroundStyle
        self.onlineMetadataEnabled = onlineMetadataEnabled
        self.heroBackdropEnabled = heroBackdropEnabled
        self.screensaverTimeout = screensaverTimeout
        self.screensaverStyle = screensaverStyle
        self.restoreDisplayOnQuit = restoreDisplayOnQuit
        self.showStartupProfilePicker = showStartupProfilePicker
        self.saveBackupDir = saveBackupDir
        self.savedDisplayPreferences = savedDisplayPreferences
        self.savedAudioPreference = savedAudioPreference
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        gamesDir =
            try container.decodeIfPresent([String].self, forKey: .gamesDir) ?? ["~/Applications/nxnative"]
        onlyNxnative = try container.decodeIfPresent(Bool.self, forKey: .onlyNxnative) ?? true
        soundsEnabled = try container.decodeIfPresent(Bool.self, forKey: .soundsEnabled) ?? true
        hapticsEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        keepScreenAwake = try container.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? true
        if let mode = try container.decodeIfPresent(
            BatteryDisplayMode.self, forKey: .batteryDisplayMode
        ) {
            batteryDisplayMode = mode
        } else {
            let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
            let legacyShowPct = try legacy.decodeIfPresent(Bool.self, forKey: .showBatteryPercentage)
            batteryDisplayMode = legacyShowPct == true ? .percentage : .battery
        }
        returnChordMode =
            try container.decodeIfPresent(ReturnChordMode.self, forKey: .returnChordMode) ?? .startSelect
        pauseGameInBackground =
            try container.decodeIfPresent(Bool.self, forKey: .pauseGameInBackground) ?? false
        interceptHomeButton =
            try container.decodeIfPresent(Bool.self, forKey: .interceptHomeButton) ?? true
        fullscreen = try container.decodeIfPresent(Bool.self, forKey: .fullscreen) ?? true
        backgroundStyle =
            try container.decodeIfPresent(LauncherBackgroundStyle.self, forKey: .backgroundStyle)
                ?? .dynamic
        onlineMetadataEnabled =
            try container.decodeIfPresent(Bool.self, forKey: .onlineMetadataEnabled) ?? true
        heroBackdropEnabled =
            try container.decodeIfPresent(Bool.self, forKey: .heroBackdropEnabled) ?? true
        screensaverTimeout =
            try container.decodeIfPresent(ScreensaverTimeout.self, forKey: .screensaverTimeout)
                ?? .fiveMinutes
        screensaverStyle =
            try container.decodeIfPresent(ScreensaverStyle.self, forKey: .screensaverStyle)
                ?? .constellation
        restoreDisplayOnQuit =
            try container.decodeIfPresent(Bool.self, forKey: .restoreDisplayOnQuit) ?? true
        showStartupProfilePicker =
            try container.decodeIfPresent(Bool.self, forKey: .showStartupProfilePicker) ?? true
        saveBackupDir = try container.decodeIfPresent(String.self, forKey: .saveBackupDir)
        savedDisplayPreferences =
            try container.decodeIfPresent([SavedDisplayPreference].self, forKey: .savedDisplayPreferences)
                ?? []
        savedAudioPreference = try container.decodeIfPresent(
            SavedAudioPreference.self, forKey: .savedAudioPreference
        )
    }

    func applying(_ appearance: ProfileAppearance?) -> LauncherConfig {
        guard let appearance else { return self }
        var resolved = self
        if let backgroundStyle = appearance.backgroundStyle {
            resolved.backgroundStyle = backgroundStyle
        }
        if let heroBackdropEnabled = appearance.heroBackdropEnabled {
            resolved.heroBackdropEnabled = heroBackdropEnabled
        }
        if let screensaverStyle = appearance.screensaverStyle {
            resolved.screensaverStyle = screensaverStyle
        }
        return resolved
    }

    static var configURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return
            home
                .appendingPathComponent(".config", isDirectory: true)
                .appendingPathComponent("nxlaunch", isDirectory: true)
                .appendingPathComponent("config.json", isDirectory: false)
    }

    static func loadOrCreate() -> LauncherConfig {
        let url = configURL
        let fm = FileManager.default

        if !fm.fileExists(atPath: url.path) {
            let initialConfig =
                nxCompileGamesDir() != nil
                    ? LauncherConfig(
                        gamesDir: [compileSentinel],
                        onlyNxnative: defaultConfig.onlyNxnative,
                        soundsEnabled: defaultConfig.soundsEnabled,
                        hapticsEnabled: defaultConfig.hapticsEnabled,
                        keepScreenAwake: defaultConfig.keepScreenAwake,
                        batteryDisplayMode: defaultConfig.batteryDisplayMode,
                        fullscreen: defaultConfig.fullscreen,
                        backgroundStyle: defaultConfig.backgroundStyle
                    )
                    : defaultConfig
            let dir = url.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(initialConfig) {
                try? data.write(to: url, options: .atomic)
            }
            return initialConfig
        }

        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(LauncherConfig.self, from: data)
        else {
            return defaultConfig
        }
        return decoded
    }

    func save() {
        let dir = Self.configURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(self) {
            try? data.write(to: Self.configURL, options: .atomic)
        }
    }

    /// Returns the nxCompile output directory if installed, or nil otherwise.
    static func nxCompileGamesDir() -> String? {
        let fm = FileManager.default
        let homeApps = fm.homeDirectoryForCurrentUser.appendingPathComponent(
            "Applications", isDirectory: true
        )
        let systemPath = "/Applications/\(compileAppName)"
        let userPath = homeApps.appendingPathComponent(compileAppName).path

        let isInstalled =
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: compileBundleID) != nil
                || fm.fileExists(atPath: systemPath)
                || fm.fileExists(atPath: userPath)
        guard isInstalled else { return nil }

        return compileGamesDir(from: UserDefaults(suiteName: compileBundleID))
    }

    static func compileGamesDir(from defaults: UserDefaults?) -> String {
        let outputMode = defaults?.string(forKey: "outputMode") ?? "applications"
        let customPath =
            defaults?.string(forKey: "gamesRootPath")?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? ""
        if outputMode == "custom", !customPath.isEmpty {
            return customPath
        }
        return "/Applications"
    }

    func expandedDirectories() -> [URL] {
        gamesDir.map { raw in
            let resolved =
                raw == Self.compileSentinel
                    ? (Self.nxCompileGamesDir() ?? "/Applications")
                    : raw
            let expanded = (resolved as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true)
        }
    }
}
