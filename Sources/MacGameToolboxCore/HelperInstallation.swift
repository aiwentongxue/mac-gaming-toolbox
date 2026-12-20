import Darwin
import Foundation

/// A missing override is meaningful only in a well-formed, complete system list.
/// Never retain the list itself: it contains identifiers belonging to unrelated apps.
public enum HelperLaunchPolicy: String, Sendable {
    case disabled, enabled, systemDefault, unknown

    public static func parse(_ output: String) -> Self {
        let lines = output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let header = lines.first, header.replacingOccurrences(of: " ", with: "") == "disabledservices={",
              lines.last == "}" else { return .unknown }
        var result = Self.systemDefault
        for line in lines.dropFirst().dropLast() {
            let fields = line.components(separatedBy: "=>")
            guard fields.count == 2 else { return .unknown }
            let key = fields[0].trimmingCharacters(in: .whitespaces)
            guard key == HelperIdentity.serviceName || key == "\"\(HelperIdentity.serviceName)\"" else { continue }
            guard result == .systemDefault else { return .unknown }
            switch fields[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t,;")).lowercased() {
            case "disabled", "true", "1": result = .disabled
            case "enabled", "false", "0": result = .enabled
            default: return .unknown
            }
        }
        return result
    }

    public func issue(over fileOrRegistrationIssue: InstallationIssue?) -> InstallationIssue? {
        if fileOrRegistrationIssue == .unsafePath || fileOrRegistrationIssue == .unavailable { return fileOrRegistrationIssue }
        switch self {
        case .disabled: return .disabled
        case .unknown: return .unavailable
        case .systemDefault, .enabled: return fileOrRegistrationIssue
        }
    }
}

/// Only the CLI installer and the authenticated, post-health-check acknowledgement
/// use this transaction. Paths and service labels never come from an XPC argument.
public struct HelperInstallation: Sendable {
    public struct Failure: LocalizedError {
        public let stage: String
        public let detail: String

        public init(_ stage: String, _ detail: String) {
            self.stage = stage
            self.detail = detail.replacingOccurrences(of: "TOOLBOX_STAGE=", with: "cause=")
        }

        public var errorDescription: String? { "TOOLBOX_STAGE=\(stage) \(detail)" }
    }

    public struct Registration {
        let registered: (String) throws -> Bool
        let bootout: (String) throws -> Void
        let bootstrap: (String) throws -> Void
        let policy: () throws -> HelperLaunchPolicy
        let setEnabled: (Bool) throws -> Void
        let record: (String) -> Void

        public init(registered: @escaping (String) throws -> Bool,
                    bootout: @escaping (String) throws -> Void,
                    bootstrap: @escaping (String) throws -> Void,
                    policy: @escaping () throws -> HelperLaunchPolicy,
                    setEnabled: @escaping (Bool) throws -> Void,
                    record: @escaping (String) -> Void = { _ in }) {
            self.policy = policy
            self.setEnabled = setEnabled
            self.record = record
            self.registered = registered
            self.bootout = bootout
            self.bootstrap = bootstrap
        }
    }

    private let library: String
    private let owner: uid_t
    private let group: gid_t
    private var tools: String { library + "/PrivilegedHelperTools" }
    private var daemons: String { library + "/LaunchDaemons" }
    private var label: String { HelperIdentity.serviceName }
    private var executable: String { tools + "/" + label }
    private var plist: String { daemons + "/" + label + ".plist" }
    private var requirement: String { executable + ".requirement" }
    private var pending: String { executable + ".pending" }

    public init() {
        self.init(library: "/Library", owner: 0, group: 0)
    }

    // Test fixtures use ordinary files under a unique temporary directory.
    init(library: String, owner: uid_t, group: gid_t) {
        self.library = library
        self.owner = owner
        self.group = group
    }

    private func systemError(_ stage: String, _ operation: String, _ code: Int32 = errno) -> Failure {
        Failure(stage, "\(operation), errno=\(code)")
    }

    private func metadata(_ path: String) throws -> stat? {
        var info = stat()
        if lstat(path, &info) == 0 { return info }
        if errno == ENOENT { return nil }
        throw systemError("permissions", "lstat \(path)")
    }

    private func validateDirectories(create: Bool = false) throws {
        guard geteuid() == owner else { throw Failure("permissions", "Unexpected installer identity") }
        for path in [library, tools, daemons] {
            if create, path != library, try metadata(path) == nil {
                if mkdir(path, 0o755) == 0 {
                    // The authorization script uses umask 077. Read-only status probes
                    // still need to traverse these new system directories.
                    if chmod(path, 0o755) != 0 { throw systemError("permissions", "chmod \(path)") }
                } else if errno != EEXIST { throw systemError("permissions", "mkdir \(path)") }
            }
            guard let info = try metadata(path), info.st_mode & S_IFMT == S_IFDIR,
                  info.st_uid == owner, info.st_gid == group, info.st_mode & 0o022 == 0 else {
                throw Failure("permissions", "Untrusted directory \(path)")
            }
        }
    }

    /// Never follow symlinks, open devices, or modify metadata of pre-existing files.
    /// A regular file with bad permissions can be replaced, but never used for restart.
    private func existingFile(_ path: String, mode: mode_t? = nil) throws -> stat? {
        guard let info = try metadata(path) else { return nil }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
            throw Failure("permissions", "Unsafe file type or link count at \(path)")
        }
        if let mode, info.st_mode & 0o7777 != mode || info.st_uid != owner || info.st_gid != group {
            throw Failure("permissions", "Unsafe owner or mode at \(path)")
        }
        return info
    }

    private func readFile(_ path: String, mode: mode_t, maximumSize: Int) throws -> Data {
        guard let info = try existingFile(path, mode: mode), info.st_size > 0, info.st_size <= maximumSize else {
            throw Failure("health", "Missing or invalid file \(path)")
        }
        return try Data(contentsOf: URL(fileURLWithPath: path))
    }

    private func daemonConfiguration() -> [String: Any] {
        ["Label": label, "ProgramArguments": [executable], "MachServices": [label: true], "RunAtLoad": true]
    }

    /// Validate the installed files as root. The GUI intentionally cannot read the
    /// protected requirement or pending ID. This check is also used on rollback.
    public func validatedRequirement() throws -> String {
        try validateDirectories()
        guard try existingFile(executable, mode: 0o755) != nil else { throw Failure("health", "Missing executable") }
        let data = try readFile(plist, mode: 0o644, maximumSize: 64 * 1024)
        guard let daemon = try PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary,
              daemon.isEqual(to: daemonConfiguration()) else { throw Failure("health", "Unexpected launch daemon configuration") }
        let bytes = try readFile(requirement, mode: 0o600, maximumSize: 64 * 1024)
        guard let text = String(data: bytes, encoding: .utf8), !text.isEmpty, !text.contains("\0") else {
            throw Failure("health", "Invalid signing requirement")
        }
        return text
    }

    public func pendingID() throws -> UUID? {
        guard try existingFile(pending, mode: 0o600) != nil else { return nil }
        let bytes = try readFile(pending, mode: 0o600, maximumSize: 36)
        guard let id = UUID(uuidString: String(decoding: bytes, as: UTF8.self)) else {
            throw Failure("health", "Invalid pending installation ID")
        }
        return id
    }

    private func locked<T>(_ work: () throws -> T) throws -> T {
        // A lock on the trusted directory leaves no permanent writable lock file.
        let fd = open(tools, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { throw systemError("permissions", "open helper directory") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw systemError("staging", "installer busy") }
        // Release the lock at the transaction boundary, even if a child process
        // still holds a duplicate descriptor between fork and exec.
        defer { _ = flock(fd, LOCK_UN) }
        return try work()
    }

    private struct Replacement {
        let path: String
        let temporary: String
        let old: stat?

        func swap(rollback: Bool = false) throws {
            let flags = (old == nil ? RENAME_EXCL : RENAME_SWAP) | RENAME_NOFOLLOW_ANY
            let result = rollback && old == nil
                ? renamex_np(path, temporary, UInt32(flags))
                : renamex_np(temporary, path, UInt32(flags))
            guard result == 0 else {
                throw Failure(rollback ? "rollback" : "replace", "rename \(path), errno=\(errno)")
            }
        }
    }

    private func stage(_ data: Data, at path: String, mode: mode_t, id: UUID) throws -> Replacement {
        let destination = URL(fileURLWithPath: path)
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).\(id.uuidString).staged").path
        let old = try existingFile(path)
        let fd = open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW_ANY | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw systemError("staging", "create \(temporary)") }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: data)
            if owner == 0 && fchown(fd, owner, group) != 0 { throw systemError("permissions", "fchown") }
            guard fchmod(fd, mode) == 0 else { throw systemError("permissions", "fchmod") }
            try file.synchronize()
            try file.close()
            guard try existingFile(temporary, mode: mode)?.st_size == off_t(data.count) else {
                throw Failure("staging", "Failed staged file size check")
            }
            return Replacement(path: path, temporary: temporary, old: old)
        } catch {
            unlink(temporary)
            throw error
        }
    }

    public func install(binary: Data, clientRequirement: String, registration: Registration,
                        allowEnable: Bool = false,
                        verifyPrevious: (URL) throws -> Void,
                        verify: (URL) throws -> Void) throws {
        try validateDirectories(create: true)
        try locked {
            let id = UUID()
            var staged = [Replacement]()
            var preserveRecoveryFiles = false
            defer {
                if !preserveRecoveryFiles { for file in staged { unlink(file.temporary) } }
            }
            guard !binary.isEmpty, !clientRequirement.isEmpty, !clientRequirement.contains("\0") else {
                throw Failure("staging", "Missing installation data")
            }
            let configuration = try PropertyListSerialization.data(fromPropertyList: daemonConfiguration(),
                                                                   format: .xml, options: 0)
            staged.append(try stage(Data(id.uuidString.utf8), at: pending, mode: 0o600, id: id))
            let program = try stage(binary, at: executable, mode: 0o755, id: id)
            staged.append(program)
            staged.append(try stage(Data(clientRequirement.utf8), at: requirement, mode: 0o600, id: id))
            staged.append(try stage(configuration, at: plist, mode: 0o644, id: id))
            try verify(URL(fileURLWithPath: program.temporary))

            let originalPolicy = try registration.policy()
            registration.record("print-disabled system: \(label)=\(originalPolicy.rawValue)")
            guard originalPolicy != .unknown else { throw Failure("policy", "Cannot determine disabled state") }
            guard originalPolicy != .disabled || allowEnable else {
                throw Failure("disabled", "Explicit repair required, enable skipped")
            }
            let wasRegistered = try registration.registered(label)
            // The previous build can legitimately have a different digest. Require a
            // valid, signed program under the same versioned label and matching DR.
            let canRestart = wasRegistered && (try? validatedRequirement()) == clientRequirement &&
                (try? verifyPrevious(URL(fileURLWithPath: executable))) != nil
            var replaced = [Replacement]()
            var attemptedBootstrap = false
            var restoreDisabled = false
            do {
                if originalPolicy == .disabled {
                    restoreDisabled = true
                    registration.record("enable requested")
                    try registration.setEnabled(true)
                    let confirmed = try registration.policy()
                    registration.record("enable exit=0, policy=\(confirmed.rawValue)")
                    guard confirmed == .enabled || confirmed == .systemDefault else {
                        throw Failure("enable", "Persistent disable override not cleared")
                    }
                } else {
                    registration.record("enable skipped (not disabled)")
                }
                if wasRegistered {
                    try registration.bootout(label)
                    guard try !registration.registered(label) else { throw Failure("bootout", "Prior service remains loaded") }
                }
                for file in staged {
                    let now = try existingFile(file.path)
                    guard now?.st_ino == file.old?.st_ino, now?.st_dev == file.old?.st_dev else {
                        throw Failure("replace", "Destination changed during installation")
                    }
                    try file.swap()
                    replaced.append(file)
                }
                guard try validatedRequirement() == clientRequirement, try pendingID() == id else {
                    throw Failure("replace", "Installed configuration changed")
                }
                try verify(URL(fileURLWithPath: executable))
                attemptedBootstrap = true
                registration.record("bootstrap requested")
                try registration.bootstrap(plist)
                guard try registration.registered(label) else { throw Failure("registration", "Service missing after bootstrap") }
                registration.record("bootstrap exit=0, registration verified")
            } catch let failure {
                registration.record("transaction failed: \(failure.localizedDescription)")
                var rollbackErrors: [String] = []
                do {
                    if attemptedBootstrap, try registration.registered(label) {
                        try registration.bootout(label)
                    }
                    while let file = replaced.last {
                        try file.swap(rollback: true)
                        replaced.removeLast()
                    }
                    // A stop can report failure even if launchd already unloaded it.
                    if canRestart, try !registration.registered(label) {
                        guard try validatedRequirement() == clientRequirement else { throw Failure("rollback", "Prior configuration changed") }
                        try verifyPrevious(URL(fileURLWithPath: executable))
                        try registration.bootstrap(plist)
                        guard try registration.registered(label) else { throw Failure("rollback", "Prior service not registered") }
                    }
                } catch {
                    preserveRecoveryFiles = !replaced.isEmpty
                    rollbackErrors.append(error.localizedDescription)
                }
                // Policy rollback is independent of file recovery and applies only
                // to the current label, if this transaction attempted to enable it.
                if restoreDisabled {
                    do {
                        if try registration.policy() != .disabled { try registration.setEnabled(false) }
                        guard try registration.policy() == .disabled else { throw Failure("rollback", "Disable not restored") }
                        registration.record("rollback: original disabled state restored")
                    } catch { rollbackErrors.append(error.localizedDescription) }
                }
                if !rollbackErrors.isEmpty {
                    throw Failure("rollback", "Repair required. \(failure.localizedDescription), \(rollbackErrors.joined(separator: ", "))")
                }
                throw failure
            }
        }
    }

    /// Called only on a separate, authenticated XPC request after the app has
    /// received this daemon's health response. Never called by a diagnostic probe.
    public func finalize(_ id: UUID, registration: Registration) throws {
        try validateDirectories()
        try locked {
            _ = try validatedRequirement()
            guard try pendingID() == id, try registration.registered(label) else {
                throw Failure("finalize", "Stale or unregistered installation")
            }
            for version in HelperIdentity.legacyVersions where version < HelperIdentity.version {
                let oldLabel = "\(HelperIdentity.helperIdentifier).v\(version)"
                let oldTool = tools + "/" + oldLabel
                let paths = [daemons + "/" + oldLabel + ".plist", oldTool, oldTool + ".requirement"]
                let existing = try paths.filter { path in
                    guard let file = try existingFile(path) else { return false }
                    guard file.st_uid == owner, file.st_gid == group else { throw Failure("finalize", "Unexpected legacy file owner") }
                    return true
                }
                if try registration.registered(oldLabel) {
                    try registration.bootout(oldLabel)
                    guard try !registration.registered(oldLabel) else { throw Failure("finalize", "Prior service remains loaded") }
                }
                for path in existing where unlink(path) != 0 { throw systemError("finalize", "unlink \(path)") }
            }
            guard unlink(pending) == 0 else { throw systemError("finalize", "clear installation ID") }
        }
    }
}

/// Create mount directories relative to verified directory descriptors. No component
/// may redirect access via a symlink, including one installed after the client check.
public enum PrivilegedDirectoryCreation {
    public static func create(_ path: String) throws {
        guard path.hasPrefix("/"), !path.contains("\0") else { throw ToolboxError.invalidPath(path) }
        var parts = path.split(separator: "/").map(String.init)
        guard let first = parts.first, !parts.contains("."), !parts.contains("..") else {
            throw ToolboxError.invalidPath(path)
        }
        if ["tmp", "var", "etc"].contains(first) { parts.insert("private", at: 0) }
        var directory = open("/", O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(directory) }
        let flags = O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        for part in parts {
            var next = openat(directory, part, flags)
            if next < 0, errno == ENOENT {
                guard mkdirat(directory, part, 0o700) == 0 || errno == EEXIST else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                next = openat(directory, part, flags)
            }
            guard next >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            close(directory)
            directory = next
        }
    }
}
