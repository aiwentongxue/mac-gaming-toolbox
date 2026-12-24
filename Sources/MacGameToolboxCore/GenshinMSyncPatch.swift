import CryptoKit
import Darwin
import Foundation

/// The standalone patch runs as the current user. Keep its receipt and log
/// directories shared so copies made outside Toolbox can be recognized.
public struct GenshinMSyncPatch: Sendable {
    public static let version = "1.1.0"
    public static let package = "Genshin-MSync-Patch-v\(version)"
    public static let archiveHash = "e5d2132812b77c0b914eb8ce9455ca37c09a525bd9e9f78deb02511aba0632fd"
    // Keep every Wine-specific address bound to the matching signed build.
    struct Revision: Sendable {
        let release, wine: String
        let original, unsigned, patched: String
        let stubOffset, callOffset: Int
        let stub, call: [UInt8]
    }

    static let revisions: [String: Revision] = [
        "27.0.0.41531": Revision(
            release: "20261223", wine: "wine-12.0-rc2-8967-ga92c2647f93",
            original: "c1a5a1c1443af3e5140a5e6a79a70102b3b7d1b396b9a32a8fd66cc88849ab80",
            unsigned: "a622261b288a2b1f08c1b1600affd237d7d0e94ec6cace2b521b36082978053e",
            patched: "6e69f02d9d80fb720e59b8e72c9d695d936b6824b86b23b3fa1b7bc49a0debda",
            stubOffset: 0x2cac4, callOffset: 0x449dc,
            stub: [0x28, 0xb7, 0x27, 0x18, 0x88, 0x1f, 0x16, 0x34, 0xc0, 0x03, 0x5f, 0xd6],
            call: [0x3a, 0xa0, 0xff, 0x97]),
        "27.0.0.41428": Revision(
            release: "20261211", wine: "wine-11.23-8960-gaa9ede6446f",
            original: "127f0c0f22a1958cb5f1e092c2174253c88db5271a34751dc6bd4bcb4e3cf149",
            unsigned: "61d970aab85fbcb35f2b54d6f802ac3ea1503ea8417b52a09898e7433de8238e",
            patched: "45ab53537fc7132662c69cfc5f28d9814d09ea03cf81c58c993b7bdedb6598eb",
            stubOffset: 0x3a9e4, callOffset: 0x4408c,
            stub: [0x28, 0xbe, 0x20, 0x18, 0xa8, 0xda, 0x0e, 0x34, 0xc0, 0x03, 0x5f, 0xd6],
            call: [0x56, 0xda, 0xff, 0x97])
    ]

    static func revision(for info: [String: Any]) -> Revision? {
        guard info["CFBundleIdentifier"] as? String == "com.codeweavers.CrossOver",
              info["CFBundleExecutable"] as? String == "CrossOver Preview",
              let build = info["CFBundleVersion"] as? String, let revision = revisions[build],
              info["CFBundleShortVersionString"] as? String == revision.release else { return nil }
        return revision
    }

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
        public let copyBuild: String?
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

    // Mirrors the standalone installer’s identity(). The script independently rechecks ownership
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

    private func copyState(_ app: URL) async -> (state: CopyState, build: String?) {
        guard exists(app) else { return (.absent, nil) }
        guard matchesReceipt(app),
              let infoData = read(app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
              let revision = Self.revision(for: info),
              fileHash(app.appendingPathComponent(Self.library)) == revision.patched,
              await verifiedSignature(app, original: false) else { return (.conflict, nil) }
        return (.verified, info["CFBundleVersion"] as? String)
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
        var compatible = false
        if supported, let info, let revision = Self.revision(for: info),
           app.resolvingSymlinksInPath().path == app.path,
           fileHash(app.appendingPathComponent(Self.library)) == revision.original {
            compatible = await verifiedSignature(app, original: true)
        }
        let copy = await copyState(destination)
        return Inspection(packageValid: archive.flatMap(fileHash) == Self.archiveHash, build: build,
                          compatible: compatible, copy: copy.state, copyBuild: copy.build, target: destination)
    }

    public func verifiedCopy() async throws -> URL {
        let app = target
        guard await copyState(app).state == .verified else { throw Failure.conflict }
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
        case .install: guard await copyState(state.target).state == .verified else { throw Failure.failed }
        case .remove: guard !exists(state.target) else { throw Failure.failed }
        case .diagnose: break
        }
    }
}
