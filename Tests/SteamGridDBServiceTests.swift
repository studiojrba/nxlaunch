import AppKit
import Foundation
@testable import nxLaunchCore
import Testing

/// Canned HTTP transport that records every request.
private actor MockHTTPLoader: HTTPDataLoading {
    struct Response {
        let status: Int
        let body: Data
    }

    private var responses: [String: Response] = [:]
    private(set) var requests: [URLRequest] = []

    func stub(_ urlString: String, status: Int = 200, json: String) {
        responses[urlString] = Response(status: status, body: Data(json.utf8))
    }

    func stub(_ urlString: String, status: Int = 200, data: Data) {
        responses[urlString] = Response(status: status, body: data)
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let url = try #require(request.url)
        let response = responses[url.absoluteString] ?? Response(status: 404, body: Data(#"{"success":false}"#.utf8))
        let http = try #require(
            HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: nil)
        )
        return (response.body, http)
    }
}

@Suite("SteamGridDBService")
struct SteamGridDBServiceTests {
    private static let base = "https://www.steamgriddb.com/api/v2"

    private static func imagesJSON(width: Int, height: Int) -> String {
        """
        {"success":true,"data":[{"id":77,"score":3,"style":"official","width":\(width),"height":\(height),
        "nsfw":false,"humor":false,"mime":"image/png","language":"en",
        "url":"https://cdn2.steamgriddb.com/file/full.png","thumb":"https://cdn2.steamgriddb.com/thumb/thumb.png",
        "lock":false,"epilepsy":false,"upvotes":1,"downvotes":0,"author":{"name":"artist"}}]}
        """
    }

    @Test("Search uses the autocomplete endpoint with a Bearer token")
    func searchRequest() async throws {
        let http = MockHTTPLoader()
        await http.stub(
            "\(Self.base)/search/autocomplete/Zelda%20Ocarina",
            json: #"{"success":true,"data":[{"id":5254,"name":"The Legend of Zelda: Ocarina of Time","verified":true}]}"#
        )
        let service = SteamGridDBService(http: http, keyStore: InMemoryKeyStore("abc123"))

        let games = try await service.searchGames(term: "  Zelda Ocarina ")

        #expect(games == [SteamGridDBGame(id: 5254, name: "The Legend of Zelda: Ocarina of Time", verified: true)])
        let request = try #require(await http.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer abc123")
        #expect(request.httpMethod == "GET")
    }

    @Test("Each artwork slot hits its matching endpoint and decodes dimensions")
    func artworkEndpoints() async throws {
        let http = MockHTTPLoader()
        let expectations: [(GameArtworkSlot, String)] = [
            (.icon, "\(Self.base)/icons/game/42?nsfw=false"),
            (.background, "\(Self.base)/heroes/game/42?nsfw=false"),
            (.cover, "\(Self.base)/grids/game/42?dimensions=600x900,342x482,660x930&nsfw=false"),
            (.logo, "\(Self.base)/logos/game/42?nsfw=false"),
        ]
        for (_, url) in expectations {
            await http.stub(url, json: Self.imagesJSON(width: 1024, height: 1024))
        }
        let service = SteamGridDBService(http: http, keyStore: InMemoryKeyStore("key"))

        for (slot, url) in expectations {
            let images = try await service.artwork(for: slot, gameID: 42)
            #expect(images.count == 1, "\(slot)")
            #expect(images.first?.dimensionsText == "1024×1024")
            #expect(images.first?.thumb.absoluteString == "https://cdn2.steamgriddb.com/thumb/thumb.png")
            let request = try #require(await http.requests.last)
            #expect(request.url?.absoluteString == url)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer key")
        }
    }

    @Test("Missing API key fails before any network request")
    func missingKey() async throws {
        let http = MockHTTPLoader()
        let service = SteamGridDBService(http: http, keyStore: InMemoryKeyStore(nil))

        await #expect(throws: SteamGridDBError.missingAPIKey) {
            try await service.searchGames(term: "Mario")
        }
        await #expect(throws: SteamGridDBError.missingAPIKey) {
            try await service.artwork(for: .icon, gameID: 1)
        }
        #expect(await http.requests.isEmpty)
        #expect(service.hasAPIKey == false)
    }

    @Test("Unauthorized keys and API failures surface typed errors; 404 artwork is empty")
    func errorHandling() async throws {
        let http = MockHTTPLoader()
        await http.stub("\(Self.base)/search/autocomplete/Mario", status: 401, json: #"{"success":false}"#)
        await http.stub(
            "\(Self.base)/logos/game/9?nsfw=false",
            json: #"{"success":false,"errors":["Game not found"]}"#
        )
        let service = SteamGridDBService(http: http, keyStore: InMemoryKeyStore("bad"))

        await #expect(throws: SteamGridDBError.unauthorized) {
            try await service.searchGames(term: "Mario")
        }
        await #expect(throws: SteamGridDBError.apiFailure("Game not found")) {
            try await service.artwork(for: .logo, gameID: 9)
        }
        #expect(try await service.artwork(for: .icon, gameID: 404).isEmpty)
        #expect(try await service.searchGames(term: "   ").isEmpty)
    }

    @Test("Full-resolution download sends no API key")
    func downloadImage() async throws {
        let http = MockHTTPLoader()
        let url = try #require(URL(string: "https://cdn2.steamgriddb.com/file/full.png"))
        await http.stub(url.absoluteString, data: Data([0x89, 0x50, 0x4E, 0x47]))
        let service = SteamGridDBService(http: http, keyStore: InMemoryKeyStore("secret"))

        let data = try await service.downloadImage(url)

        #expect(data == Data([0x89, 0x50, 0x4E, 0x47]))
        let request = try #require(await http.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("Key manager validates, saves, pastes, and clears keys")
    func keyManager() throws {
        let store = InMemoryKeyStore()
        let manager = SteamGridDBKeyManager(store: store)
        #expect(manager.statusText == "Not Set")
        #expect(throws: SteamGridDBKeyError.implausibleKey) {
            try manager.save("short")
        }

        try manager.save("  0123456789abcdef0123456789abcdef \n")
        #expect(store.readKey() == "0123456789abcdef0123456789abcdef")
        #expect(manager.statusText == "Saved in Keychain")
        #expect(manager.hasKey)

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("nxlaunch-tests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("fedcba9876543210fedcba9876543210", forType: .string)
        try manager.saveFromClipboard(pasteboard)
        #expect(store.readKey() == "fedcba9876543210fedcba9876543210")
        pasteboard.releaseGlobally()

        try manager.clear()
        #expect(manager.hasKey == false)
    }
}
