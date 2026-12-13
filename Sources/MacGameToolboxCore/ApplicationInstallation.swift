import Darwin
import Foundation

/// Observations for the UI and diagnostics. Only ToolboxTrust can authorize a privileged operation.
public struct ApplicationInstallation: Sendable {
    public enum Location: String, Sendable {
        case standard, diskImage, downloads, desktop, userApplications, renamed, numberedCopy, translocation, other
    }

    public static let destination = URL(fileURLWithPath: HelperIdentity.expectedAppPath, isDirectory: true)
    public let currentURL: URL
    public let location: Location
    private let volume: URL?
    private let onImage: Bool?
    private let pathIsExact: Bool

    public static func inspect() async -> Self {
        let url = Bundle.main.bundleURL.standardizedFileURL
        let mount = try? url.resourceValues(forKeys: [.volumeURLKey]).volume
        var onImage: Bool?
        if let mount {
            if ["/", "/System/Volumes/Data"].contains(mount.path) {
                onImage = false
            } else if let result = try? await ProcessCommandRunner().run("/usr/bin/hdiutil", arguments: ["info", "-plist"]) {
                onImage = isImageVolume(mount, inventory: result.standardOutput)
            }
        }
        return Self(url: url, home: FileManager.default.homeDirectoryForCurrentUser, volume: mount, onImage: onImage)
    }

    static func isImageVolume(_ volume: URL, inventory: Data) -> Bool? {
        guard let plist = try? PropertyListSerialization.propertyList(from: inventory, format: nil) as? [String: Any],
              let images = plist["images"] as? [[String: Any]] else { return nil }
        let mount = volume.standardizedFileURL.path
        for image in images {
            guard let entities = image["system-entities"] as? [[String: Any]] else { return nil }
            for entity in entities {
                if let path = entity["mount-point"] as? String, URL(fileURLWithPath: path).standardizedFileURL.path == mount {
                    return true
                }
            }
        }
        return false
    }

    init(url: URL, home: URL, volume: URL?, onImage: Bool?) {
        currentURL = url.standardizedFileURL
        self.volume = volume
        self.onImage = onImage
        let path = currentURL.path
        let target = Self.destination
        pathIsExact = path == target.path && currentURL.resolvingSymlinksInPath().path == target.path
        if currentURL.pathComponents.contains("AppTranslocation") {
            location = .translocation
        } else if onImage == true {
            location = .diskImage
        } else if pathIsExact {
            location = .standard
        } else if currentURL.deletingLastPathComponent().path == target.deletingLastPathComponent().path {
            let name = NSRegularExpression.escapedPattern(for: target.deletingPathExtension().lastPathComponent)
            location = currentURL.lastPathComponent.range(
                of: "^" + name + #" (?:[0-9]+|\([0-9]+\))\.app$"#, options: .regularExpression
            ) == nil ? .renamed : .numberedCopy
        } else if path.hasPrefix(home.appendingPathComponent("Downloads").path + "/") {
            location = .downloads
        } else if path.hasPrefix(home.appendingPathComponent("Desktop").path + "/") {
            location = .desktop
        } else if path.hasPrefix(home.appendingPathComponent("Applications").path + "/") {
            location = .userApplications
        } else {
            location = .other
        }
    }

    public var diagnosticDescription: String {
        """
        Running bundle path: \(currentURL.path)
        Expected bundle path: \(Self.destination.path)
        Standard installation path: \(pathIsExact)
        Launch location: \(location.rawValue)
        Running volume: \(volume?.path ?? "unavailable")
        Running from disk image: \(onImage.map { $0 ? "yes" : "no" } ?? "unknown")
        App Translocation: \(location == .translocation ? "suspected (path marker)" : "unknown (no path marker)")
        """
    }
}

/// User-level app installation. No elevated copy, shell command or modification of the source bundle.
public struct ApplicationInstaller: Sendable {
    public enum Action: Sendable { case install, replace, openInstalled }
    public enum Failure: Error, Equatable {
        case unsafeTarget, changed, unableToRestore(URL)
    }

    public struct Proposal: Sendable, Equatable {
        public let action: Action
        public var sourceVersion: String { source.version }
        public var installedVersion: String? { existing?.version }
        fileprivate let source: Copy
        fileprivate let existing: Copy?
    }

    fileprivate struct Copy: Sendable, Equatable {
        let device: dev_t
        let inode: ino_t
        let version: String
        let build: String
    }

    private let source: URL
    private let target: URL
    private let validate: @Sendable (URL) throws -> Void

    public init() {
        source = Bundle.main.bundleURL.standardizedFileURL
        target = ApplicationInstallation.destination
        validate = { url in _ = try ToolboxTrust.validateApp(at: url) }
    }

    // Isolated test fixtures use a temporary destination and a fake signing authority.
    init(source: URL, target: URL, validate: @escaping @Sendable (URL) throws -> Void) {
        self.source = source
        self.target = target
        self.validate = validate
    }

    private static func fileError() -> Error {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private func inspectCopy(_ url: URL) throws -> Copy? {
        var before = stat()
        guard lstat(url.path, &before) == 0 else {
            if errno == ENOENT { return nil }
            throw Self.fileError()
        }
        guard (before.st_mode & S_IFMT) == S_IFDIR, url.resolvingSymlinksInPath().path == url.standardizedFileURL.path else {
            throw Failure.unsafeTarget
        }
        try validate(url)
        // Bundle(url:) can cache the old Info.plist after an atomic swap.
        let data = try Data(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == HelperIdentity.appIdentifier,
              let version = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String,
              [version, build].allSatisfy({ $0.range(of: #"^[0-9]+(?:\.[0-9]+)*$"#, options: .regularExpression) != nil })
        else { throw Failure.unsafeTarget }
        var after = stat()
        guard lstat(url.path, &after) == 0, before.st_dev == after.st_dev, before.st_ino == after.st_ino else {
            throw Failure.changed
        }
        return Copy(device: before.st_dev, inode: before.st_ino, version: version, build: build)
    }

    public func proposal() throws -> Proposal {
        guard source.path != target.path, let current = try inspectCopy(source) else { throw Failure.changed }
        let installed: Copy?
        do { installed = try inspectCopy(target) }
        catch { throw Failure.unsafeTarget }
        guard let installed else { return Proposal(action: .install, source: current, existing: nil) }
        let order = current.version.compare(installed.version, options: .numeric)
        let newer = order == .orderedDescending ||
            (order == .orderedSame && current.build.compare(installed.build, options: .numeric) == .orderedDescending)
        return Proposal(action: newer ? .replace : .openInstalled, source: current, existing: installed)
    }

    /// The caller must confirm this exact proposal before replacement. Retain the old
    /// copy until launch succeeds; never delete an item whose identity has changed.
    public func execute(_ approved: Proposal, launch: @MainActor @Sendable (URL) async throws -> Void) async throws {
        guard try proposal() == approved else { throw Failure.changed }
        if approved.action == .openInstalled {
            try await launch(target)
            return
        }
        let parent = target.deletingLastPathComponent()
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC
        let directory = open(parent.path, flags)
        guard directory >= 0 else { throw Self.fileError() }
        defer { close(directory) }
        let name = target.lastPathComponent
        let temporary = ".macgametoolbox-install-" + UUID().uuidString
        let stagingURL = parent.appendingPathComponent(temporary, isDirectory: true)
        let stagedApp = stagingURL.appendingPathComponent(name, isDirectory: true)
        guard mkdirat(directory, temporary, 0o700) == 0 else { throw Self.fileError() }
        let staging = openat(directory, temporary, flags)
        guard staging >= 0 else { throw Self.fileError() }
        defer { close(staging) }
        var stageInfo = stat()
        guard fstat(staging, &stageInfo) == 0, stageInfo.st_uid == geteuid(), stageInfo.st_mode & 0o077 == 0 else {
            throw Failure.unsafeTarget
        }
        var canDiscardStaging = true
        func stillStaging() -> Bool {
            var current = stat()
            return lstat(stagingURL.path, &current) == 0 &&
                current.st_ino == stageInfo.st_ino && current.st_dev == stageInfo.st_dev
        }
        defer {
            if canDiscardStaging, stillStaging() {
                _ = removefileat(staging, name, nil, UInt32(REMOVEFILE_RECURSIVE))
                _ = unlinkat(directory, temporary, AT_REMOVEDIR)
            }
        }
        try FileManager.default.copyItem(at: source, to: stagedApp)
        guard let staged = try inspectCopy(stagedApp),
              staged.version == approved.source.version, staged.build == approved.source.build,
              try proposal() == approved, stillStaging() else { throw Failure.changed }

        let replace = approved.action == .replace
        let operation = UInt32((replace ? RENAME_SWAP : RENAME_EXCL) | RENAME_NOFOLLOW_ANY)
        guard renameatx_np(staging, name, directory, name, operation) == 0 else { throw Self.fileError() }
        canDiscardStaging = false
        do {
            guard stillStaging(), try inspectCopy(target) == staged,
                  try inspectCopy(stagedApp) == approved.existing else { throw Failure.changed }
            try await launch(target)
        } catch {
            // Reversal relies on inode identity, not signature validity: a failed
            // verification of the just-installed copy must still permit rollback.
            var published = stat()
            guard stillStaging(), fstatat(directory, name, &published, AT_SYMLINK_NOFOLLOW) == 0,
                  published.st_dev == staged.device, published.st_ino == staged.inode,
                  (try? inspectCopy(stagedApp)) == approved.existing,
                  renameatx_np(directory, name, staging, name, operation) == 0 else {
                throw Failure.unableToRestore(stagingURL)
            }
            canDiscardStaging = true
            throw error
        }
        canDiscardStaging = !replace || (try? inspectCopy(stagedApp)) == approved.existing
    }
}
