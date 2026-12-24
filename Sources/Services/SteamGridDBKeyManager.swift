import AppKit

enum SteamGridDBKeyError: LocalizedError, Equatable {
    case clipboardEmpty
    case implausibleKey

    var errorDescription: String? {
        switch self {
        case .clipboardEmpty: "The clipboard doesn't contain text."
        case .implausibleKey: "That doesn't look like a SteamGridDB API key."
        }
    }
}

/// Shared set/paste/clear logic for the SteamGridDB API key (Settings row + Artwork Editor prompt).
struct SteamGridDBKeyManager {
    static let apiKeyPageURL = URL(string: "https://www.steamgriddb.com/profile/preferences/api")

    let store: APIKeyStoring

    init(store: APIKeyStoring = KeychainAPIKeyStore.steamGridDB) {
        self.store = store
    }

    var hasKey: Bool {
        store.containsKey()
    }

    var statusText: String {
        hasKey ? "Saved in Keychain" : "Not Set"
    }

    /// Keys are 32-character hex strings today; accept any compact alphanumeric token of sane length.
    static func isPlausibleKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (16 ... 128).contains(trimmed.count) else { return false }
        return trimmed.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
    }

    func save(_ raw: String) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isPlausibleKey(trimmed) else { throw SteamGridDBKeyError.implausibleKey }
        try store.saveKey(trimmed)
    }

    func saveFromClipboard(_ pasteboard: NSPasteboard = .general) throws {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
            throw SteamGridDBKeyError.clipboardEmpty
        }
        try save(text)
    }

    func clear() throws {
        try store.deleteKey()
    }
}
