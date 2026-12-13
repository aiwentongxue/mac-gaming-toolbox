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
    var installations = 0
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

    func install() async throws {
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
                version: badVersion ? 11 : HelperIdentity.version, serviceName: HelperIdentity.serviceName, installationID: pending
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
    #expect(classify("TOOLBOX_STAGE=bootstrap exit=5") == .installation(.registration))
    #expect(classify("TOOLBOX_STAGE=rollback failed") == .installation(.recovery))
    #expect(classify("unknown") == .installation(.installationFailed))
}

@Test func capturedCommandPreservesStatusAndBothStreams() async throws {
    let result = try await ProcessCommandRunner().runCapturing("/bin/sh", arguments: ["-c", "printf out; printf err >&2; exit 17"])
    #expect(result.outputString == "out")
    #expect(result.errorString == "err")
    #expect(result.exitCode == 17)
}

