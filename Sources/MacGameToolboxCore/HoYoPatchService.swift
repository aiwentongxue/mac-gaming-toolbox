import Darwin
import Foundation

public enum HoYoFailure: Error, Sendable {
    case network, release, integrity, conflict, incompatible, busy, copying, media, genshin, signing, verifying, publishing, trash
}

public enum HoYoStep: Sendable {
    case fetching, downloading(Double), checking, copying, media, genshin, signing, verifying
}

public enum HoYoEdition: String, CaseIterable, Sendable {
    case combined, stable, preview

    public var product: String { self == .stable ? "CrossOver" : "CrossOver Preview" }
    public var name: String { product + (self == .combined ? "-HoYoGames.app" : "-HSR-MediaFix.app") }
    var library: String { self == .stable ? "lib64" : "lib/x86_64" }
    var rpath: String { "@loader_path/../../../\(library)/GStreamer.framework/Versions/Current/lib" }
    var builds: [String] {
        switch self {
        case .stable: ["26.3.0.39832"]
        case .preview: ["27.0.0.41073", "27.0.0.41303"] + GenshinMSyncPatch.revisions.keys.sorted()
        case .combined: GenshinMSyncPatch.revisions.keys.sorted()
        }
    }
}

public struct HoYoCopy: Equatable, Sendable {
    public let edition: HoYoEdition
    public let target: URL
    public let version: String
    public let genshinVersion: String?
    public let build: String
    let identity: String
}

public struct HoYoInspection: Sendable {
    public let sourceBuild: String?
    public let compatible: Bool
    public let target: URL
    public let copy: HoYoCopy?
    public let conflict: Bool
    public var canInstall: Bool { compatible && !conflict }
}

public struct HoYoOldCopy: Hashable, Sendable {
    public let target: URL
    let identity: String
}

struct HoYoReceipt: Codable, Equatable {
    let format: Int
    let edition, target, build, identity: String
    let hsr, archive, payload: String
    let genshin: String?
}

public struct HoYoPatchService: Sendable {
    let resources, home, applications, scratch: URL
    let download: any HSRDownloading
    let runner = ProcessCommandRunner()
    var fm: FileManager { .default }
    static let runtime = "Contents/SharedSupport/CrossOver"
    static let wgs = runtime + "/lib/wine/x86_64-unix/winegstreamer.so"
    static let plugins = "GStreamer.framework/Versions/Current/lib/gstreamer-1.0"
    static let codeResources = "Contents/_CodeSignature/CodeResources"
    static let sourceModules = [
        "26.3.0.39832": "1a1b12a5860447a3e9aa73d29c6a0686a0526c193cc863fd7cfab0a9eaa1c0d3",
        "27.0.0.41073": "0780a9975f551f9c311d0173ba17584d0b36b36a5fd82b925aa1bec1687f33c9",
        "27.0.0.41303": "82430257c2f1dac3d83962380c1a74940f6cf155680755e04e249f5bc4e1fadb",
        "27.0.0.41428": "a51bcdfcd814c666d7f6b8d395fb7f461c17aded0a25c42f949f66e07daae879",
        "27.0.0.41531": "024271ab0dfbea3ea329350c720b16954dccfc897b000d3cd3ca360d11146f15"
    ]

    public init(resources: URL) {
        self.init(resources: resources, home: FileManager.default.homeDirectoryForCurrentUser,
                  applications: URL(fileURLWithPath: "/Applications"), download: GitHubHSRDownload(),
                  scratch: FileManager.default.temporaryDirectory)
    }

    init(resources: URL, home: URL, applications: URL, download: any HSRDownloading, scratch: URL? = nil) {
        self.scratch = (scratch ?? home).resolvingSymlinksInPath()
        self.resources = resources
        self.home = home.resolvingSymlinksInPath()
        self.applications = applications.resolvingSymlinksInPath()
        self.download = download
    }

    var userApps: URL { home.appendingPathComponent("Applications") }
    var records: URL { home.appendingPathComponent("Library/Application Support/MacGameToolbox/HoYoGames") }
    public var logs: URL { home.appendingPathComponent("Library/Logs/HSR-Media-Patch") }
    var tools: URL { resources.appendingPathComponent("HSRMediaPatch") }
    var genshin: GenshinMSyncPatch {
        GenshinMSyncPatch(archive: resources.appendingPathComponent(GenshinMSyncPatch.package + ".zip"),
                          home: home, applications: applications)
    }
    public var probesValid: Bool {
        digest(tools.appendingPathComponent("dlopen-probe")) == "22d0580d2273ca99ecac15a18aa36ecc50082250339d33ae390ac23c4c8f4da6" &&
        digest(tools.appendingPathComponent("gst-probe")) == "c53bfb10849ba077e0dbb1ab613b7c36ca3fa6232530f7bf6261ec91fb540b8b"
    }

    func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    func read(_ url: URL, limit: Int = 32_000_000) -> Data? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= limit else { return nil }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    func digest(_ file: URL) -> String? { read(file).map(HSRRelease.hash) }

    func source(_ edition: HoYoEdition) -> URL {
        let system = applications.appendingPathComponent(edition.product + ".app")
        let local = userApps.appendingPathComponent(edition.product + ".app")
        return !exists(system) && exists(local) ? local : system
    }

    func target(_ edition: HoYoEdition) -> URL {
        let system = applications.appendingPathComponent(edition.name, isDirectory: true)
        let local = userApps.appendingPathComponent(edition.name, isDirectory: true)
        if exists(system) { return system }
        if exists(local) || access(applications.path, W_OK) != 0 ||
            source(edition).deletingLastPathComponent().path == userApps.path { return local }
        return system
    }

    func receipt(_ edition: HoYoEdition) -> URL { records.appendingPathComponent(edition.rawValue + ".json") }

    func identity(_ app: URL, product: String) -> String? {
        var info = stat()
        guard lstat(app.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              app.resolvingSymlinksInPath().path == app.path,
              let main = digest(app.appendingPathComponent("Contents/MacOS/" + product)),
              let seal = digest(app.appendingPathComponent(Self.codeResources)) else { return nil }
        return "\(info.st_dev):\(info.st_ino):\(info.st_birthtimespec.tv_sec):\(main):\(seal)"
    }

    func build(_ app: URL, _ edition: HoYoEdition) -> String? {
        guard app.resolvingSymlinksInPath().path == app.path,
              let data = read(app.appendingPathComponent("Contents/Info.plist"), limit: 2_000_000),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == "com.codeweavers.CrossOver",
              info["CFBundleExecutable"] as? String == edition.product,
              edition != .combined || GenshinMSyncPatch.revision(for: info) != nil else { return nil }
        return info["CFBundleVersion"] as? String
    }

    func signed(_ app: URL, original: Bool) async -> Bool {
        var args = ["--verify", "--deep", "--strict"]
        if original {
            args.append(#"-R=anchor apple generic and identifier "com.codeweavers.CrossOver" and certificate leaf[subject.OU] = "9C6B7X7Z8E""#)
        }
        return (try? await runner.run("/usr/bin/codesign", arguments: args + [app.path])) != nil
    }

    func compatible(_ app: URL, _ edition: HoYoEdition, build: String) -> Bool {
        guard edition.builds.contains(build), let expected = Self.sourceModules[build],
              digest(app.appendingPathComponent(Self.wgs)) == expected,
              exists(app.appendingPathComponent("\(Self.runtime)/\(edition.library)/gstreamer-1.0")) else { return false }
        guard edition == .combined else { return true }
        guard let revision = GenshinMSyncPatch.revisions[build] else { return false }
        var arm64: Int32 = 0
        var length = MemoryLayout.size(ofValue: arm64)
        return sysctlbyname("hw.optional.arm64", &arm64, &length, nil, 0) == 0 && arm64 == 1 &&
            digest(app.appendingPathComponent(GenshinMSyncPatch.library)) == revision.original
    }

    // Historical HSR installers kept per-run manifests, often several per path.
    // Require a single matching signing window, build, runtime and companion files.
    // An ambiguous or stale manifest must never transfer ownership to another app.
    private func legacyVersion(_ app: URL, _ edition: HoYoEdition, build: String) -> String? {
        guard edition != .combined, app.deletingLastPathComponent().path == applications.path,
              let config = read(app.appendingPathComponent(Self.runtime + "/etc/CrossOver.conf")),
              let tag = String(decoding: config, as: UTF8.self).split(separator: "\n")
                .first(where: { $0.hasPrefix("\"BuildTag\"") })?.split(separator: "\"").last,
              let seal = try? app.appendingPathComponent(Self.codeResources).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
        let root = home.appendingPathComponent("Library/Application Support/HSR-Media-Patch/Backups")
        // Keep Foundation's /tmp and /private/tmp aliases consistent with
        // the configured home path while rejecting symlinked backup folders.
        let entries = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        let versions = [
            HSRRelease.payload130: "1.3.0",
            HSRRelease.payload120: "1.2.0",
            "7fb71105aad7a08415e952d222f88dc4ba4635bd1bf305711a96f09dea891f91": "1.1.0",
            "9528a5baf2e2cfc0e55862d5d65c3a7fb57889f72abcf8fd6057cdb3b44f8026": "1.0.0"
        ]
        let matches = entries.compactMap { id -> String? in
            let folder = root.appendingPathComponent(id, isDirectory: true)
            guard id.range(of: #"^[0-9]{8}-[0-9]{6}-[0-9]+-[0-9]+\z"#, options: .regularExpression) != nil,
                  folder.resolvingSymlinksInPath().path == folder.path,
                  let data = read(folder.appendingPathComponent("backup-manifest.json"), limit: 65_536),
                  let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  row["schema_version"] as? Int == 1, row["backup_id"] as? String == id,
                  row["mode"] as? String == "copy", row["product"] as? String == edition.rawValue,
                  row["source_app"] as? String == applications.appendingPathComponent(edition.product + ".app").path,
                  row["target_app"] as? String == app.path, row["product_version"] as? String == build,
                  row["build_tag"] as? String == String(tag), row["signature_result"] as? String == "verified",
                  row["added_rpath"] as? String == edition.rpath,
                  row["source_winegstreamer_sha256"] as? String == Self.sourceModules[build],
                  let created = row["created_at"] as? String, let date = ISO8601DateFormatter().date(from: created),
                  (-2...300).contains(date.timeIntervalSince(seal)), let sha = row["payload_sha256"] as? String else { return nil }
            for (file, value) in ["backup-id": id, "product": edition.rawValue, "mode": "copy", "target-app": app.path] {
                guard read(folder.appendingPathComponent(file + ".txt"), limit: 4096) == Data((value + "\n").utf8) else { return nil }
            }
            guard let version = versions[sha],
                  row["patch_version"] == nil || row["patch_version"] as? String == version else { return nil }
            return version
        }
        return matches.count == 1 ? matches[0] : nil
    }

    func mediaLayout(_ app: URL, _ edition: HoYoEdition) async -> Bool {
        let lib = app.appendingPathComponent("\(Self.runtime)/\(edition.library)")
        let plugins = lib.appendingPathComponent("gstreamer-1.0")
        let av = plugins.appendingPathComponent("libgstlibav.dylib")
        guard (try? fm.destinationOfSymbolicLink(atPath: plugins.path)) == Self.plugins,
              av.resolvingSymlinksInPath().path.hasPrefix(lib.path + "/GStreamer.framework/"),
              let data = read(av), data.count >= 77812,
              data[77807..<77812].elementsEqual([0xba, 0xff, 0xff, 0xff, 0x7f]),
              let output = try? await runner.run("/usr/bin/otool", arguments: ["-l", app.appendingPathComponent(Self.wgs).path]) else { return false }
        return output.outputString.contains("path \(edition.rpath) (offset ")
    }

    func managed(_ edition: HoYoEdition) async -> HoYoCopy? {
        let app = target(edition)
        guard let version = build(app, edition), edition.builds.contains(version),
              let id = identity(app, product: edition.product) else { return nil }
        let file = receipt(edition)
        let hsr: String
        var genshinVersion: String?
        if exists(file) {
            guard let data = read(file, limit: 8192),
                  let row = try? JSONDecoder().decode(HoYoReceipt.self, from: data),
                  row.format == 1, row.edition == edition.rawValue, row.target == app.path,
                  row.identity == id, row.build == version, HSRRelease.supported(row.hsr),
                  HSRRelease.matches(version: row.hsr, archive: row.archive, payload: row.payload)
            else { return nil }
            if edition == .combined {
                // 4.0.12 only produced v1.0.0 receipts for the December 11 build.
                guard row.genshin == GenshinMSyncPatch.version ||
                        (row.genshin == "1.0.0" && version == "27.0.0.41428") else { return nil }
                genshinVersion = row.genshin
            } else if row.genshin != nil { return nil }
            hsr = row.hsr
        } else {
            guard let old = legacyVersion(app, edition, build: version) else { return nil }
            hsr = old
        }
        if edition == .combined {
            guard let revision = GenshinMSyncPatch.revisions[version],
                  digest(app.appendingPathComponent(GenshinMSyncPatch.library)) == revision.patched else { return nil }
        }
        guard await mediaLayout(app, edition), await signed(app, original: false),
              identity(app, product: edition.product) == id else { return nil }
        return HoYoCopy(edition: edition, target: app, version: hsr, genshinVersion: genshinVersion, build: version, identity: id)
    }

    public func inspect(_ edition: HoYoEdition) async -> HoYoInspection {
        let app = source(edition), dest = target(edition), version = build(app, edition)
        async let copy = managed(edition)
        let allowed = compatible(app, edition, build: version ?? "") ? await signed(app, original: true) : false
        let installed = await copy
        return HoYoInspection(sourceBuild: version, compatible: allowed, target: dest,
                              copy: installed, conflict: exists(dest) && installed == nil)
    }

    public func verifiedURL(_ copy: HoYoCopy) async throws -> URL {
        guard await managed(copy.edition) == copy else { throw HoYoFailure.conflict }
        return copy.target
    }

    func checkIdle() async throws {
        let lines = try await runner.run("/bin/ps", arguments: ["-ax", "-o", "comm="]).outputString
        let paths = HoYoEdition.allCases.flatMap { [source($0).path, target($0).path] }
        guard !lines.split(separator: "\n").contains(where: { command in
            paths.contains { command.hasPrefix($0 + "/Contents/") } ||
            command.contains("/CrossOver") && command.contains(".app/Contents/MacOS/CrossOver") ||
            command.contains("/wineserver-x86") || command.contains("/wineserver-arm64")
        }) else { throw HoYoFailure.busy }
    }

    public func remove(_ copy: HoYoCopy) async throws {
        let url = try await verifiedURL(copy)
        try await checkIdle()
        guard identity(url, product: copy.edition.product) == copy.identity else { throw HoYoFailure.conflict }
        do { try fm.trashItem(at: url, resultingItemURL: nil) }
        catch { throw HoYoFailure.trash }
        try? fm.removeItem(at: receipt(copy.edition))
    }

    public func oldCopies(for combined: HoYoCopy) async -> [HoYoOldCopy] {
        guard combined.edition == .combined, await managed(.combined) == combined else { return [] }
        var results: [HoYoOldCopy] = []
        if let app = try? await genshin.verifiedCopy(), let id = identity(app, product: combined.edition.product) {
            results.append(HoYoOldCopy(target: app, identity: id))
        }
        if let hsr = await managed(.preview) {
            results.append(HoYoOldCopy(target: hsr.target, identity: hsr.identity))
        }
        return results
    }

    public func clean(_ selected: Set<HoYoOldCopy>, keeping combined: HoYoCopy) async throws {
        guard !selected.isEmpty else { return }
        let verified = await oldCopies(for: combined)
        guard selected.isSubset(of: Set(verified)) else { throw HoYoFailure.conflict }
        try await checkIdle()
        for copy in verified where selected.contains(copy) {
            guard identity(combined.target, product: combined.edition.product) == combined.identity,
                  identity(copy.target, product: combined.edition.product) == copy.identity else { throw HoYoFailure.conflict }
            if copy.target.lastPathComponent == GenshinMSyncPatch.name {
                do { try await genshin.run(.remove, expectedTarget: copy.target) }
                catch { throw HoYoFailure.trash }
            } else if let hsr = await managed(.preview), hsr.target == copy.target, hsr.identity == copy.identity {
                try await remove(hsr)
            } else { throw HoYoFailure.conflict }
        }
    }
}
