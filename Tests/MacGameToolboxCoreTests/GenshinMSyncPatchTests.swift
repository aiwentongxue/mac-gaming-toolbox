import Foundation
import Testing
@testable import MacGameToolboxCore

private let patchArchive = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Sources/MacGameToolbox/GenshinMSyncPatch/\(GenshinMSyncPatch.package).zip")

private func makePatchFixture(in root: URL = FileManager.default.temporaryDirectory) throws -> URL {
    let directory = root.appendingPathComponent("原神 MSync Test \(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    return directory
}

@Test func patchRejectsInvalidArchiveOrForeignCopy() async throws {
    let fm = FileManager.default
    let root = try makePatchFixture()
    defer { try? fm.removeItem(at: root) }
    let target = root.appendingPathComponent(GenshinMSyncPatch.name)
    let fake = root.appendingPathComponent("fake.zip")
    try Data("wrong bytes".utf8).write(to: fake)
    let broken = GenshinMSyncPatch(archive: fake, home: root, applications: root)
    let snapshot = await broken.inspect()
    #expect(!snapshot.packageValid && !snapshot.canInstall)
    await #expect(throws: GenshinMSyncPatch.Failure.invalidPackage) { try await broken.run(.diagnose, expectedTarget: target) }
    let valid = GenshinMSyncPatch(archive: patchArchive, home: root, applications: root)
    try fm.createSymbolicLink(at: target, withDestinationURL: fake)
    let state = await valid.inspect()
    #expect(state.packageValid && !state.canInstall && !state.canRemove)
    #expect(state.copy == .conflict)
    await #expect(throws: GenshinMSyncPatch.Failure.conflict) { try await valid.run(.remove, expectedTarget: target) }
    await #expect(throws: GenshinMSyncPatch.Failure.conflict) { try await valid.verifiedCopy() }
    #expect(try fm.destinationOfSymbolicLink(atPath: target.path) == fake.path)
}

// Opt-in: use a disposable mounted volume so the real Trash operation never
// targets the user's Applications folder or existing patch installation.
@Test(.enabled(if: ProcessInfo.processInfo.environment["MGT_PATCH_TEST_VOLUME"] != nil))
func verifiedPatchIntegrationOnIsolatedVolume() async throws {
    let volume = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["MGT_PATCH_TEST_VOLUME"]))
    let root = try makePatchFixture(in: volume)
    let fm = FileManager.default
    defer { try? fm.removeItem(at: root) }
    let appDir = root.appendingPathComponent("Applications")
    try fm.createDirectory(at: appDir, withIntermediateDirectories: false)
    let app = appDir.appendingPathComponent("CrossOver Preview.app")
    try fm.copyItem(at: URL(fileURLWithPath: "/Applications/CrossOver Preview.app"), to: app)
    let service = GenshinMSyncPatch(archive: patchArchive, home: root, applications: appDir)
    let before = await service.inspect()
    try #require(before.canInstall && before.target.deletingLastPathComponent().path == appDir.resolvingSymlinksInPath().path)
    try await service.run(.install, expectedTarget: before.target)
    let ready = await service.inspect()
    #expect(ready.canRemove && !ready.canInstall)
    #expect(try await service.verifiedCopy().path == before.target.path)
    try await service.run(.diagnose, expectedTarget: before.target)
    #expect(try fm.contentsOfDirectory(atPath: service.logs.path).contains { $0.contains("-diagnose.") })
    try await service.run(.remove, expectedTarget: ready.target)
    let final = await service.inspect()
    #expect(final.canInstall && final.copy == .absent)
    #expect(fm.fileExists(atPath: app.path))
}
