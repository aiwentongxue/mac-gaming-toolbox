import Foundation
import Testing
@testable import MacGameToolboxCore

@Suite("Application installation")
struct ApplicationInstallationTests {
    @Test func classifyRunningBundleOnly() {
        let home = URL(fileURLWithPath: "/Users/fixture")
        func location(_ path: String, image: Bool? = false) -> ApplicationInstallation.Location {
            ApplicationInstallation(url: URL(fileURLWithPath: path), home: home, volume: nil, onImage: image).location
        }
        #expect(location(HelperIdentity.expectedAppPath) == .standard)
        #expect(location("/Applications/Mac 游戏工具箱 2.app") == .numberedCopy)
        #expect(location("/Applications/Mac 游戏工具箱 (10).app") == .numberedCopy)
        #expect(location("/Applications/Renamed.app") == .renamed)
        #expect(location("/Users/fixture/Downloads/Subfolder/Tool.app") == .downloads)
        #expect(location("/Users/fixture/Desktop/Tool.app") == .desktop)
        #expect(location("/Users/fixture/Applications/Tool.app") == .userApplications)
        #expect(location("/Users/fixture/Downloads-old/Tool.app") == .other)
        #expect(location("/private/var/folders/xx/AppTranslocation/UUID/d/Tool.app", image: nil) == .translocation)
        #expect(location("/Volumes/Tool/Tool.app", image: true) == .diskImage)
        #expect(location("/Volumes/External/Tool.app", image: false) == .other)
    }

    @Test func imageEvidenceRequiresTheActualMount() throws {
        let info = ["images": [["system-entities": [["mount-point": "/Volumes/Tool"]]]]]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        let volume = URL(fileURLWithPath: "/Volumes/Tool")
        #expect(ApplicationInstallation.isImageVolume(volume, inventory: data) == true)
        #expect(ApplicationInstallation.isImageVolume(URL(fileURLWithPath: "/Volumes/Tool 1"), inventory: data) == false)
        #expect(ApplicationInstallation.isImageVolume(volume, inventory: Data()) == nil)
        let app = ApplicationInstallation(url: volume, home: volume, volume: nil, onImage: nil)
        #expect(app.diagnosticDescription.contains("Running from disk image: unknown"))
    }

    private struct Fixture: Sendable {
        let root: URL
        var source: URL { root.appendingPathComponent("Tool's 下载.app") }
        var target: URL { root.appendingPathComponent("Applications/Mac 游戏工具箱.app") }
        var installer: ApplicationInstaller {
            ApplicationInstaller(source: source, target: target) { url in
                guard FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Signed").path) else {
                    throw ToolboxError.installation(.invalidSignature)
                }
            }
        }

        init(_ installed: String? = nil) throws {
            // Foundation can strip /private from /private/var; use a link-free physical path for O_NOFOLLOW_ANY.
            let temporary = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
            defer { free(temporary) }
            root = URL(fileURLWithPath: String(cString: temporary)).appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try makeApp(source, version: "4.0.11")
            if let installed { try makeApp(target, version: installed) }
        }

        func makeApp(_ app: URL, version: String) throws {
            let contents = app.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": HelperIdentity.appIdentifier, "CFBundleVersion": version, "CFBundleShortVersionString": version]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            try version.write(to: contents.appendingPathComponent("Signed"), atomically: true, encoding: .utf8)
        }

        func version(_ app: URL) throws -> String {
            try String(contentsOf: app.appendingPathComponent("Contents/Signed"), encoding: .utf8)
        }

        func cleanup() { try? FileManager.default.removeItem(at: root) }
    }

    @Test(arguments: [nil, "4.0.9", "4.0.10", "4.0.11", "4.0.12", "4.0.101"] as [String?])
    func copyOrOpenAccordingToVersion(_ version: String?) async throws {
        let f = try Fixture(version)
        defer { f.cleanup() }
        let action = try f.installer.proposal()
        let useInstalled = ["4.0.11", "4.0.12", "4.0.101"].contains(version ?? "")
        #expect(action.action == (version == nil ? .install : useInstalled ? .openInstalled : .replace))
        #expect(action.installedVersion == version)
        let expected = useInstalled ? version : "4.0.11"
        try await f.installer.execute(action) { url in
            #expect(url.path == f.target.path)
            let installed = try f.version(url)
            #expect(installed == expected)
        }
        #expect(try f.version(f.source) == "4.0.11")
        #expect(try f.version(f.target) == expected)
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.target.deletingLastPathComponent().path).count == 1)
    }

    @Test(arguments: [nil, "4.0.10"] as [String?])
    func launchFailureRollsBack(_ version: String?) async throws {
        let f = try Fixture(version)
        defer { f.cleanup() }
        let plan = try f.installer.proposal()
        await #expect(throws: CancellationError.self) {
            try await f.installer.execute(plan) { _ in throw CancellationError() }
        }
        #expect(try f.installer.proposal() == plan)
    }

    @Test func destinationReplacedAfterConfirmation() async throws {
        let f = try Fixture("4.0.9")
        defer { f.cleanup() }
        let plan = try f.installer.proposal()
        try FileManager.default.moveItem(at: f.target, to: f.root.appendingPathComponent("moved.app"))
        try f.makeApp(f.target, version: "4.0.9")
        await #expect(throws: ApplicationInstaller.Failure.changed) {
            try await f.installer.execute(plan) { _ in Issue.record("Must not launch after destination substitution") }
        }
        #expect(try f.version(f.target) == "4.0.9")
    }

    @Test func targetAppearsAfterInspection() async throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let plan = try f.installer.proposal()
        try f.makeApp(f.target, version: "4.0.12")
        await #expect(throws: ApplicationInstaller.Failure.changed) {
            try await f.installer.execute(plan) { _ in Issue.record("Must not launch without confirmation") }
        }
        #expect(try f.version(f.target) == "4.0.12")
    }

    @Test func rejectsSymlinksAndUnsignedTargets() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        try FileManager.default.createSymbolicLink(at: f.target, withDestinationURL: f.source)
        #expect(throws: ApplicationInstaller.Failure.unsafeTarget) { try f.installer.proposal() }
        try FileManager.default.removeItem(at: f.target)
        try f.makeApp(f.target, version: "4.0.10")
        try FileManager.default.removeItem(at: f.target.appendingPathComponent("Contents/Signed"))
        #expect(throws: ApplicationInstaller.Failure.unsafeTarget) { try f.installer.proposal() }
    }

    @Test func stageValidationFailurePreservesOldApp() async throws {
        let f = try Fixture("4.0.10")
        defer { f.cleanup() }
        let badCopy = ApplicationInstaller(source: f.source, target: f.target) { url in
            if url.path != f.source.path, url.path != f.target.path {
                throw ToolboxError.installation(.invalidSignature)
            }
        }
        let plan = try badCopy.proposal()
        await #expect(throws: ToolboxError.installation(.invalidSignature)) {
            try await badCopy.execute(plan) { _ in Issue.record("Must not launch invalid staged app") }
        }
        #expect(try f.version(f.target) == "4.0.10")
    }

    @Test func missingOrUnsignedSourceIsNeverInstalled() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        try FileManager.default.removeItem(at: f.source.appendingPathComponent("Contents/Signed"))
        #expect(throws: ToolboxError.installation(.invalidSignature)) { try f.installer.proposal() }
        try FileManager.default.removeItem(at: f.source)
        #expect(throws: ApplicationInstaller.Failure.changed) { try f.installer.proposal() }
        #expect(!FileManager.default.fileExists(atPath: f.target.path))
    }

    @Test func signatureFailureAfterSwapRestoresPreviousVersion() async throws {
        let f = try Fixture("4.0.10")
        defer { f.cleanup() }
        let installer = ApplicationInstaller(source: f.source, target: f.target) { url in
            if url.path == f.target.path, try f.version(url) == "4.0.11" {
                throw ToolboxError.installation(.invalidSignature)
            }
        }
        let plan = try installer.proposal()
        await #expect(throws: ToolboxError.installation(.invalidSignature)) {
            try await installer.execute(plan) { _ in Issue.record("Never launch a copy that failed verification") }
        }
        #expect(try installer.proposal() == plan)
    }

    @Test func interveningChangeBlocksRollbackAndPreservesBackup() async throws {
        let f = try Fixture("4.0.10")
        defer { f.cleanup() }
        let plan = try f.installer.proposal()
        do {
            try await f.installer.execute(plan) { target in
                try FileManager.default.moveItem(at: target, to: f.root.appendingPathComponent("moved.app"))
                try f.makeApp(target, version: "4.0.12")
                throw CancellationError()
            }
            Issue.record("Expected a recoverable conflict")
        } catch ApplicationInstaller.Failure.unableToRestore(let saved) {
            #expect(try f.version(saved.appendingPathComponent(f.target.lastPathComponent)) == "4.0.10")
            #expect(try f.version(f.target) == "4.0.12")
        }
    }
}
