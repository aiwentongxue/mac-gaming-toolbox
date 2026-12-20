import Darwin
import Foundation
#if SWIFT_PACKAGE
import MacGameToolboxCore
#endif
import Security
import OSLog

private let installation = HelperInstallation()
private typealias InstallFailure = HelperInstallation.Failure
private let logger = Logger(subsystem: "com.iven.macgametoolbox", category: "PrivilegedHelper")

enum HelperError: LocalizedError {
    case notRoot, invalidClient, invalidArguments, invalidProcess, commandFailed(String)
    var errorDescription: String? {
        switch self {
        case .notRoot: "Helper is not running as root"
        case .invalidClient: "Untrusted XPC client"
        case .invalidArguments: "Invalid privileged operation arguments"
        case .invalidProcess: "Invalid or missing process"
        case .commandFailed(let message): message
        }
    }
}

final class HelperService: NSObject, PrivilegedHelperXPCProtocol {
    private let lock = NSLock()
    private var acknowledgedID: UUID?

    func perform(request: Data, withReply reply: @escaping (Bool, String?) -> Void) {
        do {
            guard geteuid() == 0 else { throw HelperError.notRoot }
            let request = try JSONDecoder().decode(PrivilegedRequest.self, from: request)
            // Avoid logging payloads such as file paths, hostnames and process lists.
            let response = try lock.withLock { try performValidated(request) }
            reply(true, response)
        } catch {
            logger.error("Request failed: \(error.localizedDescription, privacy: .private)")
            reply(false, error.localizedDescription)
        }
    }

    func clearSystemCacheEntries(request: Data, withReply reply: @escaping (Data?, String?) -> Void) {
        do {
            guard geteuid() == 0 else { throw HelperError.notRoot }
            let entries = try JSONDecoder().decode([URL].self, from: request)
            let result = try SystemCacheCleanup.clear(entries)
            reply(try JSONEncoder().encode(result), nil)
        } catch {
            logger.error("Cache cleanup request failed: \(error.localizedDescription, privacy: .private)")
            reply(nil, error.localizedDescription)
        }
    }

    private func performValidated(_ request: PrivilegedRequest) throws -> String? {
        switch request {
        case .healthCheck:
            try ToolboxTrust.validateCurrentHelper(at: URL(fileURLWithPath: HelperIdentity.installedHelperPath))
            let id = try installation.pendingID()
            let health = HelperHealth(version: HelperIdentity.version, serviceName: HelperIdentity.serviceName,
                                      installationID: id)
            let data = try JSONEncoder().encode(health)
            acknowledgedID = id
            return String(decoding: data, as: UTF8.self)
        case .finalizeInstallation(let id):
            guard acknowledgedID == id else { throw HelperError.invalidArguments }
            try ToolboxTrust.validateCurrentHelper(at: URL(fileURLWithPath: HelperIdentity.installedHelperPath))
            try installation.finalize(id, registration: registration())
            acknowledgedID = nil
        case .addHoYoHosts: try rewriteHosts(addBlock: true)
        case .removeHoYoHosts: try rewriteHosts(addBlock: false)
        case .renice(let pids, let priority):
            guard !pids.isEmpty,
                  pids.count <= 64, pids.allSatisfy({ $0 > 1 }),
                  ProcessPriorityLevel(rawValue: priority) != nil else {
                throw HelperError.invalidArguments
            }
            var updatedCount = 0
            for pid in pids {
                // Process scans are inherently racy; a short-lived Wine child may
                // disappear before the helper handles the complete PID batch.
                guard kill(pid, 0) == 0 else { continue }
                if setpriority(PRIO_PROCESS, UInt32(pid), priority) == 0 {
                    updatedCount += 1
                } else if errno != ESRCH {
                    throw HelperError.commandFailed("setpriority failed for \(pid): errno \(errno)")
                }
            }
            guard updatedCount > 0 else { throw HelperError.invalidProcess }
        case .setHostnames(let names):
            guard InputValidation.computerName(names.computerName), InputValidation.hostname(names.hostName), InputValidation.hostname(names.localHostName) else { throw HelperError.invalidArguments }
            try run("/usr/sbin/scutil", ["--set", "ComputerName", names.computerName])
            try run("/usr/sbin/scutil", ["--set", "HostName", names.hostName])
            try run("/usr/sbin/scutil", ["--set", "LocalHostName", names.localHostName])
            try run("/usr/bin/dscacheutil", ["-flushcache"])
        case .createDirectory(let value):
            try PrivilegedDirectoryCreation.create(value)
        }
        return nil
    }
}

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let service = HelperService()
    private let requirementText: String

    init(requirementText: String) {
        self.requirementText = requirementText
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard trustedClient(connection) else {
            logger.error("Rejected XPC client pid \(connection.processIdentifier)")
            return false
        }
        logger.info("Accepted XPC client pid \(connection.processIdentifier)")
        connection.exportedInterface = NSXPCInterface(with: PrivilegedHelperXPCProtocol.self)
        connection.exportedObject = service
        connection.resume()
        return true
    }

    private func trustedClient(_ connection: NSXPCConnection) -> Bool {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid: connection.processIdentifier] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code else { return false }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return false }

        let appURL = URL(fileURLWithPath: HelperIdentity.expectedAppPath)
        guard appURL.resolvingSymlinksInPath().path == appURL.path,
              let appBundle = Bundle(url: appURL),
              appBundle.bundleIdentifier == HelperIdentity.appIdentifier,
              let expectedExecutable = appBundle.executableURL?.standardizedFileURL else { return false }
        var clientURL: CFURL?
        guard SecCodeCopyPath(staticCode, [], &clientURL) == errSecSuccess,
              let clientPath = (clientURL as URL?)?.standardizedFileURL,
              clientPath.path == appURL.path || clientPath.path == expectedExecutable.path else { return false }

        var information: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let dictionary = information as? [String: Any],
              dictionary[kSecCodeInfoIdentifier as String] as? String == HelperIdentity.appIdentifier else { return false }

        guard (try? installation.validatedRequirement()) == requirementText else { return false }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(requirementText as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), requirement) == errSecSuccess
    }
}

private func installerSource() throws -> URL {
    let path = CommandLine.arguments[0]
    let url = URL(fileURLWithPath: path)
    // Foundation may normalize /private/var to /var even when no link was traversed.
    guard let resolved = realpath(path, nil) else { throw InstallFailure("path", "Missing installer") }
    defer { free(resolved) }
    guard String(cString: resolved) == path else {
        throw InstallFailure("path", "Invalid installer path")
    }
    if path != HelperIdentity.embeddedURL.path {
        let parent = url.deletingLastPathComponent()
        var directory = stat()
        var program = stat()
        guard parent.deletingLastPathComponent().path == "/private/var/tmp",
              parent.lastPathComponent.hasPrefix("com.iven.macgametoolbox."),
              url.lastPathComponent == HelperIdentity.embeddedURL.lastPathComponent,
              lstat(parent.path, &directory) == 0, directory.st_mode & S_IFMT == S_IFDIR,
              directory.st_uid == 0, directory.st_gid == 0, directory.st_mode & 0o7777 == 0o700,
              lstat(path, &program) == 0, program.st_mode & S_IFMT == S_IFREG, program.st_nlink == 1,
              program.st_uid == 0, program.st_gid == 0, program.st_mode & 0o7022 == 0 else {
            throw InstallFailure("permissions", "Untrusted installer staging area")
        }
    }
    return url
}

private func installPersistentHelper(for appPath: String, allowEnable: Bool) throws {
    guard appPath == HelperIdentity.expectedAppPath else { throw InstallFailure("path", "App location changed") }
    let source = try installerSource()
    let requirement: String
    do {
        requirement = try ToolboxTrust.validateInstalledApp()
        try ToolboxTrust.validateCurrentHelper(at: source)
        guard FileManager.default.contentsEqual(atPath: source.path, andPath: HelperIdentity.embeddedURL.path) else {
            throw HelperError.invalidClient
        }
    } catch { throw InstallFailure("signature", error.localizedDescription) }

    var trace: [String] = []
    do {
        try installation.install(binary: Data(contentsOf: source), clientRequirement: requirement,
                                 registration: registration { trace.append($0) }, allowEnable: allowEnable,
                                 verifyPrevious: { _ = try ToolboxTrust.validateHelper(at: $0) }) { candidate in
            do {
                _ = try ToolboxTrust.validateHelper(at: candidate)
                guard try ToolboxTrust.validateInstalledApp() == requirement,
                      FileManager.default.contentsEqual(atPath: candidate.path, andPath: HelperIdentity.embeddedURL.path) else {
                    throw HelperError.invalidClient
                }
            } catch { throw InstallFailure("signature", error.localizedDescription) }
        }
        print(trace.joined(separator: " | "))
    } catch let failure as InstallFailure {
        // osascript discards stdout on a failed command. Preserve the stage
        // and the outcomes of enable, bootstrap and rollback on stderr.
        throw InstallFailure(failure.stage, ([failure.detail] + trace).joined(separator: " | "))
    }
}

private func registration(record: @escaping (String) -> Void = { _ in }) -> HelperInstallation.Registration {
    HelperInstallation.Registration(
        registered: { label in
            try launchctl(["print", "system/" + label], stage: "registration", allowMissing: true)
        },
        bootout: { label in
            _ = try launchctl(["bootout", "system/" + label], stage: "bootout", allowMissing: true)
        },
        bootstrap: { path in
            _ = try launchctl(["bootstrap", "system", path], stage: "bootstrap")
        },
        policy: {
            var state = HelperLaunchPolicy.unknown
            _ = try launchctl(["print-disabled", "system"], stage: "policy") {
                state = HelperLaunchPolicy.parse($0)
            }
            return state
        },
        setEnabled: { enabled in
            // The target is fixed. No service name is accepted from the caller.
            _ = try launchctl([enabled ? "enable" : "disable", "system/" + HelperIdentity.serviceName],
                              stage: enabled ? "enable" : "rollback")
        },
        record: record
    )
}

private func launchctl(_ arguments: [String], stage: String, allowMissing: Bool = false,
                       readOutput: ((String) -> Void)? = nil) throws -> Bool {
    let process = Process()
    let errors = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = arguments
    process.standardOutput = readOutput == nil ? FileHandle.nullDevice : errors
    process.standardError = readOutput == nil ? errors : FileHandle.nullDevice
    do { try process.run() }
    catch { throw InstallFailure(stage, error.localizedDescription) }
    let deadline = DispatchWorkItem {
        if process.isRunning { process.terminate() }
    }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5, execute: deadline)
    defer { deadline.cancel() }
    let diagnostic = errors.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let code = process.terminationStatus
    if code == 0 {
        readOutput?(String(decoding: diagnostic, as: UTF8.self))
        return true
    }
    if readOutput != nil { throw InstallFailure(stage, "print-disabled exit=\(code)") }
    let message = String(decoding: diagnostic.prefix(2048), as: UTF8.self)
    if allowMissing && (code == 113 || message.contains("Could not find service")) { return false }
    throw InstallFailure(stage, "launchctl exit=\(code) \(message)")
}

func run(_ executable: String, _ arguments: [String]) throws {
    let process = Process()
    let error = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardError = error
    try process.run()
    let diagnostic = error.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw HelperError.commandFailed(String(decoding: diagnostic.prefix(2048), as: UTF8.self))
    }
}

func rewriteHosts(addBlock: Bool) throws {
    let url = URL(fileURLWithPath: "/etc/hosts")
    let original = try String(contentsOf: url, encoding: .utf8)
    let updated = HostsFileEditor.replacingManagedBlock(
        in: original,
        domains: GamingService.hoyoDomains,
        enabled: addBlock,
        legacyDomains: GamingService.legacyHoYoDomains
    )
    let temporary = URL(fileURLWithPath: "/etc/.mac-game-toolbox-hosts-\(getpid())")
    try updated.write(to: temporary, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o644, .ownerAccountID: 0, .groupOwnerAccountID: 0], ofItemAtPath: temporary.path)
    _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
    try run("/usr/bin/dscacheutil", ["-flushcache"])
}

do {
    guard geteuid() == 0 else { throw InstallFailure("permissions", HelperError.notRoot.localizedDescription) }
    if CommandLine.arguments.count == 3, ["--install", "--repair-disabled"].contains(CommandLine.arguments[1]) {
        try installPersistentHelper(for: CommandLine.arguments[2], allowEnable: CommandLine.arguments[1] == "--repair-disabled")
        exit(EXIT_SUCCESS)
    }
    guard CommandLine.arguments.count == 1 else { throw HelperError.invalidArguments }
    try ToolboxTrust.validateCurrentHelper(at: URL(fileURLWithPath: HelperIdentity.installedHelperPath))
    let requirement = try installation.validatedRequirement()
    guard try ToolboxTrust.validateInstalledApp() == requirement else { throw HelperError.invalidClient }
    let delegate = ListenerDelegate(requirementText: requirement)
    let listener = NSXPCListener(machServiceName: HelperIdentity.serviceName)
    // The system authenticates the peer before the delegate's path, ID and DR checks.
    listener.setConnectionCodeSigningRequirement(requirement)
    listener.delegate = delegate
    listener.resume()
    withExtendedLifetime((listener, delegate)) { RunLoop.current.run() }
} catch {
    let report = (error as? InstallFailure) ?? InstallFailure("staging", error.localizedDescription)
    logger.error("Helper startup failed: \(report.localizedDescription, privacy: .private)")
    FileHandle.standardError.write(Data((report.localizedDescription + "\n").utf8))
    exit(EXIT_FAILURE)
}
