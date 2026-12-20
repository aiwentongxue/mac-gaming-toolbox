import Darwin
import Foundation
import Testing
@testable import MacGameToolboxCore

private final class InstallationFixture {
    typealias Failure = HelperInstallation.Failure

    let root: URL
    let installation: HelperInstallation
    let label = HelperIdentity.serviceName
    var executable: URL { root.appendingPathComponent("PrivilegedHelperTools/\(label)") }
    var plist: URL { root.appendingPathComponent("LaunchDaemons/\(label).plist") }
    var requirement: URL { executable.appendingPathExtension("requirement") }
    var pending: URL { executable.appendingPathExtension("pending") }
    var registered: Set<String> = []
    var events: [String] = []
    var failureCount = 0
    var policy = HelperLaunchPolicy.systemDefault
    var ignoreEnable = false
    var skipRegistration = false
    var onBootout: (() throws -> Void)?

    init() throws {
        let temp = FileManager.default.temporaryDirectory
        guard let resolved = realpath(temp.path, nil) else { throw Failure("test", "Cannot resolve temporary directory") }
        defer { free(resolved) }
        root = URL(fileURLWithPath: String(cString: resolved)).appendingPathComponent("Toolbox Test \(UUID())")
        installation = HelperInstallation(library: root.path, owner: geteuid(), group: getegid())
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var registration: HelperInstallation.Registration {
        HelperInstallation.Registration(
            registered: { self.registered.contains($0) },
            bootout: {
                self.events.append("stop " + $0)
                self.registered.remove($0)
                try self.onBootout?()
            },
            bootstrap: { path in
                guard path == self.plist.path else { throw Failure("test", "Unexpected launch path") }
                self.events.append("start")
                if self.failureCount > 0 {
                    self.failureCount -= 1
                    throw Failure("bootstrap", "Simulated failure")
                }
                if !self.skipRegistration { self.registered.insert(self.label) }
            },
            policy: { self.policy },
            setEnabled: { enabled in
                self.events.append(enabled ? "enable" : "disable")
                if !self.ignoreEnable { self.policy = enabled ? .enabled : .disabled }
            })
    }

    func install(_ signature: String = "signed", invalidSignature: Bool = false, allowEnable: Bool = false) throws {
        try installation.install(binary: Data(signature.utf8), clientRequirement: "valid-app",
                                 registration: registration, allowEnable: allowEnable,
                                 verifyPrevious: { url in
            let previous = try String(contentsOf: url, encoding: .utf8)
            guard previous.hasPrefix("signed") else { throw Failure("signature", "Corrupt prior build") }
        }) { url in
            let data = try Data(contentsOf: url)
            if invalidSignature || data != Data(signature.utf8) {
                throw Failure("signature", "Rejected test program")
            }
        }
    }

    func addLegacy(_ legacyLabel: String) throws -> [URL] {
        let tool = root.appendingPathComponent("PrivilegedHelperTools/\(legacyLabel)")
        let files = [tool, tool.appendingPathExtension("requirement"),
                     root.appendingPathComponent("LaunchDaemons/\(legacyLabel).plist")]
        for url in files { try Data("legacy".utf8).write(to: url) }
        registered.insert(legacyLabel)
        return files
    }
}

@Suite struct HelperInstallationTests {
    @Test func onlyCurrentLabelControlsPersistentState() {
        let key = HelperIdentity.serviceName
        let others = """
        disabled services = {
            "\(key)0" => disabled
            "com.iven.macgametoolbox.appdrop.helper" => disabled
            "com.iven.macgametoolbox.helper.v11" => disabled
        """
        #expect(HelperLaunchPolicy.parse(others + "\n}") == .systemDefault)
        for value in ["disabled", "true", "1"] {
            #expect(HelperLaunchPolicy.parse(others + "\n\t\"\(key)\" => \(value)\n}") == .disabled)
        }
        for value in ["enabled", "false", "0"] {
            #expect(HelperLaunchPolicy.parse(others + "\n\t\(key) => \(value)\n}") == .enabled)
        }
        for invalid in ["", "permission denied", others, others + "\n\(key) => ???\n}",
                        others + "\n\(key) => enabled\n\(key) => disabled\n}"] {
            #expect(HelperLaunchPolicy.parse(invalid) == .unknown)
        }
        #expect(HelperLaunchPolicy.disabled.issue(over: .missing) == .disabled)
        #expect(HelperLaunchPolicy.disabled.issue(over: .registration) == .disabled)
        #expect(HelperLaunchPolicy.disabled.issue(over: .unsafePath) == .unsafePath)
        #expect(HelperLaunchPolicy.unknown.issue(over: nil) == .unavailable)
        #expect(HelperLaunchPolicy.enabled.issue(over: .registration) == .registration)
        #expect(HelperLaunchPolicy.systemDefault.issue(over: .missing) == .missing)
    }

    @Test func readRealSystemPolicyWithoutChanges() async throws {
        let result = try await ProcessCommandRunner().runCapturing("/bin/launchctl", arguments: ["print-disabled", "system"])
        #expect(result.exitCode == 0)
        #expect(HelperLaunchPolicy.parse(result.outputString) != .unknown)
    }

    @Test func cleanerDisabledOrRemovedHelperRequiresExplicitRepair() throws {
        for removeFiles in [false, true] {
            let fixture = try InstallationFixture()
            try fixture.install()
            fixture.registered.remove(fixture.label)
            fixture.policy = .disabled
            fixture.events = []
            if removeFiles {
                for file in [fixture.executable, fixture.plist, fixture.requirement, fixture.pending] {
                    try FileManager.default.removeItem(at: file)
                }
            }
            #expect(throws: HelperInstallation.Failure.self) { try fixture.install() }
            #expect(fixture.events.isEmpty)
            #expect(fixture.policy == .disabled)
            try fixture.install("signed repaired", allowEnable: true)
            #expect(fixture.events == ["enable", "start"])
            #expect(fixture.policy == .enabled && fixture.registered == [fixture.label])
            #expect(try fixture.installation.validatedRequirement() == "valid-app")
        }
    }

    @Test func cannotChangePolicyWithoutValidSignatureOrKnownState() throws {
        let fixture = try InstallationFixture()
        fixture.policy = .disabled
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install(invalidSignature: true, allowEnable: true) }
        fixture.policy = .unknown
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install(allowEnable: true) }
        #expect(fixture.events.isEmpty)
    }

    @Test func blockedEnableDoesNotBootstrap() throws {
        let fixture = try InstallationFixture()
        fixture.policy = .disabled
        fixture.ignoreEnable = true
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install(allowEnable: true) }
        #expect(fixture.events == ["enable"])
        #expect(!FileManager.default.fileExists(atPath: fixture.executable.path))
    }

    @Test func failedRegistrationRestoresPriorDisabledFlagAndFiles() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        let id = try fixture.installation.pendingID()
        fixture.registered = ["com.iven.macgametoolbox.appdrop.helper"]
        fixture.events = []
        fixture.policy = .disabled
        fixture.failureCount = 1
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install("signed changed", allowEnable: true) }
        #expect(fixture.policy == .disabled)
        #expect(fixture.events == ["enable", "start", "disable"])
        #expect(try fixture.installation.pendingID() == id)
        #expect(try String(contentsOf: fixture.executable, encoding: .utf8) == "signed")
        #expect(fixture.registered == ["com.iven.macgametoolbox.appdrop.helper"])
    }

    @Test func firstInstallAndRepeatRepair() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        let first = try #require(try fixture.installation.pendingID())
        #expect(try fixture.installation.validatedRequirement() == "valid-app")
        #expect(fixture.events == ["start"])
        try fixture.install("signed again")
        #expect(try fixture.installation.pendingID() != first)
        #expect(fixture.events == ["start", "stop " + fixture.label, "start"])
        #expect(try String(contentsOf: fixture.executable, encoding: .utf8) == "signed again")
    }

    @Test func immediateRepairAfterFailureReleasesInstallerLock() throws {
        let fixture = try InstallationFixture()
        for _ in 0..<20 {
            fixture.failureCount = 1
            do {
                try fixture.install()
                Issue.record("A rejected bootstrap succeeded")
            } catch let error as HelperInstallation.Failure {
                #expect(error.stage == "bootstrap")
            }
            try fixture.install()
            #expect(fixture.registered == [fixture.label])
        }
    }

    @Test func rejectedStageCannotStopRunningService() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        let id = try fixture.installation.pendingID()
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install(invalidSignature: true) }
        #expect(fixture.events == ["start"])
        #expect(try fixture.installation.pendingID() == id)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.plist.deletingLastPathComponent().path).count == 1)
    }

    @Test func rollbackRestoresPriorFilesAndRegistration() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        let old = try fixture.installation.pendingID()
        fixture.failureCount = 1
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install("signed replacement") }
        #expect(try fixture.installation.pendingID() == old)
        #expect(try String(contentsOf: fixture.executable, encoding: .utf8) == "signed")
        #expect(fixture.events == ["start", "stop " + fixture.label, "start", "start"])
        #expect(fixture.registered.contains(fixture.label))
    }

    @Test func failedStopRechecksRegistrationAndRestartsOriginal() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        let old = try fixture.installation.pendingID()
        fixture.onBootout = { throw HelperInstallation.Failure("bootout", "failure after unload") }
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install("signed replacement") }
        #expect(fixture.registered.contains(fixture.label))
        #expect(try fixture.installation.pendingID() == old)
        #expect(try String(contentsOf: fixture.executable, encoding: .utf8) == "signed")
    }

    @Test func overlappingInstallersCannotSwapEachOthersFiles() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        fixture.onBootout = { [unowned fixture] in
            fixture.onBootout = nil
            #expect(throws: HelperInstallation.Failure.self) { try fixture.install("signed unexpected") }
        }
        try fixture.install("signed update")
        #expect(try String(contentsOf: fixture.executable, encoding: .utf8) == "signed update")
        #expect(fixture.events == ["start", "stop " + fixture.label, "start"])
    }

    @Test func failureToRestoreServiceMarksRepairRequired() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        fixture.failureCount = 2
        do {
            try fixture.install("signed replacement")
            Issue.record("Unexpected installation success")
        } catch let error as HelperInstallation.Failure {
            #expect(error.stage == "rollback")
            #expect(error.localizedDescription.components(separatedBy: "TOOLBOX_STAGE=").count == 2)
        }
        #expect(!fixture.registered.contains(fixture.label))
        try fixture.install()
        #expect(fixture.registered.contains(fixture.label))
    }

    @Test func missingRegistrationIsNotSuccess() throws {
        let fixture = try InstallationFixture()
        fixture.skipRegistration = true
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install() }
        #expect(!FileManager.default.fileExists(atPath: fixture.executable.path))
        #expect(try fixture.installation.pendingID() == nil)
        fixture.skipRegistration = false
        try fixture.install()
        #expect(fixture.registered.contains(fixture.label))
    }

    @Test func corruptedFilesAreNotReactivatedOnFailure() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        try Data("damaged".utf8).write(to: fixture.executable)
        fixture.failureCount = 1
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install() }
        #expect(!fixture.registered.contains(fixture.label))
        try Data("malformed".utf8).write(to: fixture.plist)
        #expect(throws: (any Error).self) { try fixture.installation.validatedRequirement() }
        try fixture.install()
        #expect(try fixture.installation.validatedRequirement() == "valid-app")
    }

    @Test func badPermissionsAreDetectedAndRepaired() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        #expect(chmod(fixture.requirement.path, 0o644) == 0)
        #expect(throws: HelperInstallation.Failure.self) { try fixture.installation.validatedRequirement() }
        try fixture.install()
        #expect(try fixture.installation.validatedRequirement() == "valid-app")
        #expect(chmod(fixture.root.path, 0o777) == 0)
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install() }
    }

    @Test func symlinkAndHardlinkTargetsRemainUntouched() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        let unrelated = fixture.root.appendingPathComponent("unrelated")
        try Data("untouched".utf8).write(to: unrelated)
        for symbolic in [true, false] {
            try FileManager.default.removeItem(at: fixture.requirement)
            if symbolic {
                try FileManager.default.createSymbolicLink(at: fixture.requirement, withDestinationURL: unrelated)
            } else {
                try FileManager.default.linkItem(at: unrelated, to: fixture.requirement)
            }
            #expect(throws: HelperInstallation.Failure.self) { try fixture.install() }
            #expect(try String(contentsOf: unrelated, encoding: .utf8) == "untouched")
            #expect(fixture.events == ["start"])
        }
    }

    @Test func destinationChangedDuringSwapRollsBackEarlierFiles() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        let previous = try fixture.installation.pendingID()
        let plist = fixture.plist
        fixture.onBootout = { try Data("changed".utf8).write(to: plist, options: .atomic) }
        #expect(throws: HelperInstallation.Failure.self) { try fixture.install("signed update") }
        #expect(try fixture.installation.pendingID() == previous)
        #expect(try String(contentsOf: fixture.executable, encoding: .utf8) == "signed")
        #expect(try String(contentsOf: fixture.plist, encoding: .utf8) == "changed")
        #expect(!fixture.registered.contains(fixture.label))
    }

    @Test func onlyAcknowledgedIDMayRetireKnownLegacyVersions() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        let legacy = HelperIdentity.helperIdentifier + ".v11"
        let other = HelperIdentity.appIdentifier + ".appdrop.helper"
        let old = try fixture.addLegacy(legacy)
        let separate = try fixture.addLegacy(other)
        try fixture.install()
        let id = try #require(try fixture.installation.pendingID())
        #expect(throws: HelperInstallation.Failure.self) { try fixture.installation.finalize(UUID(), registration: fixture.registration) }
        #expect(old.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(fixture.registered.contains(legacy))
        try fixture.installation.finalize(id, registration: fixture.registration)
        #expect(!fixture.registered.contains(legacy))
        #expect(old.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        #expect(fixture.registered.contains(other))
        #expect(separate.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(try fixture.installation.pendingID() == nil)
        #expect(throws: HelperInstallation.Failure.self) { try fixture.installation.finalize(id, registration: fixture.registration) }
    }

    @Test func legacyLinkBlocksRetirementWithoutErasingPendingID() throws {
        let fixture = try InstallationFixture()
        try fixture.install()
        let id = try #require(try fixture.installation.pendingID())
        let legacy = HelperIdentity.helperIdentifier + ".v11"
        let files = try fixture.addLegacy(legacy)
        try FileManager.default.removeItem(at: files[0])
        try FileManager.default.createSymbolicLink(at: files[0], withDestinationURL: fixture.executable)
        #expect(throws: HelperInstallation.Failure.self) { try fixture.installation.finalize(id, registration: fixture.registration) }
        #expect(fixture.registered.contains(legacy))
        #expect(try fixture.installation.pendingID() == id)
        #expect(try String(contentsOf: fixture.executable, encoding: .utf8) == "signed")
    }

    @Test func directoryCreationRejectsRedirectionAndTraversal() throws {
        let fixture = try InstallationFixture()
        for invalid in ["/", "relative/path", fixture.root.path + "/../another", "/tmp/\0unsafe"] {
            #expect(throws: (any Error).self) { try PrivilegedDirectoryCreation.create(invalid) }
        }
        let child = fixture.root.appendingPathComponent("目录/More Data")
        try PrivilegedDirectoryCreation.create(child.path)
        try PrivilegedDirectoryCreation.create(child.path)
        #expect(FileManager.default.fileExists(atPath: child.path))
        let link = fixture.root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: child)
        #expect(throws: (any Error).self) { try PrivilegedDirectoryCreation.create(link.path + "/redirected") }
        #expect(!FileManager.default.fileExists(atPath: child.path + "/redirected"))
        if fixture.root.path.hasPrefix("/private/var/") {
            try PrivilegedDirectoryCreation.create(String(fixture.root.path.dropFirst("/private".count)) + "/via-alias")
            #expect(FileManager.default.fileExists(atPath: fixture.root.path + "/via-alias"))
        }
    }
}
