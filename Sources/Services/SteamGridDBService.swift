import Foundation

/// Minimal HTTP transport so `SteamGridDBService` can be exercised with a mock in tests.
protocol HTTPDataLoading: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

/// Production transport backed by an ephemeral `URLSession`.
struct URLSessionDataLoader: HTTPDataLoading {
    let session: URLSession

    init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request, delegate: nil)
    }
}

struct SteamGridDBGame: Decodable, Equatable, Sendable {
    let id: Int
    let name: String
    let verified: Bool?
}

/// One candidate image returned by the artwork endpoints.
struct SteamGridDBImage: Decodable, Equatable, Sendable {
    let id: Int
    let url: URL
    let thumb: URL
    let width: Int
    let height: Int
    let style: String?
    let mime: String?

    var dimensionsText: String {
        "\(width)×\(height)"
    }
}

enum SteamGridDBError: LocalizedError, Equatable {
    case missingAPIKey
    case unauthorized
    case notFound
    case http(Int)
    case invalidResponse
    case apiFailure(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: "Add a SteamGridDB API key to browse online artwork."
        case .unauthorized: "SteamGridDB rejected the API key. Check it in Settings."
        case .notFound: "No artwork found on SteamGridDB."
        case let .http(status): "SteamGridDB request failed (HTTP \(status))."
        case .invalidResponse: "SteamGridDB returned an unexpected response."
        case let .apiFailure(message): "SteamGridDB: \(message)"
        }
    }
}

/// Pure-Foundation client for `https://www.steamgriddb.com/api/v2`.
struct SteamGridDBService: Sendable {
    static let baseURL = URL(string: "https://www.steamgriddb.com/api/v2")

    let http: HTTPDataLoading
    let keyStore: APIKeyStoring

    init(
        http: HTTPDataLoading = URLSessionDataLoader(),
        keyStore: APIKeyStoring = KeychainAPIKeyStore.steamGridDB
    ) {
        self.http = http
        self.keyStore = keyStore
    }

    var hasAPIKey: Bool {
        keyStore.containsKey()
    }

    /// Endpoint path (relative to `/api/v2`) and query used for each artwork slot.
    static func endpoint(for slot: GameArtworkSlot, gameID: Int) -> (path: String, query: [URLQueryItem]) {
        switch slot {
        case .icon:
            ("icons/game/\(gameID)", [URLQueryItem(name: "nsfw", value: "false")])
        case .background:
            ("heroes/game/\(gameID)", [URLQueryItem(name: "nsfw", value: "false")])
        case .cover:
            (
                "grids/game/\(gameID)",
                [
                    URLQueryItem(name: "dimensions", value: "600x900,342x482,660x930"),
                    URLQueryItem(name: "nsfw", value: "false"),
                ]
            )
        case .logo:
            ("logos/game/\(gameID)", [URLQueryItem(name: "nsfw", value: "false")])
        }
    }

    func searchGames(term: String) async throws -> [SteamGridDBGame] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmed
        return try await get("search/autocomplete/\(encoded)", query: [], as: [SteamGridDBGame].self)
    }

    func artwork(for slot: GameArtworkSlot, gameID: Int) async throws -> [SteamGridDBImage] {
        let endpoint = Self.endpoint(for: slot, gameID: gameID)
        do {
            return try await get(endpoint.path, query: endpoint.query, as: [SteamGridDBImage].self)
        } catch SteamGridDBError.notFound {
            return []
        }
    }

    /// Downloads the full-resolution image for a selected candidate (no auth header; CDN-hosted).
    func downloadImage(_ url: URL) async throws -> Data {
        let (data, response) = try await http.data(for: URLRequest(url: url))
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw SteamGridDBError.invalidResponse
        }
        guard (200 ..< 300).contains(status), !data.isEmpty else {
            throw SteamGridDBError.http(status)
        }
        return data
    }

    private struct Envelope<Payload: Decodable>: Decodable {
        let success: Bool
        let data: Payload?
        let errors: [String]?
    }

    private func get<Payload: Decodable>(
        _ path: String,
        query: [URLQueryItem],
        as _: Payload.Type
    ) async throws -> Payload {
        guard let apiKey = keyStore.readKey() else {
            throw SteamGridDBError.missingAPIKey
        }
        guard let base = Self.baseURL,
              var components = URLComponents(string: base.absoluteString + "/" + path)
        else {
            throw SteamGridDBError.invalidResponse
        }
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else {
            throw SteamGridDBError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20

        let (data, response) = try await http.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw SteamGridDBError.invalidResponse
        }
        switch status {
        case 200 ..< 300:
            break
        case 401, 403:
            throw SteamGridDBError.unauthorized
        case 404:
            throw SteamGridDBError.notFound
        default:
            throw SteamGridDBError.http(status)
        }
        let envelope: Envelope<Payload>
        do {
            envelope = try JSONDecoder().decode(Envelope<Payload>.self, from: data)
        } catch {
            throw SteamGridDBError.invalidResponse
        }
        guard envelope.success, let payload = envelope.data else {
            throw SteamGridDBError.apiFailure(envelope.errors?.joined(separator: ", ") ?? "Unknown error")
        }
        return payload
    }
}
