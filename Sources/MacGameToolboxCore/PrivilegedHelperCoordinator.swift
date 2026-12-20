import Foundation

public enum HelperState: Sendable, Equatable {
    case unchecked, checking, installing, repairing, registeredIdle, healthy, cancelled
    case issue(InstallationIssue)
}

public struct HelperInspection: Sendable {
    public let issue: InstallationIssue?
    public let running: Bool
    public let details: String

    public init(issue: InstallationIssue?, running: Bool, details: String) {
        self.issue = issue
        self.running = running
        self.details = details
    }
}

/// The production implementation supplies the fixed, signed installer and the XPC transport.
/// No file paths, commands or caller-selected service labels pass over the installation protocol.
public protocol HelperEnvironment: Sendable {
    func preflight() async throws
    func inspect() async -> HelperInspection
    func install(allowEnable: Bool) async throws
    func send(_ request: PrivilegedRequest) async throws -> Data?
    func clear(_ entries: [URL]) async throws -> Data
    func log(_ message: String, persistent: Bool)
}

public enum HelperFailure {
    public static func classify(_ error: Error) -> InstallationIssue {
        switch error as? ToolboxError {
        case .installation(let issue): return issue
        case .helperTimedOut: return .timeout
        case .helperUnavailable: return .connection
        default: return .installationFailed
        }
    }

    public static func installerError(_ result: CommandResult) -> ToolboxError {
        let output = result.errorString + "\n" + result.outputString
        if output.contains("(-128)") { return .authorizationCancelled }
        let stage = output.components(separatedBy: "TOOLBOX_STAGE=").dropFirst().last?
            .prefix(while: { $0.isLetter }).lowercased()
        switch stage {
        case "path": return .installation(.unsafePath)
        case "signature": return .installation(.invalidSignature)
        case "permissions": return .installation(.permissions)
        case "disabled": return .installation(.disabled)
        case "enable": return .installation(.enableFailed)
        case "policy": return .installation(.unavailable)
        case "bootstrap" where output.range(of: #"(?:exit=|Bootstrap failed:\s*)5\b"#, options: .regularExpression) != nil:
            return .installation(.bootstrapIO)
        case nil where output.range(of: #"Bootstrap failed:\s*5\b"#, options: .regularExpression) != nil:
            return .installation(.bootstrapIO)
        case "bootstrap", "bootout", "registration": return .installation(.registration)
        case "rollback", "finalize": return .installation(.recovery)
        case "health": return .installation(.unhealthy)
        default: return .installation(.installationFailed)
        }
    }
}

public actor PrivilegedHelperCoordinator {
    private let environment: any HelperEnvironment
    private var current: Task<Bool, Error>?
    private var observer: (@MainActor @Sendable (HelperState) -> Void)?
    private var busyRequests = 0
    private var lastAutomaticFailure: InstallationIssue?
    public private(set) var state: HelperState = .unchecked

    public init(environment: any HelperEnvironment) {
        self.environment = environment
    }

    public func observe(_ action: @escaping @MainActor @Sendable (HelperState) -> Void) async {
        observer = action
        await action(state)
    }

    private func update(_ newState: HelperState) async {
        state = newState
        await observer?(newState)
    }

    /// Returns true if a new installation was necessary. All callers share the
    /// same task even while the actor is reentrant at an authorization prompt.
    @discardableResult
    public func ensureReady(repair: Bool = false, force: Bool = false) async throws -> Bool {
        if let current { return try await current.value }
        let task = Task { try await prepare(repair: repair, force: force) }
        current = task
        defer { current = nil }
        return try await task.value
    }

    private func prepare(repair: Bool, force: Bool) async throws -> Bool {
        let label = repair ? "repair" : "prepare"
        var installing = false
        await update(.checking)
        do {
            try await environment.preflight()
            let initial = await environment.inspect()
            environment.log("\(label) preflight passed, service=\(initial.issue?.rawValue ?? "registered")", persistent: repair)
            var problem = initial.issue
            if problem == nil && !force {
                do {
                    let health = try await probe(retry: true)
                    try await finalizeIfNeeded(health)
                    lastAutomaticFailure = nil
                    await update(.healthy)
                    if repair { environment.log("repair: current service passed XPC health check, no changes", persistent: true) }
                    return false
                } catch {
                    problem = HelperFailure.classify(error)
                    // A finalization command must not be repeated in the same transaction.
                    if problem == .recovery { throw error }
                }
            }
            if let problem, problem == .unsafePath || problem == .unavailable { throw ToolboxError.installation(problem) }
            if problem == .disabled && !repair {
                environment.log("Helper persistently disabled; enable skipped without explicit repair", persistent: false)
                throw ToolboxError.installation(.disabled)
            }
            if !repair, let lastAutomaticFailure { throw ToolboxError.installation(lastAutomaticFailure) }
            // Do not replace a service while another operation is being executed.
            guard busyRequests == 0 else { throw ToolboxError.installation(.unhealthy) }
            installing = true
            await update(repair ? .repairing : .installing)
            environment.log("\(label) requesting authorization, reason=\(problem?.rawValue ?? "forced")", persistent: true)
            try await environment.install(allowEnable: repair && problem == .disabled)
            environment.log("\(label) installer completed, checking registered files", persistent: true)
            try await environment.preflight()
            let result = await environment.inspect()
            environment.log("post-install inspection: \(result.details)", persistent: false)
            if let issue = result.issue { throw ToolboxError.installation(issue) }
            let health = try await probe(retry: true)
            // A new installation must respond with its pending transaction, not
            // an old daemon that still happens to speak the same protocol.
            guard health.installationID != nil else { throw ToolboxError.installation(.unhealthy) }
            try await finalizeIfNeeded(health)
            let final = await environment.inspect()
            if let issue = final.issue { throw ToolboxError.installation(issue) }
            lastAutomaticFailure = nil
            environment.log("\(label) verified v\(health.version), registration and XPC health passed", persistent: true)
            await update(.healthy)
            return true
        } catch {
            let cancelled = (error as? ToolboxError) == .authorizationCancelled || error is CancellationError
            let issue = HelperFailure.classify(error)
            if installing && !cancelled {
                lastAutomaticFailure = issue
                if issue == .bootstrapIO || issue == .enableFailed || issue == .registration || issue == .recovery {
                    let check = await environment.inspect()
                    environment.log("post-failure inspection: \(check.details)", persistent: false)
                }
            }
            let detail = cancelled ? "cancelled" : issue.rawValue
            environment.log("\(label) \(installing ? "installation/verification" : "preflight") \(detail), \((error as NSError).domain) \((error as NSError).code)", persistent: installing || repair)
            await update(cancelled ? .cancelled : .issue(issue))
            if cancelled { throw ToolboxError.authorizationCancelled }
            throw ToolboxError.installation(issue)
        }
    }

    private func finalizeIfNeeded(_ health: HelperHealth) async throws {
        guard let id = health.installationID else { return }
        do {
            _ = try await environment.send(.finalizeInstallation(id))
            let current = try await probe(retry: false)
            guard current.installationID == nil else { throw ToolboxError.installation(.recovery) }
            environment.log("upgrade finalized, verified active v\(current.version)", persistent: true)
        } catch {
            environment.log("finalization failed: \(error)", persistent: true)
            throw ToolboxError.installation(.recovery)
        }
    }

    private func probe(retry: Bool) async throws -> HelperHealth {
        var attempt = 1
        while true {
            do {
                return try HelperHealth.verified(await environment.send(.healthCheck))
            } catch {
                let issue = HelperFailure.classify(error)
                if retry { environment.log("healthCheck attempt \(attempt) failed: \(issue.rawValue) \(error)", persistent: false) }
                guard retry, issue == .connection, attempt < 5 else { throw error }
                attempt += 1
                try await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// A passive refresh after a failed bootstrap still sees an absent job.
    /// Keep the actionable error instead of immediately suggesting the same repair.
    public func statusIssue(for observed: InstallationIssue) -> InstallationIssue {
        if (observed == .registration || observed == .missing) && lastAutomaticFailure == .bootstrapIO {
            return .bootstrapIO
        }
        return observed
    }

    /// Never authorize, install, start an idle daemon, or retire a previous version on export.
    public func diagnosticProbe(_ inspection: HelperInspection) async throws -> HelperHealth? {
        guard current == nil, inspection.running, inspection.issue == nil else { return nil }
        try await environment.preflight()
        return try await probe(retry: false)
    }

    public func perform(_ request: PrivilegedRequest, allowAuthorization: Bool = true) async throws {
        if case .finalizeInstallation = request { throw ToolboxError.installation(.unsafePath) }
        if allowAuthorization { try await ensureReady() }
        else if let current { _ = try? await current.value }
        busyRequests += 1
        defer { busyRequests -= 1 }
        if !allowAuthorization {
            try await environment.preflight()
            let snapshot = await environment.inspect()
            if let issue = snapshot.issue { throw ToolboxError.installation(issue) }
            _ = try await probe(retry: false)
        }
        guard request != .healthCheck else { return }
        try Task.checkCancellation()
        do { _ = try await environment.send(request) }
        catch { throw await operationFailure(error) }
    }

    public func clearSystemCacheEntries(_ entries: [URL]) async throws -> CacheCleanupResult {
        // CacheService has already obtained authorization before deleting any user files.
        // Never initiate a fresh installation or repeat a deletion in the middle of a batch.
        if let current { _ = try await current.value }
        busyRequests += 1
        defer { busyRequests -= 1 }
        try await environment.preflight()
        try Task.checkCancellation()
        do {
            let data = try await environment.clear(entries)
            return try JSONDecoder().decode(CacheCleanupResult.self, from: data)
        } catch { throw await operationFailure(error) }
    }

    private func operationFailure(_ error: Error) async -> Error {
        environment.log("privileged request failed (not replayed): \(error)", persistent: false)
        if case .commandFailed = error as? ToolboxError { return error }
        let issue: InstallationIssue = HelperFailure.classify(error) == .timeout ? .timeout : .uncertain
        await update(.issue(issue))
        return ToolboxError.installation(issue)
    }
}
