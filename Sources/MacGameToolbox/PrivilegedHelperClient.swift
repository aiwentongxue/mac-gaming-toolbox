import CryptoKit
import Foundation
#if SWIFT_PACKAGE
import MacGameToolboxCore
#endif

public final class PrivilegedHelperClient: PrivilegedOperating, Sendable {
    private let coordinator = PrivilegedHelperCoordinator(environment: SystemHelperEnvironment())

    public init() {}

    func observe(_ action: @escaping @MainActor @Sendable (HelperState) -> Void) async {
        await coordinator.observe(action)
    }

    func repair() async throws -> Bool {
        try await coordinator.ensureReady(repair: true)
    }

    public func perform(_ operation: PrivilegedOperation) async throws {
        try await coordinator.perform(Self.request(for: operation))
    }

    func restoreManagedHostsWithoutAuthorization() async throws {
        try await coordinator.perform(.removeHoYoHosts, allowAuthorization: false)
    }

    public func clearSystemCacheEntries(_ entries: [URL]) async throws -> CacheCleanupResult {
        try await coordinator.clearSystemCacheEntries(entries)
    }

    func readOnlyStatus() async -> HelperState {
        do {
            let environment = SystemHelperEnvironment()
            try await environment.preflight()
            let snapshot = await environment.inspect()
            if let issue = snapshot.issue { return .issue(issue) }
            guard let health = try await coordinator.diagnosticProbe(snapshot) else { return .unchecked }
            return health.installationID == nil ? .healthy : .issue(.recovery)
        } catch { return .issue(HelperFailure.classify(error)) }
    }

    public func diagnosticStatus() async -> String {
        let bundle = Bundle.main
        let location = await ApplicationInstallation.inspect()
        let embedded = bundle.bundleURL.appendingPathComponent(HelperIdentity.embeddedRelativePath)
        let snapshot = await SystemHelperEnvironment().inspect()
        let signature: String
        do {
            _ = try ToolboxTrust.validateApp(at: bundle.bundleURL)
            signature = "valid (including bundled helper and designated requirements)"
        } catch { signature = "failed: \(HelperFailure.classify(error).rawValue)" }
        let probe: String
        do {
            if let health = try await coordinator.diagnosticProbe(snapshot) {
                probe = "connected, healthy v\(health.version), trusted client and service, pending upgrade: \(health.installationID != nil)"
            } else { probe = "not probed (service not active, incomplete, or busy)" }
        } catch { probe = "not verified: \(HelperFailure.classify(error).rawValue) \(error)" }
        return """
        ===== Application Installation =====
        Version: \(GitHubReleaseChecker.currentVersion)
        Build: \(bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unavailable")
        Bundle Identifier: \(bundle.bundleIdentifier ?? "unavailable")
        \(location.diagnosticDescription)
        Signing: \(ToolboxTrust.signingKind(at: bundle.bundleURL))
        App and embedded helper trust: \(signature)
        Embedded helper: \(embedded.path)
        Embedded file: \(SystemHelperEnvironment.fileDescription(embedded.path))

        ===== Privileged Helper Status =====
        Expected helper: v\(HelperIdentity.version)
        Mach service: \(HelperIdentity.serviceName)
        \(snapshot.details)
        XPC / healthCheck: \(probe)
        Last installation or repair: \(DiagnosticFileLogger.lastHelperEvent ?? "no record")
        """
    }

    static func request(for operation: PrivilegedOperation) throws -> PrivilegedRequest {
        switch operation {
        case .healthCheck: return .healthCheck
        case .addHoYoHosts: return .addHoYoHosts
        case .removeHoYoHosts: return .removeHoYoHosts
        case .renice(let pids, let priority):
            if pids.isEmpty || pids.count > 64 || pids.contains(where: { $0 <= 1 }) {
                throw ToolboxError.commandFailed("Invalid process list")
            }
            guard ProcessPriorityLevel(rawValue: priority) != nil else {
                throw ToolboxError.commandFailed("Invalid process priority")
            }
            return .renice(pids, priority)
        case .setHostnames(let names):
            guard InputValidation.computerName(names.computerName),
                  InputValidation.hostname(names.hostName),
                  InputValidation.hostname(names.localHostName) else {
                throw ToolboxError.commandFailed("Invalid hostname")
            }
            return .setHostnames(names)
        case .createDirectory(let path):
            return .createDirectory(try InputValidation.normalizedAbsolutePath(path))
        }
    }

}

private struct SystemHelperEnvironment: HelperEnvironment {
    func log(_ message: String, persistent: Bool) {
        if persistent { DiagnosticFileLogger.recordHelperEvent(message) }
        else { DiagnosticFileLogger.write(message) }
    }

    func preflight() async throws {
        try ToolboxTrust.validateCurrentApp()
    }

    static func fileDescription(_ path: String) -> String {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            return errno == ENOENT ? "missing" : "unavailable (errno \(errno))"
        }
        let mode = String(info.st_mode & 0o7777, radix: 8)
        return "uid=\(info.st_uid) gid=\(info.st_gid) mode=0\(mode) regular=\(info.st_mode & S_IFMT == S_IFREG) executable=\(access(path, X_OK) == 0)"
    }

    func inspect() async -> HelperInspection {
        let helper = HelperIdentity.installedHelperPath
        let plist = HelperIdentity.installedPlistPath
        let requirement = HelperIdentity.requirementPath
        var issue: InstallationIssue?
        var details: [String] = []
        for (name, path, mode) in [("Helper", helper, mode_t(0o755)), ("LaunchDaemon", plist, 0o644), ("Requirement", requirement, 0o600)] {
            details.append("\(name): \(path) — \(Self.fileDescription(path))")
            var info = stat()
            guard lstat(path, &info) == 0 else {
                if errno != ENOENT { issue = .unavailable }
                else if issue == nil { issue = path == helper ? .missing : .registration }
                continue
            }
            if info.st_mode & S_IFMT != S_IFREG || info.st_nlink != 1 { issue = .unsafePath }
            else if info.st_uid != 0 || info.st_gid != 0 || info.st_mode & 0o7777 != mode {
                if issue == nil { issue = .permissions }
            } else if info.st_size <= 0, issue == nil { issue = .unhealthy }
            if path == requirement && access(path, R_OK) != 0 {
                details.append("Requirement contents: restricted to root, checked by service")
            }
        }
        for version in HelperIdentity.legacyVersions {
            let old = "/Library/PrivilegedHelperTools/\(HelperIdentity.helperIdentifier).v\(version)"
            var info = stat()
            if lstat(old, &info) == 0 {
                details.append("Previous helper file: v\(version) (not used for requests)")
                if issue == .missing { issue = .versionMismatch }
            } else if errno != ENOENT {
                details.append("Previous helper v\(version): unavailable (errno \(errno))")
            }
        }
        if issue == nil {
            do {
                _ = try ToolboxTrust.validateHelper(at: URL(fileURLWithPath: helper))
                details.append("Installed helper signature: valid")
            } catch {
                details.append("Installed helper signature: invalid")
                issue = .invalidSignature
            }
            let expected: [String: Any] = [
                "Label": HelperIdentity.serviceName, "MachServices": [HelperIdentity.serviceName: true],
                "ProgramArguments": [helper], "RunAtLoad": true
            ]
            if let data = try? Data(contentsOf: URL(fileURLWithPath: plist)),
               let config = try? PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary,
               config.isEqual(to: expected) {
                details.append("LaunchDaemon configuration: valid")
            } else {
                details.append("LaunchDaemon configuration: invalid")
                issue = .registration
            }
        }
        var running = false
        do {
            let result = try await ProcessCommandRunner().runCapturing("/bin/launchctl", arguments: ["print", "system/\(HelperIdentity.serviceName)"])
            let lines = result.outputString.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            if result.exitCode == 0 {
                // launchctl's human-readable fields can vary by OS. Explicit path
                // conflicts are actionable. Absent fields still require authenticated XPC.
                let program = lines.first { $0.hasPrefix("program = ") }
                let path = lines.first { $0.hasPrefix("path = ") }
                let conflict = program.map { $0 != "program = \(helper)" } == true ||
                    path.map { $0 != "path = \(plist)" } == true
                let paths = conflict ? "conflict" : (program != nil && path != nil ? "verified" : "unavailable")
                let state = lines.first { $0.hasPrefix("state = ") }
                running = state == "state = running"
                details.append("LaunchDaemon registered: yes, program and plist: \(paths), \(state ?? "state unavailable")")
                if let last = lines.first(where: { $0.hasPrefix("last exit code = ") }) { details.append(last) }
                if conflict && issue == nil { issue = .registration }
            } else {
                let absent = result.exitCode == 113 || result.errorString.contains("Could not find service")
                details.append("LaunchDaemon registered: \(absent ? "no" : "unavailable") (exit \(result.exitCode)) \(result.errorString.prefix(300))")
                if !absent { issue = .unavailable }
                else if issue == nil { issue = .registration }
            }
        } catch {
            details.append("LaunchDaemon status unavailable: \(error)")
            issue = .unavailable
        }
        details.append("Service inspection: \(issue?.rawValue ?? "ready for XPC probe")")
        return HelperInspection(issue: issue, running: running, details: details.joined(separator: "\n"))
    }

    func install() async throws {
        try await preflight()
        let helper = HelperIdentity.embeddedURL
        let digest = SHA256.hash(data: try Data(contentsOf: helper)).map { String(format: "%02x", $0) }.joined()
        // All paths are fixed. Never execute a mutable user-owned file after waiting for authorization.
        // Copy into a private root-owned directory and compare against the preflight digest.
        let script = #"""
        on run argv
            set sourceFile to quoted form of (item 1 of argv)
            set applicationPath to quoted form of (item 2 of argv)
            set expectedHash to quoted form of (item 3 of argv)
            set signingPolicy to quoted form of (item 4 of argv)
            set commandText to "set -eu; umask 077; d=$(/usr/bin/mktemp -d /private/var/tmp/com.iven.macgametoolbox.XXXXXXXX); " & ¬
                "trap '/bin/rm -f \"$d/MacGameToolboxPrivilegedHelper\"; /bin/rmdir \"$d\"' EXIT; " & ¬
                "/usr/sbin/chown root:wheel \"$d\"; /bin/chmod 700 \"$d\"; f=\"$d/MacGameToolboxPrivilegedHelper\"; " & ¬
                "/usr/bin/install -m 755 -o root -g wheel " & sourceFile & " \"$f\"; " & ¬
                "test \"$(/usr/bin/shasum -a 256 \"$f\" | /usr/bin/cut -d ' ' -f 1)\" = " & expectedHash & " || { echo TOOLBOX_STAGE=signature >&2; exit 1; }; " & ¬
                "/usr/bin/codesign --verify --strict --all-architectures -R=" & signingPolicy & " \"$f\" || { echo TOOLBOX_STAGE=signature >&2; exit 1; }; " & ¬
                "\"$f\" --install " & applicationPath
            do shell script commandText with administrator privileges
        end run
        """#
        let result = try await ProcessCommandRunner().runCapturing("/usr/bin/osascript", arguments: [
            "-e", script, "--", helper.path, HelperIdentity.expectedAppPath, digest, ToolboxTrust.installerPolicy
        ])
        log("authorization/installer exit=\(result.exitCode), stdout=\(result.outputString.prefix(1024)), stderr=\(result.errorString.prefix(2048))", persistent: false)
        guard result.exitCode == 0 else { throw HelperFailure.installerError(result) }
    }

    func clear(_ entries: [URL]) async throws -> Data {
        guard let data = try await sendOnce(JSONEncoder().encode(entries), cacheCleanup: true) else {
            throw ToolboxError.malformedOutput("Missing cache cleanup result")
        }
        return data
    }

    func send(_ request: PrivilegedRequest) async throws -> Data? {
        try await sendOnce(JSONEncoder().encode(request), cacheCleanup: false, health: request == .healthCheck)
    }

    private func sendOnce(_ data: Data, cacheCleanup: Bool, health: Bool = false) async throws -> Data? {
        let requirement = try ToolboxTrust.validateHelper(at: HelperIdentity.embeddedURL)
        return try await withCheckedThrowingContinuation { continuation in
            let connection = NSXPCConnection(machServiceName: HelperIdentity.serviceName, options: .privileged)
            connection.setCodeSigningRequirement(requirement)
            connection.remoteObjectInterface = NSXPCInterface(with: PrivilegedHelperXPCProtocol.self)
            let reply = XPCReply(connection: connection, continuation: continuation)
            connection.interruptionHandler = { reply.finish(.failure(ToolboxError.helperUnavailable("XPC interrupted"))) }
            connection.invalidationHandler = { reply.finish(.failure(ToolboxError.helperUnavailable("XPC invalidated"))) }
            connection.resume()
            let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                let ns = error as NSError
                reply.finish(.failure(ToolboxError.helperUnavailable("\(ns.domain) \(ns.code) \(ns.localizedDescription)")))
            } as? PrivilegedHelperXPCProtocol
            guard let proxy else {
                reply.finish(.failure(ToolboxError.helperUnavailable("Invalid XPC proxy")))
                return
            }
            if cacheCleanup {
                proxy.clearSystemCacheEntries(request: data) { result, message in
                    if let result { reply.finish(.success(result)) }
                    else { reply.finish(.failure(ToolboxError.commandFailed(message ?? "System cache cleanup failed"))) }
                }
            } else {
                proxy.perform(request: data) { success, message in
                    if success { reply.finish(.success(message?.data(using: .utf8))) }
                    else if health { reply.finish(.failure(ToolboxError.installation(.unhealthy))) }
                    else { reply.finish(.failure(ToolboxError.commandFailed(message ?? "Privileged operation failed"))) }
                }
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + (cacheCleanup ? 300 : 8)) {
                reply.finish(.failure(ToolboxError.helperTimedOut))
            }
        }
    }
}

private final class XPCReply: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data?, Error>?
    private var connection: NSXPCConnection?

    init(connection: NSXPCConnection, continuation: CheckedContinuation<Data?, Error>) {
        self.connection = connection
        self.continuation = continuation
    }

    func finish(_ result: Result<Data?, Error>) {
        lock.lock()
        guard let continuation else { lock.unlock(); return }
        self.continuation = nil
        let connection = self.connection
        self.connection = nil
        lock.unlock()
        continuation.resume(with: result)
        connection?.interruptionHandler = nil
        connection?.invalidationHandler = nil
        connection?.invalidate()
    }
}
