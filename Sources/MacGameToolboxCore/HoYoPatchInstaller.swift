import Darwin
import Foundation

private struct PatchLog {
    let url: URL

    init(_ directory: URL, _ operation: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("toolbox-\(operation)-\(UUID().uuidString).log")
        try Data("\(Date()) \(operation)\n".utf8).write(to: url, options: .withoutOverwriting)
    }

    func write(_ message: String) {
        guard let file = try? FileHandle(forWritingTo: url) else { return }
        defer { try? file.close() }
        _ = try? file.seekToEnd()
        try? file.write(contentsOf: Data((message + "\n").utf8))
    }
}

/// A private scratch directory stays locked for the entire transaction.
/// Only a pre-publication job with its original identity may be reaped.
final class HoYoInstallStage: Sendable {
    let folder: URL
    private let fd: Int32
    private let identity: Data
    private var marker: URL { folder.appendingPathComponent(".pending") }

    private static func token(_ info: stat, _ name: String) -> Data {
        Data("HoYoGames/1 \(name) \(info.st_uid):\(info.st_dev):\(info.st_ino):\(info.st_birthtimespec.tv_sec):\(info.st_birthtimespec.tv_nsec)".utf8)
    }

    private init?(locking folder: URL) {
        let fd = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard flock(fd, LOCK_EX | LOCK_NB) == 0, fstat(fd, &info) == 0,
              info.st_uid == geteuid(), info.st_mode & 0o777 == 0o700 else {
            close(fd)
            return nil
        }
        self.fd = fd
        self.folder = folder
        identity = Self.token(info, folder.lastPathComponent)
    }

    deinit { close(fd) }

    static func create(in root: URL) throws -> HoYoInstallStage {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        guard root.resolvingSymlinksInPath().path == root.path else { throw HoYoFailure.copying }
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard mkdir(folder.path, 0o700) == 0 else { throw HoYoFailure.copying }
        guard let job = HoYoInstallStage(locking: folder) else {
            rmdir(folder.path)
            throw HoYoFailure.copying
        }
        do {
            try job.identity.write(to: job.marker, options: .withoutOverwriting)
            return job
        } catch {
            try? job.remove()
            throw error
        }
    }

    private var stillOwned: Bool {
        var current = stat()
        return lstat(folder.path, &current) == 0 && current.st_mode & S_IFMT == S_IFDIR &&
            Self.token(current, folder.lastPathComponent) == identity
    }

    // After RENAME_SWAP, the staging directory can hold the user's previous
    // copy. Never automatically reap a job close to or past that boundary.
    func prepareToPublish() throws {
        guard stillOwned else { throw HoYoFailure.conflict }
        try FileManager.default.removeItem(at: marker)
    }

    func remove() throws {
        guard stillOwned else { throw HoYoFailure.conflict }
        try FileManager.default.removeItem(at: folder)
    }

    static func recover(in root: URL) {
        guard root.resolvingSymlinksInPath().path == root.path,
              let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return }
        for name in names where UUID(uuidString: name)?.uuidString == name {
            guard let job = HoYoInstallStage(locking: root.appendingPathComponent(name, isDirectory: true)) else { continue }
            var info = stat()
            guard lstat(job.marker.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_uid == geteuid(), info.st_size == job.identity.count,
                  (try? Data(contentsOf: job.marker)) == job.identity else { continue }
            try? job.remove()
        }
    }
}

extension HoYoPatchService {
    var workRoot: URL { scratch.appendingPathComponent("com.iven.macgametoolbox/HoYoGames") }
    private var userWorkRoot: URL { home.appendingPathComponent("Library/Caches/com.iven.macgametoolbox/HoYoGames") }

    public func recoverInterruptedInstalls() async {
        HoYoInstallStage.recover(in: workRoot)
        HoYoInstallStage.recover(in: userWorkRoot)
    }

    private func makeInstallStage(for parent: URL) throws -> HoYoInstallStage {
        var dest = stat(), temp = stat()
        guard stat(parent.path, &dest) == 0 else { throw HoYoFailure.copying }
        // Atomic rename requires the same device. Use the user's cache area
        // for home directories on a different disk from the system temp dir.
        for (base, root) in [(scratch, workRoot), (home, userWorkRoot)] {
            if stat(base.path, &temp) == 0, temp.st_dev == dest.st_dev {
                return try HoYoInstallStage.create(in: root)
            }
        }
        throw HoYoFailure.copying
    }

    private func stage(in parent: URL) throws -> URL {
        let folder = parent.appendingPathComponent(".HoYoGames-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return folder
    }

    public func install(_ edition: HoYoEdition, replacing previous: HoYoCopy?,
                        progress: @escaping @Sendable (HoYoStep) -> Void = { _ in }) async throws -> HoYoCopy {
        let log = try PatchLog(logs, "install-" + edition.rawValue)
        var failure = HoYoFailure.incompatible
        do {
            let original = source(edition), dest = target(edition), parent = dest.deletingLastPathComponent()
            log.write("original=\(original.path)\ndestination=\(dest.path)")
            guard geteuid() != 0, let version = build(original, edition),
                  compatible(original, edition, build: version), await signed(original, original: true),
                  let sourceID = identity(original, product: edition.product) else { throw HoYoFailure.incompatible }
            guard probesValid else { throw HoYoFailure.integrity }
            try await checkDestination(dest, edition, replacing: previous)
            try await checkIdle()
            failure = .copying
            if !exists(parent) { try fm.createDirectory(at: parent, withIntermediateDirectories: true) }
            guard parent.resolvingSymlinksInPath().path == parent.path else { throw HoYoFailure.conflict }
            await recoverInterruptedInstalls()
            let job = try makeInstallStage(for: parent)
            let stage = job.folder
            log.write("temporary job=\(stage.lastPathComponent)")
            var preserveStage = false
            defer {
                if !preserveStage {
                    do { try job.remove() }
                    catch { log.write("Temporary directory cleanup failed: \(stage.path) \(error)") }
                }
            }
            let copy = stage.appendingPathComponent(edition.name)
            try Task.checkCancellation()
            failure = .network
            progress(.fetching)
            let release = try await download.fetch(in: stage) { progress(.downloading($0)) }
            log.write("HSR v\(release.version) zip=\(release.sha256)")
            try Task.checkCancellation()
            failure = .integrity
            progress(.checking)
            let payload = try await release.verifiedPayload(in: stage)
            log.write("verified payload=\(payload.digest)")
            try Task.checkCancellation()
            failure = .copying
            progress(.copying)
            _ = try await runner.run("/bin/cp", arguments: ["-cR", original.path, copy.path])
            guard copy.resolvingSymlinksInPath().path == copy.path,
                  let stagedID = identity(copy, product: edition.product), stagedID != sourceID,
                  build(copy, edition) == version, compatible(copy, edition, build: version),
                  await signed(copy, original: true) else { throw HoYoFailure.copying }
            try Task.checkCancellation()
            failure = .media
            progress(.media)
            try await applyMedia(payload.file, to: copy, edition: edition)
            try fm.removeItem(at: payload.file)
            log.write("HSR media applied")
            try Task.checkCancellation()
            if edition == .combined {
                failure = .genshin
                progress(.genshin)
                log.write("Genshin MSync: verifying and patching staged ntdll.so")
                try await applyGenshin(to: copy, build: version)
                log.write("Genshin MSync \(GenshinMSyncPatch.version) verified")
            }
            try Task.checkCancellation()
            failure = .signing
            progress(.signing)
            _ = try await runner.run("/usr/bin/codesign", arguments: [
                "--force", "--deep", "--sign", "-", "--preserve-metadata=identifier,entitlements",
                "--timestamp=none", copy.path
            ])
            guard await signed(copy, original: false) else { throw HoYoFailure.signing }
            log.write("codesign --deep --strict PASS")
            try Task.checkCancellation()
            failure = .verifying
            progress(.verifying)
            try await verifyRuntime(copy, edition, log: log)
            guard let id = identity(copy, product: edition.product),
                  identity(original, product: edition.product) == sourceID, await signed(original, original: true) else {
                throw HoYoFailure.verifying
            }
            let record = HoYoReceipt(format: 1, edition: edition.rawValue, target: dest.path, build: version,
                                     identity: id, hsr: release.version, archive: release.sha256, payload: payload.digest,
                                     genshin: edition == .combined ? GenshinMSyncPatch.version : nil)
            failure = .publishing
            try fm.createDirectory(at: records, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let data = try JSONEncoder().encode(record)
            try await checkDestination(dest, edition, replacing: previous)
            try await checkIdle()
            try Task.checkCancellation()
            // Publish in one filesystem operation. On reinstall the previous bundle
            // remains intact at the private staging path until the receipt commits.
            try job.prepareToPublish()
            let flags = UInt32(previous == nil ? RENAME_EXCL : RENAME_SWAP)
            guard renamex_np(copy.path, dest.path, flags) == 0 else { throw HoYoFailure.publishing }
            do {
                guard identity(dest, product: edition.product) == id,
                      previous == nil || identity(copy, product: edition.product) == previous?.identity
                else { throw HoYoFailure.conflict }
                try data.write(to: receipt(edition), options: .atomic)
            } catch {
                if renamex_np(dest.path, copy.path, flags) != 0 {
                    preserveStage = true
                    log.write("Rollback failed, preserved \(stage.path)")
                }
                throw error
            }
            log.write("Committed \(dest.path), build=\(version)")
            return HoYoCopy(edition: edition, target: dest, version: release.version, genshinVersion: record.genshin,
                            build: version, identity: id)
        } catch {
            log.write("Stopped [\(failure)] \(error)")
            if Task.isCancelled { throw CancellationError() }
            throw error as? HoYoFailure ?? failure
        }
    }

    private func checkDestination(_ dest: URL, _ edition: HoYoEdition, replacing previous: HoYoCopy?) async throws {
        guard dest.path == target(edition).path else { throw HoYoFailure.conflict }
        if let previous {
            guard previous.edition == edition, previous.target.path == dest.path,
                  await managed(edition) == previous else { throw HoYoFailure.conflict }
        } else if exists(dest) { throw HoYoFailure.conflict }
    }

    private func applyMedia(_ payload: URL, to app: URL, edition: HoYoEdition) async throws {
        let library = app.appendingPathComponent("\(Self.runtime)/\(edition.library)")
        let wgs = app.appendingPathComponent(Self.wgs)
        guard library.resolvingSymlinksInPath().path == library.path,
              wgs.resolvingSymlinksInPath().path == wgs.path else { throw HoYoFailure.media }

        // Extract only the framework into an empty directory using bsdtar's
        // default traversal protections. No downloaded installer is executed.
        let unpack = try stage(in: payload.deletingLastPathComponent())
        let listing = try await runner.run("/usr/bin/tar", arguments: ["-tf", payload.path]).outputString
        let entries = listing.split(separator: "\n")
        guard !entries.isEmpty, entries.count < 20_000, entries.allSatisfy({
            $0.hasPrefix("GStreamer.framework/") && !$0.split(separator: "/").contains("..")
        }) else { throw HoYoFailure.release }
        _ = try await runner.run("/usr/bin/tar", arguments: ["-xf", payload.path, "-C", unpack.path,
                                                            "--no-same-owner", "GStreamer.framework"])
        let framework = unpack.appendingPathComponent("GStreamer.framework")
        try validateFramework(framework)
        let conflicts = ["libgst", "libglib", "libgobject", "libgio", "libgmodule", "libgthread", "libpcre2", "libintl", "libffi"]
        for item in try fm.contentsOfDirectory(at: library, includingPropertiesForKeys: nil) {
            let name = item.lastPathComponent
            if name == "gstreamer-1.0" || name == "GStreamer.framework" ||
                (name.hasSuffix(".dylib") && conflicts.contains(where: { name.hasPrefix($0) })) {
                try fm.removeItem(at: item)
            }
        }
        try fm.moveItem(at: framework, to: library.appendingPathComponent("GStreamer.framework"))
        try fm.createSymbolicLink(atPath: library.appendingPathComponent("gstreamer-1.0").path,
                                  withDestinationPath: Self.plugins)
        _ = try await runner.run("/usr/bin/install_name_tool", arguments: ["-add_rpath", edition.rpath, wgs.path])
    }

    func validateFramework(_ framework: URL) throws {
        guard framework.resolvingSymlinksInPath().path == framework.path,
              let files = fm.enumerator(at: framework, includingPropertiesForKeys: nil) else { throw HoYoFailure.media }
        for case let url as URL in files {
            var st = stat()
            guard lstat(url.path, &st) == 0 else { throw HoYoFailure.media }
            switch st.st_mode & S_IFMT {
            case S_IFDIR, S_IFREG: break
            case S_IFLNK:
                let link = try fm.destinationOfSymbolicLink(atPath: url.path)
                let resolved = url.deletingLastPathComponent().appendingPathComponent(link).standardizedFileURL
                guard !link.hasPrefix("/"), resolved.path.hasPrefix(framework.path + "/"),
                      resolved.resolvingSymlinksInPath().path.hasPrefix(framework.path + "/") else { throw HoYoFailure.media }
            default: throw HoYoFailure.media
            }
        }
    }

    // read(_:) may return a read-only file mapping on the startup volume.
    // Build a fresh buffer: mutating mapped Foundation.Data can raise SIGBUS.
    static func genshinDelta(_ original: Data, revision: GenshinMSyncPatch.Revision) throws -> Data {
        let stub = revision.stubOffset..<(revision.stubOffset + revision.stub.count)
        let call = revision.callOffset..<(revision.callOffset + revision.call.count)
        guard original.count >= max(stub.upperBound, call.upperBound) else { throw HoYoFailure.genshin }
        var bytes = [UInt8](original)
        bytes.replaceSubrange(stub, with: revision.stub)
        bytes.replaceSubrange(call, with: revision.call)
        return Data(bytes)
    }

    private func applyGenshin(to app: URL, build: String) async throws {
        let file = app.appendingPathComponent(GenshinMSyncPatch.library)
        guard let revision = GenshinMSyncPatch.revisions[build],
              file.resolvingSymlinksInPath().path == file.path, let original = read(file),
              HSRRelease.hash(original) == revision.original else { throw HoYoFailure.genshin }
        let data = try Self.genshinDelta(original, revision: revision)
        guard HSRRelease.hash(data) == revision.unsigned else { throw HoYoFailure.genshin }
        try data.write(to: file, options: .atomic)
        _ = try await runner.run("/usr/bin/codesign", arguments: [
            "--force", "--sign", "-", "--timestamp=none", "--identifier", "com.codeweavers.CrossOver.lib.ntdll_so", file.path
        ])
        guard digest(file) == revision.patched else { throw HoYoFailure.genshin }
    }

    private func verifyRuntime(_ app: URL, _ edition: HoYoEdition, log: PatchLog) async throws {
        guard probesValid, await mediaLayout(app, edition) else { throw HoYoFailure.media }
        let library = app.appendingPathComponent("\(Self.runtime)/\(edition.library)")
        let plugin = library.appendingPathComponent("gstreamer-1.0")
        let temp = try stage(in: fm.temporaryDirectory)
        defer { try? fm.removeItem(at: temp) }
        let environment = ["-i", "HOME=\(temp.path)", "PATH=/usr/bin:/bin:/usr/sbin:/sbin"]
        let load = try await runner.run("/usr/bin/env", arguments: environment + [
            tools.appendingPathComponent("dlopen-probe").path, app.appendingPathComponent(Self.wgs).path
        ])
        log.write(load.outputString)
        let result = try await runner.run("/usr/bin/env", arguments: environment + [
            "GST_REGISTRY_FORK=no", "DYLD_LIBRARY_PATH=\(library.path)/GStreamer.framework/Versions/Current/lib",
            "GST_REGISTRY=\(temp.path)/registry", "GST_PLUGIN_SYSTEM_PATH_1_0=\(plugin.path)",
            tools.appendingPathComponent("gst-probe").path, plugin.path
        ])
        log.write(result.outputString)
        guard result.outputString.contains("avdec_h264: PASS rank=2147483647") else { throw HoYoFailure.media }
        if edition == .combined {
            let module = app.appendingPathComponent(GenshinMSyncPatch.library)
            guard let build = build(app, edition), let revision = GenshinMSyncPatch.revisions[build],
                  digest(module) == revision.patched else { throw HoYoFailure.genshin }
            _ = try await runner.run("/usr/bin/codesign", arguments: ["--verify", "--strict", module.path])
            let wine = module.deletingLastPathComponent().appendingPathComponent("wine.app/Contents/MacOS/wine")
            let version = try await runner.run("/usr/bin/env", arguments: environment + [
                "WINEMSYNC=1", "WINEPREFIX=\(temp.path)/probe", wine.path, "--version"
            ]).outputString
            log.write("ntdll=\(revision.patched) WINEMSYNC=1 \(version)")
            guard version == revision.wine else { throw HoYoFailure.genshin }
        }
    }

    public func diagnose(_ edition: HoYoEdition) async throws {
        let log = try PatchLog(logs, "diagnose-" + edition.rawValue)
        let state = await inspect(edition)
        log.write("source=\(source(edition).path) build=\(state.sourceBuild ?? "-") compatible=\(state.compatible)")
        log.write("target=\(state.target.path) conflict=\(state.conflict) probes=\(probesValid)")
        guard let copy = state.copy else {
            if state.conflict {
                // A user may have changed DXMT or other components after signing.
                // Report mismatches without running any code from that copy.
                if state.target.resolvingSymlinksInPath().path == state.target.path,
                   let check = try? await runner.runCapturing("/usr/bin/codesign", arguments: [
                       "--verify", "--strict", "--deep", "--verbose=1", state.target.path
                   ]) {
                    log.write("signature status=\(check.exitCode) \(check.errorString.prefix(8192))")
                }
                throw HoYoFailure.conflict
            }
            return
        }
        log.write("signature=verified HSR=\(copy.version) build=\(copy.build) identity=\(copy.identity)")
        do { try await verifyRuntime(copy.target, edition, log: log) }
        catch {
            log.write("Runtime check failed: \(error)")
            throw error as? HoYoFailure ?? .verifying
        }
    }
}
