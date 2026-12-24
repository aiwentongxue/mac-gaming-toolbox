import CryptoKit
import Foundation

/// Only this provider makes network requests. Status, removal and diagnosis
/// work without a release archive, a network connection or an access token.
protocol HSRDownloading: Sendable {
    func fetch(in directory: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> HSRRelease
}

struct HSRRelease: Sendable {
    private struct Metadata: Decodable {
        let tag_name: String
        let draft, prerelease: Bool
        let assets: [Asset]
        struct Asset: Decodable {
            let name, browser_download_url: String
            let digest: String?
            let size: Int64
        }
    }

    static let repository = "aiwentongxue/HSR-Media-Patch"
    static let zip120 = "6935b56739f81ba9e3cca93dc3cc1a62782bd1f93c9a9ef76b8574d7e0a8116a"
    static let payload120 = "c5a82fd83829aed07460de37dd230a7fbd5e57d65c66d872d21fb2f9af278f7c"
    static let zip130 = "458d8091adcacaa56ac9931d4b95e1b04e05f07dcecb24a5f4291e930ea0fa35"
    static let payload130 = "ee628db494b78f280bb454aa1be4a3b1db05744d89cbaa0f8657ae472383135b"
    private static let known: [String: (archive: String, payload: String)] = [
        "1.2.0": (zip120, payload120), "1.3.0": (zip130, payload130)
    ]

    static func matches(version: String, archive: String, payload: String) -> Bool {
        guard let pin = known[version] else { return supported(version) }
        return archive == pin.archive && payload == pin.payload
    }

    let version, sha256: String
    let size: Int64
    let url: URL
    var folder: String { "HSR-Media-Patch-v\(version)" }

    static func supported(_ version: String) -> Bool {
        version.range(of: #"^[1-9][0-9]{0,3}\.[0-9]{1,5}\.[0-9]{1,5}\z"#, options: .regularExpression) != nil &&
        version.compare("1.2.0", options: .numeric) != .orderedAscending
    }

    init(metadata: Data) throws {
        guard let data = try? JSONDecoder().decode(Metadata.self, from: metadata),
              !data.draft, !data.prerelease, data.tag_name.first == "v" else { throw HoYoFailure.release }
        let v = String(data.tag_name.dropFirst())
        let name = "HSR-Media-Patch-v\(v).zip"
        let assets = data.assets.filter { $0.name == name }
        let expected = "https://github.com/\(Self.repository)/releases/download/v\(v)/\(name)"
        guard Self.supported(v), assets.count == 1, let asset = assets.first,
              asset.browser_download_url == expected, let url = URL(string: expected),
              (1...134_217_728).contains(asset.size), let digest = asset.digest,
              digest.range(of: #"^sha256:[0-9a-f]{64}\z"#, options: .regularExpression) != nil,
              Self.known[v].map({ digest == "sha256:" + $0.archive }) ?? true else { throw HoYoFailure.release }
        version = v
        size = asset.size
        sha256 = String(digest.dropFirst(7))
        self.url = url
    }

    // Read only two literal members. Never unpack the commands or tools in the ZIP.
    func verifiedPayload(in directory: URL) async throws -> (file: URL, digest: String) {
        let zip = directory.appendingPathComponent("release.zip")
        guard let data = try? Data(contentsOf: zip, options: .mappedIfSafe),
              data.count == size, Self.hash(data) == sha256 else { throw HoYoFailure.integrity }
        let member = "\(folder)/payload/GStreamer.framework.tar.xz"
        let runner = ProcessCommandRunner()
        let listing = try await runner.run("/usr/bin/unzip", arguments: ["-Z1", zip.path])
        let names = listing.outputString.split(separator: "\n").map(String.init)
        guard names.filter({ $0 == member }).count == 1,
              names.filter({ $0 == member + ".sha256" }).count == 1 else { throw HoYoFailure.release }
        let expected = try await runner.run("/usr/bin/unzip", arguments: ["-p", zip.path, member + ".sha256"]).outputString
        guard expected.range(of: #"^[0-9a-f]{64}\z"#, options: .regularExpression) != nil,
              Self.matches(version: version, archive: sha256, payload: expected) else { throw HoYoFailure.integrity }
        let payload = try await runner.run("/usr/bin/unzip", arguments: ["-p", zip.path, member]).standardOutput
        guard payload.count <= 134_217_728, Self.hash(payload) == expected else { throw HoYoFailure.integrity }
        let file = directory.appendingPathComponent("media.tar.xz")
        try payload.write(to: file, options: .withoutOverwriting)
        try FileManager.default.removeItem(at: zip)
        return (file, expected)
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

struct GitHubHSRDownload: HSRDownloading {
    func fetch(in directory: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> HSRRelease {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 600
        config.httpAdditionalHeaders = ["User-Agent": "MacGameToolbox-HoYoGames"]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let endpoint = URL(string: "https://api.github.com/repos/\(HSRRelease.repository)/releases/latest")!
        let (data, metadata) = try await session.data(from: endpoint, delegate: Transfer(limit: 2_097_152))
        guard (metadata as? HTTPURLResponse)?.statusCode == 200, metadata.url == endpoint,
              data.count <= 2_097_152 else { throw HoYoFailure.network }
        let release = try HSRRelease(metadata: data)
        try Task.checkCancellation()
        progress(0)
        // Use the session's download delegate. The async convenience method
        // consumes the download callbacks, including intermediate byte counts.
        let (stream, continuation) = AsyncThrowingStream<Void, Error>.makeStream()
        let delegate = Transfer(limit: release.size, progress: progress,
                                destination: directory.appendingPathComponent("release.zip"), result: continuation)
        let downloads = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { downloads.invalidateAndCancel() }
        let task = downloads.downloadTask(with: release.url)
        try await withTaskCancellationHandler {
            task.resume()
            for try await _ in stream {}
            try Task.checkCancellation()
        } onCancel: { task.cancel() }
        return release
    }

    private final class Transfer: NSObject, URLSessionDownloadDelegate {
        let limit: Int64
        let progress: @Sendable (Double) -> Void

        let destination: URL?
        let result: AsyncThrowingStream<Void, Error>.Continuation?

        init(limit: Int64, progress: @escaping @Sendable (Double) -> Void = { _ in },
             destination: URL? = nil, result: AsyncThrowingStream<Void, Error>.Continuation? = nil) {
            self.limit = limit
            self.progress = progress
            self.destination = destination
            self.result = result
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            let hosts = ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]
            guard let url = request.url, url.scheme == "https", url.port == nil, url.user == nil,
                  url.password == nil, hosts.contains(url.host ?? "") else { return completionHandler(nil) }
            completionHandler(request)
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                        totalBytesExpectedToWrite: Int64) {
            guard totalBytesWritten <= limit else { return downloadTask.cancel() }
            // Avoid flooding the main thread on fast connections.
            if totalBytesWritten * 100 / limit != (totalBytesWritten - bytesWritten) * 100 / limit {
                progress(Double(totalBytesWritten) / Double(limit))
            }
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {
            guard let destination else { return }
            do {
                guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw HoYoFailure.network }
                try FileManager.default.moveItem(at: location, to: destination)
            } catch { result?.finish(throwing: error) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error { result?.finish(throwing: error) }
            else { result?.finish() }
        }
    }
}
