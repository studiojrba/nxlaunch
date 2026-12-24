import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Code-signing state of an `.app` bundle as reported by `codesign -dv`.
enum AppBundleSignature: Equatable, Sendable {
    case unsigned
    case adhoc
    case developer(teamIdentifier: String?)

    /// Only unsigned and ad-hoc bundles may have `Info.plist` / `Resources` rewritten; anything with a
    /// real signing identity keeps its signature intact and gets a Finder custom icon instead.
    var allowsBundleRewrite: Bool {
        switch self {
        case .unsigned, .adhoc: true
        case .developer: false
        }
    }

    /// Parses `codesign -dv` output. Returns `nil` when the output can't be classified.
    static func parse(_ result: CommandResult) -> AppBundleSignature? {
        let output = result.output
        if output.contains("not signed at all") {
            return .unsigned
        }
        guard result.succeeded else { return nil }
        if output.contains("Signature=adhoc") || output.contains("(adhoc)") {
            return .adhoc
        }
        let teamLine = output
            .split(whereSeparator: \.isNewline)
            .first { $0.hasPrefix("TeamIdentifier=") }
        let teamID = teamLine
            .map { String($0.dropFirst("TeamIdentifier=".count)) }
            .flatMap { $0 == "not set" ? nil : $0 }
        return .developer(teamIdentifier: teamID)
    }
}

/// What `AppBundleIconWriter` did to the bundle.
enum AppBundleIconOutcome: Equatable, Sendable {
    case bundleIconWritten(resigned: Bool)
    case bundleIconRestored(resigned: Bool)
    case finderIconApplied
    case finderIconCleared
    case unchanged
}

enum AppBundleIconError: LocalizedError, Equatable {
    case infoPlistUnreadable
    case notWritable(String)
    case signatureUnknown(String)
    case icnsGenerationFailed(String)
    case signingFailed(String)
    case verificationFailed(String)
    case finderIconFailed

    var errorDescription: String? {
        switch self {
        case .infoPlistUnreadable:
            "The app's Info.plist couldn't be read."
        case let .notWritable(path):
            "The app bundle isn't writable (\(path))."
        case let .signatureUnknown(detail):
            "Couldn't read the app's code signature. \(detail)"
        case let .icnsGenerationFailed(detail):
            "Couldn't build the .icns icon. \(detail)"
        case let .signingFailed(detail):
            "Re-signing the app failed; changes were rolled back. \(detail)"
        case let .verificationFailed(detail):
            "The re-signed app failed verification; changes were rolled back. \(detail)"
        case .finderIconFailed:
            "macOS refused to set the Finder icon for this app."
        }
    }
}

/// `original.json` written before nxLaunch first modifies a bundle's icon.
struct AppIconBackup: Codable, Equatable, Sendable {
    static let fileName = "original.json"
    static let originalIconFileName = "original.icns"
    static let replacedAppIconFileName = "original-AppIcon.icns"

    let hadIcon: Bool
    let previousIconFile: String?
    let previousIconName: String?
    /// `true` when `Resources/AppIcon.icns` existed but wasn't the bundle's declared icon.
    let replacedAppIconFile: Bool
    let createdAt: Date
}

/// Applies or clears a Finder custom icon (used only for bundles with a real signing identity).
protocol AppIconSetting: Sendable {
    func setIcon(imageData: Data?, forFile path: String) -> Bool
    func noteFileSystemChanged(_ path: String)
}

struct WorkspaceIconSetter: AppIconSetting {
    func setIcon(imageData: Data?, forFile path: String) -> Bool {
        let image = imageData.flatMap { NSImage(data: $0) }
        if imageData != nil, image == nil {
            return false
        }
        return NSWorkspace.shared.setIcon(image, forFile: path, options: [])
    }

    func noteFileSystemChanged(_ path: String) {
        NSWorkspace.shared.noteFileSystemChanged(path)
    }
}

/// Byte-exact snapshot of bundle files so any failed write can be rolled back.
struct BundleFileSnapshot {
    private var entries: [(url: URL, data: Data?)] = []

    mutating func capture(_ url: URL, fileManager: FileManager) throws {
        guard !entries.contains(where: { $0.url == url }) else { return }
        let data = fileManager.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        entries.append((url, data))
    }

    /// Restores every captured file (removing files that didn't exist). Returns any per-file errors.
    func restore(fileManager: FileManager) -> [String] {
        var failures: [String] = []
        for entry in entries {
            do {
                if let data = entry.data {
                    try data.write(to: entry.url, options: .atomic)
                } else if fileManager.fileExists(atPath: entry.url.path) {
                    try fileManager.removeItem(at: entry.url)
                }
            } catch {
                failures.append("\(entry.url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return failures
    }
}

/// Builds a multi-resolution `.icns` (16–1024 px) from any supported image via `/usr/bin/iconutil`.
enum IcnsBuilder {
    static let iconutilPath = "/usr/bin/iconutil"

    static let iconsetEntries: [(name: String, pixels: Int)] = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]

    static func makeICNS(from imageData: Data, runner: CommandRunning, fileManager: FileManager) throws -> Data {
        guard let source = ArtworkImageNormalizer.decodeLargestImage(imageData, maxPixelSize: 1024) else {
            throw AppBundleIconError.icnsGenerationFailed("The image couldn't be decoded.")
        }
        let workDir = fileManager.temporaryDirectory
            .appendingPathComponent("nxlaunch-icns-\(UUID().uuidString)", isDirectory: true)
        let iconsetURL = workDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
        let outputURL = workDir.appendingPathComponent("AppIcon.icns", isDirectory: false)
        defer {
            do {
                try fileManager.removeItem(at: workDir)
            } catch {
                NSLog("IcnsBuilder: failed to clean %@: %@", workDir.path, error.localizedDescription)
            }
        }
        try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

        for entry in iconsetEntries {
            guard let rendered = renderSquare(source, pixels: entry.pixels),
                  let png = pngData(rendered)
            else {
                throw AppBundleIconError.icnsGenerationFailed("Couldn't render \(entry.name).")
            }
            try png.write(to: iconsetURL.appendingPathComponent(entry.name, isDirectory: false))
        }

        let result = try runner.run(iconutilPath, ["-c", "icns", iconsetURL.path, "-o", outputURL.path])
        guard result.succeeded else {
            throw AppBundleIconError.icnsGenerationFailed(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return try Data(contentsOf: outputURL)
    }

    /// Aspect-fits `image` into a transparent `pixels × pixels` canvas, preserving alpha.
    static func renderSquare(_ image: CGImage, pixels: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: pixels,
                  height: pixels,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }
        context.interpolationQuality = .high
        context.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let side = CGFloat(pixels)
        let scale = min(side / CGFloat(image.width), side / CGFloat(image.height))
        let drawW = CGFloat(image.width) * scale
        let drawH = CGFloat(image.height) * scale
        context.draw(image, in: CGRect(x: (side - drawW) / 2, y: (side - drawH) / 2, width: drawW, height: drawH))
        return context.makeImage()
    }

    static func pngData(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
