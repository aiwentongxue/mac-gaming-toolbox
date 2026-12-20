import Foundation
import Testing
@testable import MacGameToolboxCore

private actor HelperDouble: HelperEnvironment {
    var appError: InstallationIssue?
    var problem: InstallationIssue?
    var installError: ToolboxError?
    var afterInstall: InstallationIssue?
    var probeError: ToolboxError?
    var badVersion = false
    var lostReplies = false
    var pending: UUID?
    var staleHealth = false
    func simulateStaleHealth() { staleHealth = true }
    var installations = 0
    var enableRequests = 0
    var requests: [PrivilegedRequest] = []
    var deletions = 0
    var interruptions = 0
    var finalizations = 0
    var slow = false

    init(problem: InstallationIssue? = nil, appError: InstallationIssue? = nil) {
        self.problem = problem
        self.appError = appError
    }

    func configure(failure: ToolboxError? = nil, postflight: InstallationIssue? = nil,
                   probe: ToolboxError? = nil, lostReplies: Bool = false,
                   interruptions: Int = 0, badVersion: Bool = false, slow: Bool = false) {
        installError = failure
        afterInstall = postflight
        probeError = probe
        self.lostReplies = lostReplies
        self.interruptions = interruptions
        self.badVersion = badVersion
        self.slow = slow
    }

    func preflight() throws {
        if let appError { throw ToolboxError.installation(appError) }
    }

    func inspect() -> HelperInspection { HelperInspection(issue: problem, running: problem == nil, details: "") }

    func install(allowEnable: Bool = false) async throws {
        if allowEnable { enableRequests += 1 }
        installations += 1
        if slow { try await Task.sleep(for: .milliseconds(80)) }
        if let installError { throw installError }
        problem = afterInstall
        pending = UUID()
    }

    func send(_ request: PrivilegedRequest) throws -> Data? {
        requests.append(request)
        switch request {
        case .healthCheck:
            if interruptions > 0 {
                interruptions -= 1
                throw ToolboxError.helperUnavailable("interrupted")
            }
            if let probeError { throw probeError }
            return try JSONEncoder().encode(HelperHealth(
                version: badVersion ? 11 : HelperIdentity.version, serviceName: HelperIdentity.serviceName, installationID: staleHealth ? nil : pending
            ))
        case .finalizeInstallation(let id):
            finalizations += 1
            guard pending == id else { throw ToolboxError.installation(.recovery) }
            if lostReplies { throw ToolboxError.helperUnavailable("invalidated") }
            pending = nil
        default:
            if lostReplies { throw ToolboxError.helperUnavailable("interrupted") }
        }
        return nil
    }

    func clear(_ entries: [URL]) throws -> Data {
        deletions += 1
        if lostReplies { throw ToolboxError.helperTimedOut }
        return try JSONEncoder().encode(CacheCleanupResult(removedCount: entries.count, failedItems: []))
    }

    nonisolated func log(_ message: String, persistent: Bool) {}
}

@Test(arguments: [InstallationIssue.wrongLocation, .missingHelper, .notExecutable, .invalidSignature, .unsafePath, .incompleteBundle])
func invalidClientNeverAuthorizes(_ issue: InstallationIssue) async {
    let env = HelperDouble(appError: issue)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    await #expect(throws: ToolboxError.installation(issue)) { try await coordinator.ensureReady(repair: true) }
    #expect(await env.installations == 0)
    #expect(await env.requests.isEmpty)
    #expect(await coordinator.state == .issue(issue))
}

@Test(arguments: [InstallationIssue.missing, .registration, .permissions, .invalidSignature, .versionMismatch, .unhealthy])
func incompleteServiceRepairThenReuse(_ issue: InstallationIssue) async throws {
    let env = HelperDouble(problem: issue)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    #expect(try await coordinator.ensureReady(repair: true))
    #expect(try await !coordinator.ensureReady(repair: true))
    #expect(await env.requests.first == .healthCheck)
    #expect(await env.installations == 1)
    #expect(await env.finalizations == 1)
    #expect(await coordinator.state == .healthy)
}

@Test func concurrentFirstUseAndRepairShareOneAuthorization() async throws {
    let env = HelperDouble(problem: .missing)
    await env.configure(slow: true)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    try await withThrowingTaskGroup(of: Void.self) { group in
        for id in 0..<32 {
            group.addTask {
                if id.isMultiple(of: 2) { try await coordinator.ensureReady(repair: true) }
                else { try await coordinator.perform(.renice([Int32(id + 10)], 0)) }
            }
        }
        try await group.waitForAll()
    }
    #expect(await env.installations == 1)
    #expect(await env.finalizations == 1)
    #expect(await env.requests.filter { if case .renice = $0 { true } else { false } }.count == 16)
}

@Test func cancelledAndPassiveActionsDoNotReauthorize() async throws {
    let env = HelperDouble(problem: .missing)
    await env.configure(failure: .authorizationCancelled, slow: true)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    async let a: Void = coordinator.perform(.addHoYoHosts)
    async let b: Bool = coordinator.ensureReady(repair: true)
    do { try await a; Issue.record("Expected cancellation") } catch { #expect(error as? ToolboxError == .authorizationCancelled) }
    do { _ = try await b; Issue.record("Expected cancellation") } catch { #expect(error as? ToolboxError == .authorizationCancelled) }
    #expect(await coordinator.state == .cancelled)
    await #expect(throws: ToolboxError.installation(.missing)) {
        try await coordinator.perform(.removeHoYoHosts, allowAuthorization: false)
    }
    let snapshot = await env.inspect()
    #expect(try await coordinator.diagnosticProbe(snapshot) == nil)
    #expect(await env.installations == 1)
    #expect(await env.requests.isEmpty)
}

@Test func diagnosticDoesNotFinalizeOrStartInactiveService() async throws {
    let env = HelperDouble()
    try await env.install()
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    #expect(try await coordinator.diagnosticProbe(HelperInspection(issue: nil, running: false, details: "")) == nil)
    #expect(await env.requests.isEmpty)
    let snapshot = await env.inspect()
    let result = try await coordinator.diagnosticProbe(snapshot)
    #expect(result?.installationID != nil)
    #expect(await env.requests == [.healthCheck])
    #expect(await env.finalizations == 0)
    #expect(await env.installations == 1)
}

@Test func zeroExitWithBrokenRegistrationIsNotSuccess() async {
    let env = HelperDouble(problem: .missing)
    await env.configure(postflight: .registration)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    await #expect(throws: ToolboxError.installation(.registration)) { try await coordinator.ensureReady() }
    await #expect(throws: ToolboxError.installation(.registration)) { try await coordinator.ensureReady() }
    #expect(await coordinator.state == .issue(.registration))
    #expect(await env.installations == 1)
    #expect(await env.finalizations == 0)
}

@Test func failedProbeAfterInstallRetainsOldVersion() async {
    let env = HelperDouble(problem: .missing)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    await env.configure(probe: .helperTimedOut)
    await #expect(throws: ToolboxError.installation(.timeout)) { try await coordinator.ensureReady(repair: true) }
    #expect(await env.requests == [.healthCheck])
    #expect(await env.finalizations == 0)
    #expect(await coordinator.state == .issue(.timeout))
}

@Test func versionMustMatchBeforeFinalization() async throws {
    let env = HelperDouble(problem: .missing)
    await env.configure(badVersion: true)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    await #expect(throws: ToolboxError.installation(.versionMismatch)) { try await coordinator.ensureReady() }
    #expect(await env.finalizations == 0)
    #expect(throws: ToolboxError.installation(.unhealthy)) { try HelperHealth.verified(nil) }
    #expect(throws: ToolboxError.installation(.unhealthy)) { try HelperHealth.verified(Data("true".utf8)) }
    let other = HelperHealth(version: 12, serviceName: "wrong", installationID: nil)
    #expect(throws: ToolboxError.installation(.versionMismatch)) { try HelperHealth.verified(JSONEncoder().encode(other)) }
}

@Test func boundedRetryAppliesToHealthOnly() async throws {
    let env = HelperDouble(problem: .missing)
    await env.configure(interruptions: 9)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    await #expect(throws: ToolboxError.installation(.connection)) { try await coordinator.perform(.addHoYoHosts) }
    #expect(await env.requests == Array(repeating: .healthCheck, count: 5))
    #expect(await env.installations == 1)
    #expect(await env.finalizations == 0)
}

@Test func transientStartupInterruptionDoesNotReinstall() async throws {
    let env = HelperDouble()
    await env.configure(interruptions: 1)
    try await PrivilegedHelperCoordinator(environment: env).perform(.addHoYoHosts)
    #expect(await env.requests == [.healthCheck, .healthCheck, .addHoYoHosts])
    #expect(await env.installations == 0)
}

@Test func lostFinalizationIsNotReplayed() async {
    let env = HelperDouble(problem: .missing)
    await env.configure(lostReplies: true)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    await #expect(throws: ToolboxError.installation(.recovery)) { try await coordinator.ensureReady() }
    #expect(await env.finalizations == 1)
    #expect(await env.installations == 1)
}

@Test func sideEffectsNeverReplayAfterConnectionLoss() async throws {
    let env = HelperDouble()
    await env.configure(lostReplies: true)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    let actions: [PrivilegedRequest] = [
        .addHoYoHosts, .removeHoYoHosts, .renice([42], -10), .createDirectory("/tmp/example"),
        .setHostnames(HostnameBackup(computerName: "sample", hostName: "sample", localHostName: "sample"))
    ]
    for action in actions {
        await #expect(throws: ToolboxError.installation(.uncertain)) { try await coordinator.perform(action) }
    }
    await #expect(throws: ToolboxError.installation(.timeout)) {
        try await coordinator.clearSystemCacheEntries([URL(fileURLWithPath: "/tmp/fixture")])
    }
    #expect(await env.deletions == 1)
    #expect(await env.requests.filter { $0 != .healthCheck } == actions)
    #expect(await env.installations == 0)
}

@Test func authorizationAndInstallerFailureClassification() {
    func classify(_ text: String) -> ToolboxError {
        HelperFailure.installerError(CommandResult(exitCode: 1, standardOutput: Data(), standardError: Data(text.utf8)))
    }
    #expect(classify("18:50: User canceled. (-128)") == .authorizationCancelled)
    #expect(classify("TOOLBOX_STAGE=permissions") == .installation(.permissions))
    #expect(classify("TOOLBOX_STAGE=signature bad code") == .installation(.invalidSignature))
    #expect(classify("TOOLBOX_STAGE=bootstrap exit=5") == .installation(.bootstrapIO))
    #expect(classify("TOOLBOX_STAGE=rollback failed") == .installation(.recovery))
    #expect(classify("unknown") == .installation(.installationFailed))
}

@Test func capturedCommandPreservesStatusAndBothStreams() async throws {
    let result = try await ProcessCommandRunner().runCapturing("/bin/sh", arguments: ["-c", "printf out; printf err >&2; exit 17"])
    #expect(result.outputString == "out")
    #expect(result.errorString == "err")
    #expect(result.exitCode == 17)
}


@Test func passiveDisabledChecksAndAutomaticActionsNeverEnable() async throws {
    let env = HelperDouble(problem: .disabled)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    let snapshot = await env.inspect()
    #expect(try await coordinator.diagnosticProbe(snapshot) == nil)
    await #expect(throws: ToolboxError.installation(.disabled)) { try await coordinator.perform(.removeHoYoHosts, allowAuthorization: false) }
    await #expect(throws: ToolboxError.installation(.disabled)) { try await coordinator.perform(.addHoYoHosts) }
    await #expect(throws: ToolboxError.installation(.disabled)) { try await coordinator.ensureReady(force: true) }
    #expect(await env.installations == 0)
    #expect(await env.requests.isEmpty)
    #expect(await coordinator.state == .issue(.disabled))
}

@Test func disabledRepairCoalescesAndRechecksWithoutNewAuthorization() async throws {
    let env = HelperDouble(problem: .disabled)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    await env.configure(slow: true)
    try await withThrowingTaskGroup(of: Void.self) { group in
        for _ in 0..<12 { group.addTask { try await coordinator.ensureReady(repair: true) } }
        try await group.waitForAll()
    }
    #expect(try await !coordinator.ensureReady(repair: true))
    #expect(await coordinator.state == .healthy)
    #expect(await env.installations == 1)
    #expect(await env.enableRequests == 1)
    #expect(await env.finalizations == 1)
    #expect(await env.requests.filter { $0 == .healthCheck }.count == 3)
}

@Test func disabledCancellationAndSubsequentRepair() async throws {
    let env = HelperDouble(problem: .disabled)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    await env.configure(failure: .authorizationCancelled)
    await #expect(throws: ToolboxError.authorizationCancelled) { try await coordinator.ensureReady(repair: true) }
    #expect(await coordinator.state == .cancelled)
    #expect(await env.requests.isEmpty)
    #expect(await env.problem == .disabled)
    await env.configure()
    #expect(try await coordinator.ensureReady(repair: true))
    #expect(await env.installations == 2)
}

@Test func persistentDisableOrStaleDaemonCannotReportSuccess() async {
    let env = HelperDouble(problem: .disabled)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    await env.configure(postflight: .disabled)
    await #expect(throws: ToolboxError.installation(.disabled)) { try await coordinator.ensureReady(repair: true) }
    #expect(await env.requests.isEmpty)
    await env.configure()
    await env.simulateStaleHealth()
    await #expect(throws: ToolboxError.installation(.unhealthy)) { try await coordinator.ensureReady(repair: true) }
    #expect(await env.finalizations == 0)
}

@Test func bootstrapFiveHasSpecificGuidanceAndDoesNotPromptInLoop() async {
    let env = HelperDouble(problem: .registration)
    let coordinator = PrivilegedHelperCoordinator(environment: env)
    let error = HelperFailure.installerError(CommandResult(exitCode: 1, standardOutput: Data(),
        standardError: Data("execution error: TOOLBOX_STAGE=bootstrap launchctl exit=5 Bootstrap failed: 5: Input/output error\r (1)".utf8)))
    #expect(error == .installation(.bootstrapIO))
    let raw = CommandResult(exitCode: 5, standardOutput: Data(), standardError: Data("Bootstrap failed: 5: Input/output error".utf8))
    #expect(HelperFailure.installerError(raw) == .installation(.bootstrapIO))
    await env.configure(failure: error)
    for _ in 0..<3 { await #expect(throws: error) { try await coordinator.ensureReady() } }
    #expect(await env.installations == 1)
    #expect(await env.enableRequests == 0)
    #expect(await env.requests.isEmpty)
    #expect(await coordinator.statusIssue(for: .registration) == .bootstrapIO)
    #expect(await coordinator.statusIssue(for: .disabled) == .disabled)
    await env.configure()
    _ = try? await coordinator.ensureReady(repair: true)
    #expect(await coordinator.state == .healthy)
    #expect(await coordinator.statusIssue(for: .registration) == .registration)
    for (message, issue) in [("enable", InstallationIssue.enableFailed), ("disabled", .disabled), ("policy", .unavailable), ("bootstrap exit=50", .registration)] {
        let result = CommandResult(exitCode: 1, standardOutput: Data(), standardError: Data("TOOLBOX_STAGE=\(message)".utf8))
        #expect(HelperFailure.installerError(result) == .installation(issue))
    }
}

// Use the real NSXPC interface and request encoding without registering a
// launchd job or running an installer as root. Only healthCheck is supported.
private final class HealthEndpoint: NSObject, NSXPCListenerDelegate, PrivilegedHelperXPCProtocol {
    let response: String

    init(_ response: String) { self.response = response }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: PrivilegedHelperXPCProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func perform(request: Data, withReply reply: @escaping (Bool, String?) -> Void) {
        guard (try? JSONDecoder().decode(PrivilegedRequest.self, from: request)) == .healthCheck else {
            reply(false, nil)
            return
        }
        reply(true, response)
    }

    func clearSystemCacheEntries(request: Data, withReply reply: @escaping (Data?, String?) -> Void) {
        reply(nil, "Unavailable in tests")
    }
}

private func anonymousHealthProbe(_ response: String) async throws -> HelperHealth {
    let server = HealthEndpoint(response)
    let listener = NSXPCListener.anonymous()
    listener.delegate = server
    listener.resume()
    let client = NSXPCConnection(listenerEndpoint: listener.endpoint)
    client.remoteObjectInterface = NSXPCInterface(with: PrivilegedHelperXPCProtocol.self)
    client.resume()
    defer {
        client.invalidate()
        listener.invalidate()
        withExtendedLifetime(server) {}
    }
    let request = try JSONEncoder().encode(PrivilegedRequest.healthCheck)
    let data: Data? = try await withCheckedThrowingContinuation { continuation in
        let proxy = client.remoteObjectProxyWithErrorHandler { error in
            continuation.resume(throwing: error)
        } as? PrivilegedHelperXPCProtocol
        guard let proxy else { continuation.resume(returning: nil); return }
        proxy.perform(request: request) { success, message in
            continuation.resume(returning: success ? message?.data(using: .utf8) : nil)
        }
    }
    return try HelperHealth.verified(data)
}

@Test func anonymousXPCChecksServiceVersionAndPendingInstallation() async throws {
    let id = UUID()
    func encoded(_ version: Int, _ label: String) throws -> String {
        let health = HelperHealth(version: version, serviceName: label, installationID: id)
        return String(decoding: try JSONEncoder().encode(health), as: UTF8.self)
    }
    let good = try encoded(HelperIdentity.version, HelperIdentity.serviceName)
    #expect(try await anonymousHealthProbe(good).installationID == id)
    let old = try encoded(HelperIdentity.version - 1, HelperIdentity.serviceName)
    let other = try encoded(HelperIdentity.version, "unrelated.service")
    for invalid in [old, other] {
        await #expect(throws: ToolboxError.installation(.versionMismatch)) { _ = try await anonymousHealthProbe(invalid) }
    }
    await #expect(throws: ToolboxError.installation(.unhealthy)) { _ = try await anonymousHealthProbe("bad reply") }
}
