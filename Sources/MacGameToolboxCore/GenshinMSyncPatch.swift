import CryptoKit
import Darwin
import Foundation

/// The standalone patch runs as the current user. Keep its receipt and log
/// directories shared so copies made outside Toolbox can be recognized.
public struct GenshinMSyncPatch: Sendable {
    public static let version = "1.0.0"
    public static let package = "Genshin-MSync-Patch-v\(version)"
    public static let archiveHash = "7647550242e52f086da6be9ba3d814cb3957f19e29bdd48ff27da834a7032e43"
    static let original = "127f0c0f22a1958cb5f1e092c2174253c88db5271a34751dc6bd4bcb4e3cf149"
    static let patched = "45ab53537fc7132662c69cfc5f28d9814d09ea03cf81c58c993b7bdedb6598eb"
    static let library = "Contents/SharedSupport/CrossOver/lib/wine/aarch64-unix/ntdll.so"
    static let name = "CrossOver Preview-Genshin-MSyncFix.app"

    public enum Action: String, Sendable { case install, diagnose, remove }
    public enum Failure: Error { case invalidPackage, incompatible, conflict, busy, failed }
    public enum CopyState: Sendable { case absent, verified, conflict }
    public struct Inspection: Sendable {
        public let packageValid: Bool
        public let build: String?
        public let compatible: Bool
        public let copy: CopyState
        public let target: URL

        public var canInstall: Bool { packageValid && compatible && copy == .absent }
        public var canRemove: Bool { packageValid && copy == .verified }
    }

    private let archive: URL?
    private let home: URL
    private let applications: URL
    private let runner = ProcessCommandRunner()
    public var logs: URL { home.appendingPathComponent("Library/Logs/Genshin-MSync-Patch") }

    public init(archive: URL?) {
        self.init(archive: archive, home: FileManager.default.homeDirectoryForCurrentUser,
                  applications: URL(fileURLWithPath: "/Applications"))
    }

    init(archive: URL?, home: URL, applications: URL) {
        self.archive = archive
        self.home = home.resolvingSymlinksInPath()
        self.applications = applications.resolvingSymlinksInPath()
    }

    private func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    private var source: URL {
        let system = applications.appendingPathComponent("CrossOver Preview.app")
        let user = home.appendingPathComponent("Applications/CrossOver Preview.app")
        return !exists(system) && exists(user) ? user : system
    }

    private var target: URL {
        let system = applications.appendingPathComponent(Self.name)
        let user = home.appendingPathComponent("Applications").resolvingSymlinksInPath()
        let local = user.appendingPathComponent(Self.name)
        if !exists(system) && (exists(local) || access(applications.path, W_OK) != 0 ||
            source.deletingLastPathComponent().path == user.path) { return local }
        return system
    }

    private func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func read(_ file: URL, limit: off_t = 16 * 1024 * 1024) -> Data? {
        var info = stat()
        guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= limit else { return nil }
        return try? Data(contentsOf: file, options: .mappedIfSafe)
    }

    private func fileHash(_ file: URL) -> String? {
        read(file).map(hash)
    }

    private func verifiedSignature(_ app: URL, original: Bool) async -> Bool {
        var args = ["--verify", "--deep", "--strict"]
        if original {
            args.append(#"-R=anchor apple generic and identifier "com.codeweavers.CrossOver" and certificate leaf[subject.OU] = "9C6B7X7Z8E""#)
        }
        return (try? await runner.run("/usr/bin/codesign", arguments: args + [app.path])) != nil
    }

    // Mirrors identity() in v1.0.0. The script independently rechecks ownership
    // and the full signature before moving a copy to the Trash.
    private func matchesReceipt(_ app: URL) -> Bool {
        // zsh expands the output directory with :A. Foundation can shorten
        // /private/tmp to /tmp, which would produce a different receipt key.
        guard let canonical = realpath(app.path, nil) else { return false }
        defer { free(canonical) }
        let path = String(cString: canonical)
        let key = hash(Data(path.utf8))
        let receipt = home.appendingPathComponent("Library/Application Support/Genshin-MSync-Patch/\(key).receipt")
        var info = stat()
        guard lstat(app.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              let bytes = read(receipt, limit: 8192), let text = String(data: bytes, encoding: .utf8),
              let main = fileHash(app.appendingPathComponent("Contents/MacOS/CrossOver Preview")),
              let resources = fileHash(app.appendingPathComponent("Contents/_CodeSignature/CodeResources")) else { return false }
        let identity = "\(info.st_dev):\(info.st_ino):\(info.st_birthtimespec.tv_sec)"
        return text == [identity, main, resources, path, ""].joined(separator: "\n")
    }

    private func copyState(_ app: URL) async -> CopyState {
        guard exists(app) else { return .absent }
        guard matchesReceipt(app),
              let infoData = read(app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
              info["CFBundleVersion"] as? String == "27.0.0.41428",
              info["CFBundleIdentifier"] as? String == "com.codeweavers.CrossOver",
              fileHash(app.appendingPathComponent(Self.library)) == Self.patched,
              await verifiedSignature(app, original: false) else { return .conflict }
        return .verified
    }

    public func inspect() async -> Inspection {
        let app = source, destination = target
        let info = read(app.appendingPathComponent("Contents/Info.plist")).flatMap {
            try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
        }
        let build = info?["CFBundleVersion"] as? String
        var arm64: Int32 = 0
        var length = MemoryLayout.size(ofValue: arm64)
        let supported = sysctlbyname("hw.optional.arm64", &arm64, &length, nil, 0) == 0 && arm64 == 1
        var compatible = supported && build == "27.0.0.41428" &&
            info?["CFBundleShortVersionString"] as? String == "20261211" &&
            app.resolvingSymlinksInPath().path == app.path &&
            fileHash(app.appendingPathComponent(Self.library)) == Self.original
        if compatible { compatible = await verifiedSignature(app, original: true) }
        return Inspection(packageValid: archive.flatMap(fileHash) == Self.archiveHash, build: build,
                          compatible: compatible, copy: await copyState(destination), target: destination)
    }

    public func verifiedCopy() async throws -> URL {
        let app = target
        guard await copyState(app) == .verified else { throw Failure.conflict }
        return app
    }

    public func run(_ action: Action, expectedTarget: URL) async throws {
        guard let archive, let bytes = read(archive, limit: 1024 * 1024), hash(bytes) == Self.archiveHash else {
            throw Failure.invalidPackage
        }
        let state = await inspect()
        guard state.target.path == expectedTarget.path else { throw Failure.conflict }
        switch action {
        case .install:
            guard state.compatible else { throw Failure.incompatible }
            guard state.canInstall else { throw Failure.conflict }
        case .remove:
            guard state.canRemove else { throw Failure.conflict }
        case .diagnose: break
        }
        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("GenshinPatch-\(UUID().uuidString)")
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        let zip = stage.appendingPathComponent("patch.zip")
        try bytes.write(to: zip, options: .withoutOverwriting)
        _ = try await runner.run("/usr/bin/ditto", arguments: ["-x", "-k", zip.path, stage.path])
        let script = stage.appendingPathComponent("\(Self.package)/scripts/genshin-msync-patch")
        let directory = state.target.deletingLastPathComponent()
        if action == .install && !exists(directory) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        var args = ["HOME=\(home.path)", "/bin/zsh", "-f", script.path, action.rawValue,
                    "--source", source.path, "--output-dir", directory.path, "--no-reveal"]
        if action == .remove { args.append("--yes") }
        let result = try await runner.runCapturing("/usr/bin/env", arguments: args)
        if result.exitCode != 0 {
            let output = result.outputString + result.errorString
            if output.contains("请先退出 CrossOver Preview") { throw Failure.busy }
            throw Failure.failed
        }
        switch action {
        case .install: guard await copyState(state.target) == .verified else { throw Failure.failed }
        case .remove: guard !exists(state.target) else { throw Failure.failed }
        case .diagnose: break
        }
    }
}
