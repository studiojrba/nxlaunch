import Foundation

enum SettingsConfigController {
    struct SectionSpec {
        let tab: SettingsView.Tab
        let header: String
        let items: [String]
    }

    static let sections: [SectionSpec] = [
        SectionSpec(
            tab: .library,
            header: "GAME LIBRARY",
            items: [
                "Games Folder",
                "Filter to nxnative Games",
                "Online Game Info",
                "Rescan Library",
            ]
        ),
        SectionSpec(
            tab: .library,
            header: "ONLINE ARTWORK",
            items: [
                "SteamGridDB API Key",
            ]
        ),
        SectionSpec(
            tab: .library,
            header: "PROFILES",
            items: [
                "Startup Profile Picker",
            ]
        ),
        SectionSpec(
            tab: .appearance,
            header: "THEME",
            items: [
                "Background Theme",
                "Backdrop Artwork",
            ]
        ),
        SectionSpec(
            tab: .appearance,
            header: "SCREENSAVER",
            items: [
                "Idle Timer",
                "Style",
            ]
        ),
        SectionSpec(
            tab: .appearance,
            header: "POWER",
            items: [
                "Keep Screen Awake",
            ]
        ),
        SectionSpec(
            tab: .controllers,
            header: "CONTROLLER",
            items: [
                "Haptics",
                "Battery Display",
            ]
        ),
        SectionSpec(
            tab: .controllers,
            header: "IN-GAME SWITCHER",
            items: [
                "Quick-Return Shortcut",
                "Pause Game in Background",
            ]
        ),
        SectionSpec(
            tab: .controllers,
            header: "HOME BUTTON",
            items: [
                "Intercept Home Button (Replace Apple Games)",
            ]
        ),
    ]

    private static let presetDirs = [
        "~/Applications/nxnative",
        "~/Applications",
        "/Applications",
    ]

    static func availablePresets(
        currentDir: String?,
        lastCustomGamesDir: inout String?
    ) -> [String] {
        var presets = presetDirs
        if LauncherConfig.nxCompileGamesDir() != nil {
            presets.append(LauncherConfig.compileSentinel)
        }
        if let current = currentDir, !presets.contains(current) {
            lastCustomGamesDir = current
        }
        if let custom = lastCustomGamesDir, !presets.contains(custom) {
            presets.append(custom)
        }
        return presets
    }

    static func displayLabel(for rawDir: String) -> String {
        if rawDir == LauncherConfig.compileSentinel {
            let resolved = LauncherConfig.nxCompileGamesDir() ?? "/Applications"
            return "nxCompile (\(resolved))"
        }
        switch rawDir {
        case "~/Applications/nxnative":
            return "nxnative (~/Applications/nxnative)"
        case "~/Applications":
            return "User Applications (~/Applications)"
        case "/Applications":
            return "System Applications (/Applications)"
        default:
            return "Custom (\(rawDir))"
        }
    }

    static func backupLocationLabel(for rawDir: String?) -> String {
        guard let trimmed = rawDir?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return "This Mac (Default)"
        }
        let status = GameSaveService.isCustomBackupFolderReachable(trimmed) ? "Connected" : "Disconnected"
        return "\(displayLabel(for: trimmed)) · \(status)"
    }

    /// Applies a step cycle to `row`. Returns `(changed, needsRescan)` or `nil` if the row does not cycle.
    static func cycle(
        row: SettingsView.Row,
        step: Int,
        isRepeat: Bool,
        config: inout LauncherConfig,
        lastCustomGamesDir: inout String?
    ) -> (needsRescan: Bool, sound: SoundCue)? {
        switch row {
        case .gamesDir:
            guard !isRepeat else { return nil }
            let presets = availablePresets(
                currentDir: config.gamesDir.first, lastCustomGamesDir: &lastCustomGamesDir
            )
            let current = config.gamesDir.first ?? presets[0]
            if let idx = presets.firstIndex(of: current) {
                let nextIdx = (idx + step + presets.count) % presets.count
                config.gamesDir = [presets[nextIdx]]
            } else {
                config.gamesDir = [presets[0]]
            }
            return (true, .check)
        case .rescanLibrary, .steamGridDBKey:
            return nil
        case .onlyNxnative, .onlineMetadata, .showStartupProfilePicker, .pauseGameInBackground, .heroBackdrop,
             .keepScreenAwake, .hapticsEnabled, .interceptHomeButton:
            return toggle(row: row, config: &config)
        case .showBatteryPercentage:
            config.batteryDisplayMode = config.batteryDisplayMode.cycled(by: step)
            return (false, .check)
        case .returnChordMode:
            config.returnChordMode = config.returnChordMode.cycled(by: step)
            if config.returnChordMode == .off {
                config.pauseGameInBackground = false
            }
            return (false, .check)
        case .backgroundStyle:
            let options = LauncherBackgroundStyle.allCases
            if let idx = options.firstIndex(of: config.backgroundStyle) {
                let nextIdx = (idx + step + options.count) % options.count
                config.backgroundStyle = options[nextIdx]
            } else {
                config.backgroundStyle = .dynamic
            }
            return (false, .check)
        case .screensaverTimeout:
            config.screensaverTimeout = config.screensaverTimeout.cycled(by: step)
            return (false, .check)
        case .screensaverStyle:
            config.screensaverStyle = config.screensaverStyle.cycled(by: step)
            return (false, .check)
        }
    }

    static func toggle(
        row: SettingsView.Row,
        config: inout LauncherConfig
    ) -> (needsRescan: Bool, sound: SoundCue)? {
        switch row {
        case .onlyNxnative:
            config.onlyNxnative.toggle()
            return (true, config.onlyNxnative ? .toggleOn : .toggleOff)
        case .onlineMetadata:
            config.onlineMetadataEnabled.toggle()
            return (false, config.onlineMetadataEnabled ? .toggleOn : .toggleOff)
        case .showStartupProfilePicker:
            config.showStartupProfilePicker.toggle()
            return (false, config.showStartupProfilePicker ? .toggleOn : .toggleOff)
        case .pauseGameInBackground:
            guard config.returnChordMode != .off else {
                return (false, .blocked)
            }
            config.pauseGameInBackground.toggle()
            return (false, config.pauseGameInBackground ? .toggleOn : .toggleOff)
        case .hapticsEnabled:
            config.hapticsEnabled.toggle()
            Haptics.isEnabled = config.hapticsEnabled
            return (false, config.hapticsEnabled ? .toggleOn : .toggleOff)
        case .keepScreenAwake:
            config.keepScreenAwake.toggle()
            return (false, config.keepScreenAwake ? .toggleOn : .toggleOff)
        case .heroBackdrop:
            config.heroBackdropEnabled.toggle()
            return (false, config.heroBackdropEnabled ? .toggleOn : .toggleOff)
        case .interceptHomeButton:
            config.interceptHomeButton.toggle()
            return (false, config.interceptHomeButton ? .toggleOn : .toggleOff)
        case .gamesDir, .rescanLibrary, .steamGridDBKey, .returnChordMode, .backgroundStyle, .screensaverTimeout,
             .screensaverStyle, .showBatteryPercentage:
            return nil
        }
    }
}
