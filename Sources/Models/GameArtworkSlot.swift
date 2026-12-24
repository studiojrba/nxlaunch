import Foundation

/// User-editable artwork slots for a game, mirroring the common launcher artwork set
/// (square icon, hero backdrop, box-art cover, and transparent title logo).
enum GameArtworkSlot: String, CaseIterable, Codable, Sendable {
    case icon
    case background
    case cover
    case logo

    var displayName: String {
        switch self {
        case .icon: "Icon"
        case .background: "Background"
        case .cover: "Cover"
        case .logo: "Logo"
        }
    }

    /// Longest edge (in pixels) persisted for an override; larger sources are downsampled.
    var maxPixelSize: Int {
        switch self {
        case .icon: 1024
        case .background: 2560
        case .cover: 1400
        case .logo: 1200
        }
    }

    /// Slots that must keep an alpha channel are always stored as PNG.
    var requiresAlpha: Bool {
        switch self {
        case .icon, .logo: true
        case .background, .cover: false
        }
    }

    var helpText: String {
        switch self {
        case .icon:
            "Square icon used on the Home shelf, All Games, the hero, the screensaver, and the macOS app bundle."
        case .background:
            "Wide hero backdrop shown behind the game details. Overrides the automatic eShop banner."
        case .cover:
            "Portrait box art stored with the game's artwork set."
        case .logo:
            "Transparent title logo shown in place of the text title in the hero details."
        }
    }
}

/// Where a stored artwork override originally came from.
enum GameArtworkSource: String, Codable, Sendable {
    case file
    case dragAndDrop
    case steamGridDB
}

/// Stable, filesystem-safe identifiers for per-game artwork and app-icon backup folders.
enum GameArtworkKey {
    /// Title ID games share a key across copies; other apps are keyed by bundle name plus a path hash.
    static func sanitized(for game: GameEntry) -> String {
        let titleID = game.titleID.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        if !titleID.isEmpty {
            return titleID
        }
        let baseName = game.appURL.deletingPathExtension().lastPathComponent
        let safeName = String(
            baseName.unicodeScalars.map { scalar -> Character in
                let char = Character(scalar)
                return scalar.isASCII && (char.isLetter || char.isNumber || char == "-" || char == "_") ? char : "-"
            }
        )
        let trimmed = String(safeName.prefix(48))
        let hash = fnv1a64(game.appURL.standardizedFileURL.path)
        return "\(trimmed.isEmpty ? "app" : trimmed)-\(String(format: "%016llx", hash))"
    }

    static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}
