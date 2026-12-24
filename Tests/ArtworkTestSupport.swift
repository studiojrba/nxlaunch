import AppKit
import Foundation
import ImageIO
@testable import nxLaunchCore
import os
import Testing
import UniformTypeIdentifiers

/// Shared fixtures for artwork, bundle-icon, and SteamGridDB tests. Everything lives in a fresh
/// temporary directory; no real game bundles, save files, or Keychain items are touched.
enum ArtworkTestSupport {
    static func makeTempDirectory(_ label: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("nxlaunch-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func removeDirectory(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Failed to clean up \(url.path): \(error)")
        }
    }

    /// Encodes a solid-color image of the given pixel size (`alpha < 1` yields a translucent PNG).
    static func imageData(
        width: Int,
        height: Int,
        red: CGFloat = 0.85,
        green: CGFloat = 0.20,
        blue: CGFloat = 0.10,
        alpha: CGFloat = 1.0,
        type: UTType = .png
    ) throws -> Data {
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: alpha < 1 ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
            )
        )
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    static func game(title: String = "Test Game", titleID: String = "0100000000ABCDEF", appURL: URL) -> GameEntry {
        GameEntry(title: title, titleID: titleID, bundleID: "com.example.test", appURL: appURL, iconURL: nil)
    }

    // MARK: - Temporary .app bundles

    /// Builds a minimal runnable `.app` (copy of `/usr/bin/true`) and optionally ad-hoc signs it.
    static func makeTestApp(
        in root: URL,
        name: String = "TestGame",
        declaredIcon: (fileName: String, data: Data)? = nil,
        adhocSign: Bool = true
    ) throws -> URL {
        let appURL = root.appendingPathComponent("\(name).app", isDirectory: true)
        let macOS = appURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let resources = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: "/usr/bin/true"),
            to: macOS.appendingPathComponent(name)
        )

        var plist: [String: Any] = [
            "CFBundleExecutable": name,
            "CFBundleIdentifier": "com.example.nxlaunch-tests.\(name.lowercased())",
            "CFBundleName": name,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
        ]
        if let declaredIcon {
            try declaredIcon.data.write(to: resources.appendingPathComponent(declaredIcon.fileName))
            plist["CFBundleIconFile"] = (declaredIcon.fileName as NSString).deletingPathExtension
        }
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: appURL.appendingPathComponent("Contents/Info.plist"))

        if adhocSign {
            let result = try ProcessCommandRunner().run("/usr/bin/codesign", ["--force", "--sign", "-", appURL.path])
            #expect(result.succeeded, "ad-hoc signing fixture failed: \(result.output)")
        }
        return appURL
    }

    static func infoPlist(of appURL: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: appURL.appendingPathComponent("Contents/Info.plist"))
        return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    static func verifyStrict(_ appURL: URL) throws -> CommandResult {
        try ProcessCommandRunner().run("/usr/bin/codesign", ["--verify", "--strict", appURL.path])
    }

    static func resourceListing(of appURL: URL) throws -> [String] {
        try FileManager.default
            .contentsOfDirectory(atPath: appURL.appendingPathComponent("Contents/Resources").path)
            .sorted()
    }

    static func makeICNS(red: CGFloat) throws -> Data {
        try IcnsBuilder.makeICNS(
            from: imageData(width: 512, height: 512, red: red),
            runner: ProcessCommandRunner(),
            fileManager: .default
        )
    }
}

/// Records Finder custom-icon calls instead of touching `NSWorkspace`.
final class RecordingIconSetter: AppIconSetting {
    private let calls = OSAllocatedUnfairLock<[Data?]>(initialState: [])
    private let notes = OSAllocatedUnfairLock<[String]>(initialState: [])

    func setIcon(imageData: Data?, forFile path: String) -> Bool {
        calls.withLock { $0.append(imageData) }
        return true
    }

    func noteFileSystemChanged(_ path: String) {
        notes.withLock { $0.append(path) }
    }

    var recordedCalls: [Data?] {
        calls.withLock { $0 }
    }

    var notedPaths: [String] {
        notes.withLock { $0 }
    }
}

/// Forwards to real tools but can fail specific invocations (e.g. ad-hoc re-signing).
struct ScriptedCommandRunner: CommandRunning {
    let failWhenArgumentsContain: String?
    let codesignDisplayOverride: CommandResult?

    init(failWhenArgumentsContain: String? = nil, codesignDisplayOverride: CommandResult? = nil) {
        self.failWhenArgumentsContain = failWhenArgumentsContain
        self.codesignDisplayOverride = codesignDisplayOverride
    }

    func run(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        if let codesignDisplayOverride, executable.hasSuffix("codesign"), arguments.first == "-dv" {
            return codesignDisplayOverride
        }
        if let failWhenArgumentsContain, arguments.contains(failWhenArgumentsContain) {
            return CommandResult(status: 1, output: "simulated failure for \(failWhenArgumentsContain)")
        }
        return try ProcessCommandRunner().run(executable, arguments)
    }
}

/// In-memory API key storage for tests (never touches the real Keychain).
final class InMemoryKeyStore: APIKeyStoring {
    private let key: OSAllocatedUnfairLock<String?>

    init(_ initial: String? = nil) {
        key = OSAllocatedUnfairLock(initialState: initial)
    }

    func containsKey() -> Bool {
        readKey() != nil
    }

    func readKey() -> String? {
        key.withLock { $0 }
    }

    func saveKey(_ newKey: String) throws {
        key.withLock { $0 = newKey }
    }

    func deleteKey() throws {
        key.withLock { $0 = nil }
    }
}
