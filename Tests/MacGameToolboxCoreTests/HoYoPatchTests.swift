import Foundation
import Testing
@testable import MacGameToolboxCore

private struct OfflineProvider: HSRDownloading {
    func fetch(in directory: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> HSRRelease {
        throw URLError(.notConnectedToInternet)
    }
}

private struct DownloadFixture: HSRDownloading {
    let directory: URL
    var corrupt = false
    func fetch(in stage: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> HSRRelease {
        let metadata = try Data(contentsOf: directory.appendingPathComponent("latest.json"))
        let file = stage.appendingPathComponent("release.zip")
        if corrupt { try Data("wrong".utf8).write(to: file) }
        else { try FileManager.default.copyItem(at: directory.appendingPathComponent("fixture.zip"), to: file) }
        return try HSRRelease(metadata: metadata)
    }
}

private func metadata(tag: String = "v1.2.0", host: String = "github.com", digest: String = HSRRelease.zip120,
                      draft: Bool = false, prerelease: Bool = false) -> Data {
    let name = "HSR-Media-Patch-\(tag).zip"
    let url = "https://\(host)/aiwentongxue/HSR-Media-Patch/releases/download/\(tag)/\(name)"
    return Data("""
        {"tag_name":"\(tag)","draft":\(draft),"prerelease":\(prerelease),"assets":[
        {"name":"\(name)","browser_download_url":"\(url)","size":35902652,"digest":"sha256:\(digest)"}]}
        """.utf8)
}

@Test func releaseRequiresOfficialStableAssetAndDigest() throws {
    #expect(try HSRRelease(metadata: metadata()).version == "1.2.0")
    #expect(try HSRRelease(metadata: metadata(tag: "v1.10.0")).version == "1.10.0")
    for bytes in [metadata(draft: true), metadata(prerelease: true), metadata(host: "github.com.example.net"),
                  metadata(tag: "v1.1.0"), metadata(tag: "v2.0.0-beta"), metadata(digest: "bad"),
                  metadata(digest: String(repeating: "9", count: 64)), metadata(tag: "v../../2.0.0")] {
        #expect(throws: HoYoFailure.release) { try HSRRelease(metadata: bytes) }
    }
}

@Test func offlineStatusAndFrameworkBoundaries() async throws {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let fm = FileManager.default
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    let service = HoYoPatchService(resources: root, home: root, applications: root, download: OfflineProvider())
    #expect(await service.inspect(.combined).copy == nil)
    try await service.diagnose(.preview)
    let link = service.target(.combined)
    try fm.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("absent"))
    #expect(await service.inspect(.combined).conflict)
    let framework = root.appendingPathComponent("GStreamer.framework")
    try fm.createDirectory(at: framework, withIntermediateDirectories: false)
    try fm.createSymbolicLink(atPath: framework.appendingPathComponent("bad").path, withDestinationPath: "../outside")
    #expect(throws: HoYoFailure.media) { try service.validateFramework(framework) }
    #expect(try fm.contentsOfDirectory(atPath: service.logs.path).count == 1)
}

private let env = ProcessInfo.processInfo.environment

// Opt in with an empty, disposable mounted APFS test volume. All app and
// receipt writes (including moves to its Trash) are limited to that volume.
@Test(.enabled(if: env["MGT_HOYO_TEST_VOLUME"] != nil))
func hoYoRealVolume() async throws {
    let volume = URL(fileURLWithPath: try #require(env["MGT_HOYO_TEST_VOLUME"]))
    let fm = FileManager.default
    try #require(try volume.resourceValues(forKeys: [.isVolumeKey]).isVolume == true && volume.path != "/")
    let root = volume.resolvingSymlinksInPath().appendingPathComponent("合并安装 \(UUID().uuidString)")
    let apps = root.appendingPathComponent("Applications")
    let resources = root.appendingPathComponent("Resources")
    let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources/MacGameToolbox")
    try fm.createDirectory(at: apps, withIntermediateDirectories: true)
    try fm.createDirectory(at: resources, withIntermediateDirectories: false)
    defer {
        let logs = root.appendingPathComponent("Library/Logs/HSR-Media-Patch")
        for log in (try? fm.contentsOfDirectory(at: logs, includingPropertiesForKeys: nil)) ?? [] {
            print((try? String(contentsOf: log, encoding: .utf8)) ?? "")
        }
        try? fm.removeItem(at: root)
    }
    let zip = GenshinMSyncPatch.package + ".zip"
    try fm.copyItem(at: project.appendingPathComponent("GenshinMSyncPatch/" + zip), to: resources.appendingPathComponent(zip))
    try fm.copyItem(at: project.appendingPathComponent("HSRMediaPatch"), to: resources.appendingPathComponent("HSRMediaPatch"))
    let original = apps.appendingPathComponent("CrossOver Preview.app")
    try fm.copyItem(at: URL(fileURLWithPath: "/Applications/CrossOver Preview.app"), to: original)
    let bottle = root.appendingPathComponent("Library/Application Support/CrossOver/Bottles/HSR-CN/cxbottle.conf")
    try fm.createDirectory(at: bottle.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("untouched".utf8).write(to: bottle)
    func service(_ provider: any HSRDownloading) -> HoYoPatchService {
        HoYoPatchService(resources: resources, home: root, applications: apps, download: provider)
    }
    let offline = service(OfflineProvider())
    let before = try #require(offline.identity(original, product: "CrossOver Preview"))
    let state = await offline.inspect(.combined)
    try #require(state.canInstall)
    let fixture = env["MGT_HOYO_FIXTURES"].map { DownloadFixture(directory: URL(fileURLWithPath: $0)) }
    if let fixture {
        var bad = fixture
        bad.corrupt = true
        let invalid = service(bad)
        await #expect(throws: HoYoFailure.integrity) { try await invalid.install(.combined, replacing: nil) }
        #expect(!offline.exists(state.target))
        #expect(try fm.contentsOfDirectory(atPath: apps.path).allSatisfy { !$0.hasPrefix(".HoYoGames-") })
    }
    let installer = service(fixture.map { $0 as any HSRDownloading } ?? GitHubHSRDownload())
    let combined = try await installer.install(.combined, replacing: nil) { step in print("step \(step)") }
    let fresh = await offline.managed(.combined)
    if fresh != combined {
        print("receipt mismatch", fresh as Any, combined, offline.identity(combined.target, product: "CrossOver Preview") as Any,
              offline.build(combined.target, .combined) as Any, await offline.mediaLayout(combined.target, .combined),
              await offline.signed(combined.target, original: false))
    }
    try #require(fresh == combined)
    try #require(try await offline.verifiedURL(combined).path == state.target.path)
    try await offline.diagnose(.combined)
    await #expect(throws: HoYoFailure.network) { try await offline.install(.combined, replacing: combined) }
    #expect(await offline.managed(.combined) == combined)
    if var corrupt = fixture {
        corrupt.corrupt = true
        let invalid = service(corrupt)
        await #expect(throws: HoYoFailure.integrity) { try await invalid.install(.combined, replacing: combined) }
        let appDir = installer.workRoot
        // Break only the second patch in the private copy after HSR is ready.
        await #expect(throws: HoYoFailure.genshin) {
            try await installer.install(.combined, replacing: combined) { step in
                guard case .genshin = step else { return }
                let stages = (try? FileManager.default.contentsOfDirectory(at: appDir, includingPropertiesForKeys: nil)) ?? []
                for folder in stages where UUID(uuidString: folder.lastPathComponent) != nil {
                    let file = folder.appendingPathComponent(HoYoEdition.combined.name + "/" + GenshinMSyncPatch.library)
                    try? Data("broken".utf8).write(to: file, options: .atomic)
                }
            }
        }
        #expect(await offline.managed(.combined) == combined)
        let cancelled = Task {
            try await installer.install(.combined, replacing: combined) { step in
                if case .checking = step { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(await offline.managed(.combined) == combined)
        let replacement = try await installer.install(.combined, replacing: combined)
        #expect(replacement.identity != combined.identity)
        await #expect(throws: HoYoFailure.conflict) { try await offline.remove(combined) }
        let gs = offline.genshin
        let target = await gs.inspect().target
        try await gs.run(.install, expectedTarget: target)
        let hsr = try await installer.install(.preview, replacing: nil)
        let record = offline.receipt(.preview)
        let savedReceipt = try Data(contentsOf: record)
        try Data("bad record".utf8).write(to: record)
        #expect(await offline.inspect(.preview).conflict)
        #expect(await offline.oldCopies(for: replacement).count == 1)
        try savedReceipt.write(to: record)
        try await offline.diagnose(.preview)
        let old = await offline.oldCopies(for: replacement)
        try #require(old.count == 2)
        try await offline.clean([], keeping: replacement)
        #expect(await offline.oldCopies(for: replacement) == old)
        let saved = apps.appendingPathComponent("keep.app")
        try fm.moveItem(at: hsr.target, to: saved)
        try fm.createSymbolicLink(at: hsr.target, withDestinationURL: original)
        await #expect(throws: HoYoFailure.conflict) { try await offline.clean(Set(old), keeping: replacement) }
        #expect(try await gs.verifiedCopy().path == target.path)
        try fm.removeItem(at: hsr.target)
        try fm.moveItem(at: saved, to: hsr.target)
        try await offline.clean([old[0]], keeping: replacement)
        #expect(!offline.exists(target))
        #expect(await offline.managed(.preview) == hsr)
        try await gs.run(.install, expectedTarget: target)
        let both = await offline.oldCopies(for: replacement)
        try #require(both.count == 2)
        try await offline.clean(Set(both), keeping: replacement)
        #expect(!offline.exists(target) && !offline.exists(hsr.target))
        #expect(await offline.managed(.combined) == replacement)
        try await offline.remove(replacement)
        try fm.copyItem(at: URL(fileURLWithPath: "/Applications/CrossOver.app"), to: apps.appendingPathComponent("CrossOver.app"))
        let stable = try await installer.install(.stable, replacing: nil)
        try await offline.diagnose(.stable)
        try await offline.remove(stable)
    } else {
        try await offline.remove(combined)
    }
    #expect(!offline.exists(state.target))
    #expect(try fm.contentsOfDirectory(atPath: installer.workRoot.path).isEmpty)
    #expect(offline.identity(original, product: "CrossOver Preview") == before)
    #expect(try Data(contentsOf: bottle) == Data("untouched".utf8))
    #expect(try fm.contentsOfDirectory(atPath: apps.path).allSatisfy { !$0.hasPrefix(".HoYoGames-") })
}

// Optional regression with a signed HSR 1.2.0 Preview copy on a disposable
// volume. Simulate pre-Toolbox manifests in an isolated home, never in the
// supplied app or the user's real backup directory.
@Test(.enabled(if: env["MGT_LEGACY_HSR_APP"] != nil))
func oldHSRManifestRequiresOneMatchingRecord() async throws {
    let source = URL(fileURLWithPath: try #require(env["MGT_LEGACY_HSR_APP"]))
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("HoYoLegacy-\(UUID().uuidString)").resolvingSymlinksInPath()
    let apps = root.appendingPathComponent("Applications")
    try fm.createDirectory(at: apps, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let service = HoYoPatchService(resources: root, home: root, applications: apps, download: OfflineProvider())
    let target = service.target(.preview)
    try fm.copyItem(at: source, to: target)
    let seal = target.appendingPathComponent(HoYoPatchService.codeResources)
    let date = try #require(try seal.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
    let dir = service.home.appendingPathComponent("Library/Application Support/HSR-Media-Patch/Backups")
    func manifest(_ id: String, offset: Double) throws {
        let folder = dir.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = service.source(.preview).path
        let record: [String: Any] = [
            "schema_version": 1, "product": "preview", "mode": "copy", "product_version": "27.0.0.41428",
            "backup_id": id, "target_app": target.path, "source_app": path,
            "source_winegstreamer_sha256": try #require(HoYoPatchService.sourceModules["27.0.0.41428"]),
            "build_tag": "cxpreview-20261211-rc1", "signature_result": "verified",
            "added_rpath": HoYoEdition.preview.rpath, "payload_sha256": HSRRelease.payload120,
            "created_at": ISO8601DateFormatter().string(from: date.addingTimeInterval(offset))
        ]
        try JSONSerialization.data(withJSONObject: record).write(to: folder.appendingPathComponent("backup-manifest.json"))
        for (key, value) in ["backup-id": id, "source-app": path, "target-app": target.path, "mode": "copy", "product": "preview"] {
            try Data((value + "\n").utf8).write(to: folder.appendingPathComponent(key + ".txt"))
        }
    }
    try manifest("20261219-235200-1234-900", offset: -80_000)
    #expect(await service.managed(.preview) == nil)
    try manifest("20261220-235200-1234-901", offset: 10)
    #expect(await service.managed(.preview)?.version == "1.2.0")
    try manifest("20261220-235200-1234-902", offset: 12)
    #expect(await service.managed(.preview) == nil)
    #expect(service.exists(target))
}

@Test func mappedNTDLLUsesIndependentWritableStorage() throws {
    let fm = FileManager.default
    let file = fm.temporaryDirectory.appendingPathComponent("ntdll-\(UUID().uuidString).so")
    defer { try? fm.removeItem(at: file) }
    let pristine = Data(repeating: 0x91, count: 583536)
    try pristine.write(to: file, options: .withoutOverwriting)
    let mapped = try Data(contentsOf: file, options: .alwaysMapped)
    let result = try HoYoPatchService.genshinDelta(mapped)
    #expect(result.count == pristine.count)
    #expect(mapped == pristine)
    #expect(try Data(contentsOf: file) == pristine)
    #expect(result.prefix(240100) == pristine.prefix(240100))
    #expect(result[240112..<278668] == pristine[240112..<278668])
    #expect(result.suffix(from: 278672) == pristine.suffix(from: 278672))
    #expect(result[240100..<240112].elementsEqual([0x28,0xbe,0x20,0x18,0xa8,0xda,0x0e,0x34,0xc0,0x03,0x5f,0xd6]))
    #expect(result[278668..<278672].elementsEqual([0x56,0xda,0xff,0x97]))
    #expect(throws: HoYoFailure.genshin) { try HoYoPatchService.genshinDelta(Data(count: 278671)) }
}

@Test func interruptedInstallRecoveryRespectsOwnershipAndLocks() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let apps = root.appendingPathComponent("Applications")
    try fm.createDirectory(at: apps, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let service = HoYoPatchService(resources: root, home: root, applications: apps, download: OfflineProvider())
    let folder = service.workRoot
    let unrelated = apps.appendingPathComponent(".HoYoGames-\(UUID().uuidString)")
    try fm.createDirectory(at: unrelated, withIntermediateDirectories: false)
    func abandoned(publishing: Bool) throws -> URL {
        let stage = try HoYoInstallStage.create(in: folder)
        try Data("partial".utf8).write(to: stage.folder.appendingPathComponent("release.zip"))
        if publishing { try stage.prepareToPublish() }
        return stage.folder
    }
    let interrupted = try abandoned(publishing: false)
    let protected = try abandoned(publishing: true)
    let active = try HoYoInstallStage.create(in: folder)
    let impostor = folder.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: impostor, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    try fm.copyItem(at: interrupted.appendingPathComponent(".pending"), to: impostor.appendingPathComponent(".pending"))
    let link = folder.appendingPathComponent(UUID().uuidString)
    try fm.createSymbolicLink(at: link, withDestinationURL: unrelated)
    await service.recoverInterruptedInstalls()
    #expect(!service.exists(interrupted))
    for safe in [active.folder, protected, unrelated, impostor, link] { #expect(service.exists(safe)) }
    try active.remove()
}

// The startup disk can map this library read-only even when an external
// disposable volume returns ordinary heap storage. Exercise both paths.
@Test(.enabled(if: env["MGT_HOYO_STARTUP_TEST"] == "1"))
func combinedStartupDiskReleaseInstall() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("HoYo Startup \(UUID().uuidString)")
    let apps = root.appendingPathComponent("Applications")
    let resources = root.appendingPathComponent("Resources")
    try fm.createDirectory(at: apps, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: resources, withIntermediateDirectories: false)
    let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources/MacGameToolbox")
    try fm.copyItem(at: project.appendingPathComponent("HSRMediaPatch"), to: resources.appendingPathComponent("HSRMediaPatch"))
    let source = apps.appendingPathComponent("CrossOver Preview.app")
    _ = try await ProcessCommandRunner().run("/bin/cp", arguments: ["-cR", "/Applications/CrossOver Preview.app", source.path])
    let fixture = env["MGT_HOYO_FIXTURES"].map { DownloadFixture(directory: URL(fileURLWithPath: $0)) }
    let service = HoYoPatchService(resources: resources, home: root, applications: apps,
                                   download: fixture.map { $0 as any HSRDownloading } ?? GitHubHSRDownload(),
                                   scratch: root.appendingPathComponent("Temporary"))
    try fm.createDirectory(at: service.scratch, withIntermediateDirectories: false)
    let original = source.appendingPathComponent(GenshinMSyncPatch.library)
    let mapped = try Data(contentsOf: original, options: .alwaysMapped)
    try #require(HSRRelease.hash(mapped) == GenshinMSyncPatch.original)
    let delta = try HoYoPatchService.genshinDelta(mapped)
    #expect(HSRRelease.hash(delta) == "61d970aab85fbcb35f2b54d6f802ac3ea1503ea8417b52a09898e7433de8238e")
    do {
        let first = try await service.install(.combined, replacing: nil) { step in
            if case .downloading = step { return }
            print("Startup install", step)
        }
        #expect(try await service.verifiedURL(first).path == first.target.path)
        #expect(service.digest(first.target.appendingPathComponent(GenshinMSyncPatch.library)) == GenshinMSyncPatch.patched)
        try await service.diagnose(.combined)
        if fixture != nil {
            let second = try await service.install(.combined, replacing: first)
            #expect(second.identity != first.identity)
            #expect(await service.managed(.combined) == second)
        }
        #expect(service.digest(original) == GenshinMSyncPatch.original)
        #expect(HSRRelease.hash(mapped) == GenshinMSyncPatch.original)
        #expect(try fm.contentsOfDirectory(atPath: service.workRoot.path).isEmpty)
        #expect(try fm.contentsOfDirectory(atPath: apps.path).sorted() == ["CrossOver Preview-HoYoGames.app", "CrossOver Preview.app"])
    } catch {
        print("Startup install error", error)
        for item in (try? fm.contentsOfDirectory(at: service.logs, includingPropertiesForKeys: nil)) ?? [] {
            print((try? String(contentsOf: item, encoding: .utf8)) ?? "")
        }
        throw error
    }
}
