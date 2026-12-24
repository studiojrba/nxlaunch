import AppKit
import Foundation
import ImageIO
@testable import nxLaunchCore
import Testing

/// Exercises `AppBundleIconWriter` against throwaway `.app` bundles in a temporary directory, signed
/// ad-hoc with the real `/usr/bin/codesign`. No real game bundles are touched.
@Suite("AppBundleIconWriter")
struct AppBundleIconWriterTests {
    private struct Fixture {
        let root: URL
        let backups: URL
        let setter = RecordingIconSetter()

        init(_ label: String) throws {
            root = try ArtworkTestSupport.makeTempDirectory(label)
            backups = root.appendingPathComponent("app-icons", isDirectory: true)
        }

        func writer(runner: CommandRunning = ProcessCommandRunner()) -> AppBundleIconWriter {
            AppBundleIconWriter(backupsRoot: backups, runner: runner, iconSetter: setter)
        }
    }

    @Test("Applies an icon to an ad-hoc app with no icon and keeps it strictly verifiable")
    func applyToAppWithoutIcon() throws {
        let fixture = try Fixture("bundle-apply")
        defer { ArtworkTestSupport.removeDirectory(fixture.root) }
        let appURL = try ArtworkTestSupport.makeTestApp(in: fixture.root)
        #expect(try ArtworkTestSupport.verifyStrict(appURL).succeeded)
        #expect(try fixture.writer().inspectSignature(of: appURL) == .adhoc)

        let outcome = try fixture.writer().applyIcon(
            imageData: ArtworkTestSupport.imageData(width: 1024, height: 1024),
            to: appURL,
            gameKey: "GAME"
        )

        #expect(outcome == .bundleIconWritten(resigned: true))
        let icns = appURL.appendingPathComponent("Contents/Resources/AppIcon.icns")
        #expect(FileManager.default.fileExists(atPath: icns.path))
        let plist = try ArtworkTestSupport.infoPlist(of: appURL)
        #expect(plist["CFBundleIconFile"] as? String == "AppIcon")
        #expect(plist["NXLaunchAppIcon"] as? Bool == true)
        let verify = try ArtworkTestSupport.verifyStrict(appURL)
        #expect(verify.succeeded, "\(verify.output)")

        let backup = fixture.backups.appendingPathComponent("GAME/original.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let recorded = try decoder.decode(AppIconBackup.self, from: Data(contentsOf: backup))
        #expect(recorded.hadIcon == false)
        #expect(recorded.previousIconFile == nil)
        #expect(fixture.setter.notedPaths == [appURL.path])

        // The generated .icns must carry every iconset size up to 1024 px.
        let source = try #require(CGImageSourceCreateWithURL(icns as CFURL, nil))
        var widths: Set<Int> = []
        for index in 0 ..< CGImageSourceGetCount(source) {
            let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            widths.insert((props?[kCGImagePropertyPixelWidth] as? Int) ?? 0)
        }
        #expect(widths.isSuperset(of: [16, 32, 64, 128, 256, 512, 1024]))
    }

    @Test("Reset removes the managed icon and plist keys and keeps the signature valid")
    func resetAppWithoutOriginalIcon() throws {
        let fixture = try Fixture("bundle-reset")
        defer { ArtworkTestSupport.removeDirectory(fixture.root) }
        let appURL = try ArtworkTestSupport.makeTestApp(in: fixture.root)
        let writer = fixture.writer()
        try writer.applyIcon(imageData: ArtworkTestSupport.imageData(width: 512, height: 512), to: appURL, gameKey: "GAME")

        let outcome = try writer.resetIcon(for: appURL, gameKey: "GAME")

        #expect(outcome == .bundleIconRestored(resigned: true))
        #expect(!FileManager.default.fileExists(atPath: appURL.appendingPathComponent("Contents/Resources/AppIcon.icns").path))
        let plist = try ArtworkTestSupport.infoPlist(of: appURL)
        #expect(plist["CFBundleIconFile"] == nil)
        #expect(plist["NXLaunchAppIcon"] == nil)
        let verify = try ArtworkTestSupport.verifyStrict(appURL)
        #expect(verify.succeeded, "\(verify.output)")
        #expect(!FileManager.default.fileExists(atPath: fixture.backups.appendingPathComponent("GAME").path))

        // A second reset is a no-op on an unmanaged bundle.
        #expect(try writer.resetIcon(for: appURL, gameKey: "GAME") == .unchanged)
    }

    @Test("Backs up an existing .icns and restores it byte-for-byte on reset")
    func applyAndResetWithOriginalIcon() throws {
        let fixture = try Fixture("bundle-original")
        defer { ArtworkTestSupport.removeDirectory(fixture.root) }
        let originalICNS = try ArtworkTestSupport.makeICNS(red: 0.1)
        let appURL = try ArtworkTestSupport.makeTestApp(
            in: fixture.root,
            declaredIcon: (fileName: "GameIcon.icns", data: originalICNS)
        )
        let writer = fixture.writer()

        try writer.applyIcon(imageData: ArtworkTestSupport.imageData(width: 512, height: 512), to: appURL, gameKey: "ORIG")

        let backupDir = fixture.backups.appendingPathComponent("ORIG")
        #expect(try Data(contentsOf: backupDir.appendingPathComponent("original.icns")) == originalICNS)
        var plist = try ArtworkTestSupport.infoPlist(of: appURL)
        #expect(plist["CFBundleIconFile"] as? String == "AppIcon")
        #expect(FileManager.default.fileExists(atPath: appURL.appendingPathComponent("Contents/Resources/AppIcon.icns").path))
        #expect(try ArtworkTestSupport.verifyStrict(appURL).succeeded)

        // Re-applying while managed must not overwrite the original backup.
        try writer.applyIcon(
            imageData: ArtworkTestSupport.imageData(width: 512, height: 512, red: 0.2, green: 0.8),
            to: appURL,
            gameKey: "ORIG"
        )
        #expect(try Data(contentsOf: backupDir.appendingPathComponent("original.icns")) == originalICNS)

        try writer.resetIcon(for: appURL, gameKey: "ORIG")

        plist = try ArtworkTestSupport.infoPlist(of: appURL)
        #expect(plist["CFBundleIconFile"] as? String == "GameIcon")
        #expect(plist["NXLaunchAppIcon"] == nil)
        let restored = try Data(contentsOf: appURL.appendingPathComponent("Contents/Resources/GameIcon.icns"))
        #expect(restored == originalICNS)
        #expect(!FileManager.default.fileExists(atPath: appURL.appendingPathComponent("Contents/Resources/AppIcon.icns").path))
        let verify = try ArtworkTestSupport.verifyStrict(appURL)
        #expect(verify.succeeded, "\(verify.output)")
    }

    @Test("Restores an original icon that already used the AppIcon.icns file name")
    func originalAppIconFileName() throws {
        let fixture = try Fixture("bundle-same-name")
        defer { ArtworkTestSupport.removeDirectory(fixture.root) }
        let originalICNS = try ArtworkTestSupport.makeICNS(red: 0.4)
        let appURL = try ArtworkTestSupport.makeTestApp(
            in: fixture.root,
            declaredIcon: (fileName: "AppIcon.icns", data: originalICNS)
        )
        let writer = fixture.writer()
        try writer.applyIcon(imageData: ArtworkTestSupport.imageData(width: 256, height: 256), to: appURL, gameKey: "SAME")
        let managed = appURL.appendingPathComponent("Contents/Resources/AppIcon.icns")
        #expect(try Data(contentsOf: managed) != originalICNS)

        try writer.resetIcon(for: appURL, gameKey: "SAME")

        #expect(try Data(contentsOf: managed) == originalICNS)
        #expect(try ArtworkTestSupport.infoPlist(of: appURL)["CFBundleIconFile"] as? String == "AppIcon")
        #expect(try ArtworkTestSupport.verifyStrict(appURL).succeeded)
    }

    @Test("Signing failure rolls back Info.plist and Resources and leaves a valid signature")
    func rollbackOnSigningFailure() throws {
        let fixture = try Fixture("bundle-rollback")
        defer { ArtworkTestSupport.removeDirectory(fixture.root) }
        let appURL = try ArtworkTestSupport.makeTestApp(in: fixture.root)
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        let plistBefore = try Data(contentsOf: plistURL)
        let resourcesBefore = try ArtworkTestSupport.resourceListing(of: appURL)
        let writer = fixture.writer(runner: ScriptedCommandRunner(failWhenArgumentsContain: "--force"))

        #expect(throws: AppBundleIconError.self) {
            try writer.applyIcon(imageData: ArtworkTestSupport.imageData(width: 256, height: 256), to: appURL, gameKey: "RB")
        }

        #expect(try Data(contentsOf: plistURL) == plistBefore)
        #expect(try ArtworkTestSupport.resourceListing(of: appURL) == resourcesBefore)
        let verify = try ArtworkTestSupport.verifyStrict(appURL)
        #expect(verify.succeeded, "\(verify.output)")
    }

    @Test("Unsigned bundles are rewritten without re-signing")
    func unsignedBundle() throws {
        let fixture = try Fixture("bundle-unsigned")
        defer { ArtworkTestSupport.removeDirectory(fixture.root) }
        let appURL = try ArtworkTestSupport.makeTestApp(in: fixture.root, adhocSign: false)
        // `/usr/bin/true` carries Apple's platform signature; strip it so the bundle is truly unsigned.
        let strip = try ProcessCommandRunner().run(
            "/usr/bin/codesign", ["--remove-signature", appURL.appendingPathComponent("Contents/MacOS/TestGame").path]
        )
        #expect(strip.succeeded, "\(strip.output)")
        #expect(try fixture.writer().inspectSignature(of: appURL) == .unsigned)

        let outcome = try fixture.writer().applyIcon(
            imageData: ArtworkTestSupport.imageData(width: 256, height: 256), to: appURL, gameKey: "UNSIGNED"
        )

        #expect(outcome == .bundleIconWritten(resigned: false))
        #expect(try ArtworkTestSupport.infoPlist(of: appURL)["NXLaunchAppIcon"] as? Bool == true)
        #expect(try fixture.writer().inspectSignature(of: appURL) == .unsigned)
    }

    @Test("Developer ID bundles use NSWorkspace.setIcon and never modify Info.plist")
    func developerIDRoutesToFinderIcon() throws {
        let fixture = try Fixture("bundle-devid")
        defer { ArtworkTestSupport.removeDirectory(fixture.root) }
        let appURL = try ArtworkTestSupport.makeTestApp(in: fixture.root)
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        let plistBefore = try Data(contentsOf: plistURL)
        let resourcesBefore = try ArtworkTestSupport.resourceListing(of: appURL)
        let developerDisplay = CommandResult(
            status: 0,
            output: """
            Executable=\(appURL.path)/Contents/MacOS/TestGame
            Identifier=com.example.game
            Format=app bundle with Mach-O universal (x86_64 arm64)
            Authority=Developer ID Application: Example Corp (ABCDE12345)
            TeamIdentifier=ABCDE12345
            """
        )
        let writer = fixture.writer(runner: ScriptedCommandRunner(codesignDisplayOverride: developerDisplay))
        #expect(try writer.inspectSignature(of: appURL) == .developer(teamIdentifier: "ABCDE12345"))

        let imageData = try ArtworkTestSupport.imageData(width: 256, height: 256)
        #expect(try writer.applyIcon(imageData: imageData, to: appURL, gameKey: "DEV") == .finderIconApplied)
        #expect(try writer.resetIcon(for: appURL, gameKey: "DEV") == .finderIconCleared)

        #expect(fixture.setter.recordedCalls == [imageData, nil])
        #expect(try Data(contentsOf: plistURL) == plistBefore)
        #expect(try ArtworkTestSupport.resourceListing(of: appURL) == resourcesBefore)
        #expect(!FileManager.default.fileExists(atPath: fixture.backups.path))
    }

    @Test("Parses codesign display output")
    func signatureParsing() {
        #expect(AppBundleSignature.parse(CommandResult(status: 1, output: "x: code object is not signed at all")) == .unsigned)
        #expect(AppBundleSignature.parse(CommandResult(status: 0, output: "Signature=adhoc\nTeamIdentifier=not set")) == .adhoc)
        #expect(
            AppBundleSignature.parse(CommandResult(status: 0, output: "Authority=Software Signing\nTeamIdentifier=not set"))
                == .developer(teamIdentifier: nil)
        )
        #expect(AppBundleSignature.parse(CommandResult(status: 1, output: "No such file or directory")) == nil)
        #expect(AppBundleSignature.developer(teamIdentifier: "X").allowsBundleRewrite == false)
        #expect(AppBundleSignature.adhoc.allowsBundleRewrite)
    }
}
