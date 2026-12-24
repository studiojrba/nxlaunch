import Foundation

/// Syncs a game's custom icon into its real macOS `.app` bundle.
///
/// - Unsigned / ad-hoc bundles (all `nxnative` builds): writes `Contents/Resources/AppIcon.icns`, sets
///   `CFBundleIconFile = "AppIcon"` + `NXLaunchAppIcon = true`, re-signs ad-hoc, and verifies with
///   `codesign --verify --strict`. Any failure restores the exact prior files and signature.
/// - Developer ID / Apple-signed bundles: never touches `Info.plist` or the signature; applies a Finder
///   custom icon via `NSWorkspace.setIcon` instead.
///
/// All work is synchronous and filesystem-heavy (re-signing a large game hashes every resource), so call
/// it only from a detached background task.
struct AppBundleIconWriter {
    static let markerKey = "NXLaunchAppIcon"
    static let iconFileKey = "CFBundleIconFile"
    static let iconNameKey = "CFBundleIconName"
    static let managedIconBaseName = "AppIcon"
    static let codesignPath = "/usr/bin/codesign"

    let backupsRoot: URL
    let fileManager: FileManager
    let runner: CommandRunning
    let iconSetter: AppIconSetting

    init(
        backupsRoot: URL? = nil,
        fileManager: FileManager = .default,
        runner: CommandRunning = ProcessCommandRunner(),
        iconSetter: AppIconSetting = WorkspaceIconSetter()
    ) {
        self.backupsRoot = backupsRoot ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("nxLaunch", isDirectory: true)
            .appendingPathComponent("app-icons", isDirectory: true)
        self.fileManager = fileManager
        self.runner = runner
        self.iconSetter = iconSetter
    }

    // MARK: - Public API

    func inspectSignature(of appURL: URL) throws -> AppBundleSignature {
        let result = try runner.run(Self.codesignPath, ["-dv", appURL.path])
        guard let signature = AppBundleSignature.parse(result) else {
            throw AppBundleIconError.signatureUnknown(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return signature
    }

    @discardableResult
    func applyIcon(imageData: Data, to appURL: URL, gameKey: String) throws -> AppBundleIconOutcome {
        let signature = try inspectSignature(of: appURL)
        guard signature.allowsBundleRewrite else {
            guard iconSetter.setIcon(imageData: imageData, forFile: appURL.path) else {
                throw AppBundleIconError.finderIconFailed
            }
            refreshFinder(appURL)
            return .finderIconApplied
        }

        let paths = BundlePaths(appURL: appURL)
        let original = try readInfoPlist(paths.infoPlist)
        var plist = original.plist
        try ensureWritable(paths)

        if (plist[Self.markerKey] as? Bool) != true {
            try writeBackup(plist: plist, paths: paths, gameKey: gameKey)
        }
        let icnsData = try IcnsBuilder.makeICNS(from: imageData, runner: runner, fileManager: fileManager)

        var snapshot = BundleFileSnapshot()
        try snapshot.capture(paths.infoPlist, fileManager: fileManager)
        try snapshot.capture(paths.managedIcon, fileManager: fileManager)
        try snapshot.capture(paths.codeResources, fileManager: fileManager)
        let createdResources = !fileManager.fileExists(atPath: paths.resources.path)

        do {
            try fileManager.createDirectory(at: paths.resources, withIntermediateDirectories: true)
            try icnsData.write(to: paths.managedIcon, options: .atomic)
            plist[Self.iconFileKey] = Self.managedIconBaseName
            plist[Self.markerKey] = true
            plist.removeValue(forKey: Self.iconNameKey)
            try writeInfoPlist(plist, format: original.format, to: paths.infoPlist)
            let resigned = try resignIfNeeded(appURL, signature: signature)
            refreshFinder(appURL)
            return .bundleIconWritten(resigned: resigned)
        } catch {
            rollback(
                snapshot,
                appURL: appURL,
                signature: signature,
                createdDirectory: createdResources ? paths.resources : nil
            )
            throw error
        }
    }

    @discardableResult
    func resetIcon(for appURL: URL, gameKey: String) throws -> AppBundleIconOutcome {
        let signature = try inspectSignature(of: appURL)
        guard signature.allowsBundleRewrite else {
            guard iconSetter.setIcon(imageData: nil, forFile: appURL.path) else {
                throw AppBundleIconError.finderIconFailed
            }
            refreshFinder(appURL)
            return .finderIconCleared
        }

        let paths = BundlePaths(appURL: appURL)
        let original = try readInfoPlist(paths.infoPlist)
        var plist = original.plist
        guard (plist[Self.markerKey] as? Bool) == true else {
            return .unchanged
        }
        try ensureWritable(paths)

        let backupDir = backupDirectory(for: gameKey)
        let backup = loadBackup(in: backupDir)
        let previousIconURL = backup?.previousIconFile.map { paths.iconURL(forDeclaredName: $0) }

        var snapshot = BundleFileSnapshot()
        try snapshot.capture(paths.infoPlist, fileManager: fileManager)
        try snapshot.capture(paths.managedIcon, fileManager: fileManager)
        if let previousIconURL {
            try snapshot.capture(previousIconURL, fileManager: fileManager)
        }
        try snapshot.capture(paths.codeResources, fileManager: fileManager)

        let resigned: Bool
        do {
            try restoreIconFiles(backup: backup, backupDir: backupDir, previousIconURL: previousIconURL, paths: paths)
            if let backup, backup.hadIcon, let previous = backup.previousIconFile {
                plist[Self.iconFileKey] = previous
            } else {
                plist.removeValue(forKey: Self.iconFileKey)
            }
            if let iconName = backup?.previousIconName {
                plist[Self.iconNameKey] = iconName
            }
            plist.removeValue(forKey: Self.markerKey)
            try writeInfoPlist(plist, format: original.format, to: paths.infoPlist)
            resigned = try resignIfNeeded(appURL, signature: signature)
            refreshFinder(appURL)
        } catch {
            rollback(snapshot, appURL: appURL, signature: signature, createdDirectory: nil)
            throw error
        }
        removeBackup(at: backupDir)
        return .bundleIconRestored(resigned: resigned)
    }

    func backupDirectory(for gameKey: String) -> URL {
        backupsRoot.appendingPathComponent(gameKey, isDirectory: true)
    }

    // MARK: - Backup

    private func writeBackup(plist: [String: Any], paths: BundlePaths, gameKey: String) throws {
        let backupDir = backupDirectory(for: gameKey)
        try fileManager.createDirectory(at: backupDir, withIntermediateDirectories: true)

        let declaredIcon = (plist[Self.iconFileKey] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let declaredIconURL = declaredIcon.map { paths.iconURL(forDeclaredName: $0) }
        let hadIcon = declaredIconURL.map { fileManager.fileExists(atPath: $0.path) } ?? false
        if hadIcon, let declaredIconURL {
            try Data(contentsOf: declaredIconURL).write(
                to: backupDir.appendingPathComponent(AppIconBackup.originalIconFileName), options: .atomic
            )
        }

        let managedIsDeclared = declaredIconURL?.standardizedFileURL == paths.managedIcon.standardizedFileURL
        let replacesAppIcon = fileManager.fileExists(atPath: paths.managedIcon.path) && !(hadIcon && managedIsDeclared)
        if replacesAppIcon {
            try Data(contentsOf: paths.managedIcon).write(
                to: backupDir.appendingPathComponent(AppIconBackup.replacedAppIconFileName), options: .atomic
            )
        }

        let backup = AppIconBackup(
            hadIcon: hadIcon,
            previousIconFile: hadIcon ? declaredIcon : nil,
            previousIconName: plist[Self.iconNameKey] as? String,
            replacedAppIconFile: replacesAppIcon,
            createdAt: Date()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(backup).write(to: backupDir.appendingPathComponent(AppIconBackup.fileName), options: .atomic)
    }

    private func loadBackup(in backupDir: URL) -> AppIconBackup? {
        let url = backupDir.appendingPathComponent(AppIconBackup.fileName)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(AppIconBackup.self, from: Data(contentsOf: url))
        } catch {
            NSLog("AppBundleIconWriter: unreadable backup %@: %@", url.path, error.localizedDescription)
            return nil
        }
    }

    private func restoreIconFiles(
        backup: AppIconBackup?,
        backupDir: URL,
        previousIconURL: URL?,
        paths: BundlePaths
    ) throws {
        let originalIcon = backupDir.appendingPathComponent(AppIconBackup.originalIconFileName)
        let replacedAppIcon = backupDir.appendingPathComponent(AppIconBackup.replacedAppIconFileName)
        var restoredManagedPath = false

        if let backup, backup.hadIcon, let previousIconURL, fileManager.fileExists(atPath: originalIcon.path) {
            try Data(contentsOf: originalIcon).write(to: previousIconURL, options: .atomic)
            restoredManagedPath = previousIconURL.standardizedFileURL == paths.managedIcon.standardizedFileURL
        }
        guard !restoredManagedPath else { return }
        if backup?.replacedAppIconFile == true, fileManager.fileExists(atPath: replacedAppIcon.path) {
            try Data(contentsOf: replacedAppIcon).write(to: paths.managedIcon, options: .atomic)
        } else if fileManager.fileExists(atPath: paths.managedIcon.path) {
            try fileManager.removeItem(at: paths.managedIcon)
        }
    }

    private func removeBackup(at backupDir: URL) {
        guard fileManager.fileExists(atPath: backupDir.path) else { return }
        do {
            try fileManager.removeItem(at: backupDir)
        } catch {
            NSLog("AppBundleIconWriter: failed to remove backup %@: %@", backupDir.path, error.localizedDescription)
        }
    }

    // MARK: - Info.plist & signing

    private func readInfoPlist(
        _ url: URL
    ) throws -> (plist: [String: Any], format: PropertyListSerialization.PropertyListFormat) {
        var format = PropertyListSerialization.PropertyListFormat.xml
        let decoded: Any
        do {
            let data = try Data(contentsOf: url)
            decoded = try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
        } catch {
            NSLog("AppBundleIconWriter: unreadable Info.plist %@: %@", url.path, error.localizedDescription)
            throw AppBundleIconError.infoPlistUnreadable
        }
        guard let plist = decoded as? [String: Any] else {
            throw AppBundleIconError.infoPlistUnreadable
        }
        return (plist, format)
    }

    private func writeInfoPlist(
        _ plist: [String: Any],
        format: PropertyListSerialization.PropertyListFormat,
        to url: URL
    ) throws {
        let writeFormat: PropertyListSerialization.PropertyListFormat = format == .openStep ? .xml : format
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: writeFormat, options: 0)
        try data.write(to: url, options: .atomic)
    }

    private func ensureWritable(_ paths: BundlePaths) throws {
        guard fileManager.isWritableFile(atPath: paths.contents.path),
              fileManager.isWritableFile(atPath: paths.infoPlist.path)
        else {
            throw AppBundleIconError.notWritable(paths.contents.path)
        }
        if fileManager.fileExists(atPath: paths.resources.path),
           !fileManager.isWritableFile(atPath: paths.resources.path)
        {
            throw AppBundleIconError.notWritable(paths.resources.path)
        }
    }

    /// Re-signs ad-hoc bundles (preserving entitlements, flags, and runtime options) and verifies strictly.
    private func resignIfNeeded(_ appURL: URL, signature: AppBundleSignature) throws -> Bool {
        guard signature == .adhoc else { return false }
        let sign = try runner.run(
            Self.codesignPath,
            ["--force", "--sign", "-", "--preserve-metadata=entitlements,flags,runtime", appURL.path]
        )
        guard sign.succeeded else {
            throw AppBundleIconError.signingFailed(sign.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        try verify(appURL)
        return true
    }

    private func verify(_ appURL: URL) throws {
        let result = try runner.run(Self.codesignPath, ["--verify", "--strict", appURL.path])
        guard result.succeeded else {
            throw AppBundleIconError.verificationFailed(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Restores captured files, then makes sure an ad-hoc bundle verifies again. Because the restored
    /// contents are byte-identical to the originals, the original signature validates; if `codesign`
    /// had already rewritten the executable's signature, re-signing the restored contents recreates an
    /// equivalent ad-hoc signature.
    private func rollback(
        _ snapshot: BundleFileSnapshot,
        appURL: URL,
        signature: AppBundleSignature,
        createdDirectory: URL?
    ) {
        for failure in snapshot.restore(fileManager: fileManager) {
            NSLog("AppBundleIconWriter: rollback failed for %@", failure)
        }
        if let createdDirectory {
            do {
                if try fileManager.contentsOfDirectory(atPath: createdDirectory.path).isEmpty {
                    try fileManager.removeItem(at: createdDirectory)
                }
            } catch {
                NSLog("AppBundleIconWriter: failed to remove %@: %@", createdDirectory.path, error.localizedDescription)
            }
        }
        guard signature == .adhoc else { return }
        do {
            try verify(appURL)
        } catch {
            NSLog("AppBundleIconWriter: restored bundle failed verification; re-signing ad-hoc")
            do {
                _ = try resignIfNeeded(appURL, signature: signature)
            } catch {
                NSLog("AppBundleIconWriter: rollback re-sign failed: %@", error.localizedDescription)
            }
        }
    }

    private func refreshFinder(_ appURL: URL) {
        do {
            try fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: appURL.path)
        } catch {
            NSLog("AppBundleIconWriter: failed to touch %@: %@", appURL.path, error.localizedDescription)
        }
        iconSetter.noteFileSystemChanged(appURL.path)
    }
}

/// Well-known locations inside an `.app` bundle.
struct BundlePaths {
    let contents: URL
    let resources: URL
    let infoPlist: URL
    let managedIcon: URL
    let codeResources: URL

    init(appURL: URL) {
        contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        resources = contents.appendingPathComponent("Resources", isDirectory: true)
        infoPlist = contents.appendingPathComponent("Info.plist", isDirectory: false)
        managedIcon = resources.appendingPathComponent("\(AppBundleIconWriter.managedIconBaseName).icns", isDirectory: false)
        codeResources = contents
            .appendingPathComponent("_CodeSignature", isDirectory: true)
            .appendingPathComponent("CodeResources", isDirectory: false)
    }

    /// `CFBundleIconFile` may be declared with or without the `.icns` extension.
    func iconURL(forDeclaredName name: String) -> URL {
        let fileName = name.lowercased().hasSuffix(".icns") ? name : "\(name).icns"
        return resources.appendingPathComponent(fileName, isDirectory: false)
    }
}
