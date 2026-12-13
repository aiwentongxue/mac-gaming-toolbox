import Darwin
import Foundation
#if SWIFT_PACKAGE
import MacGameToolboxCore
#endif

enum DiagnosticFileLogger {
    private static let lock = NSLock()

    static var directoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/MacGameToolbox", isDirectory: true)
    }

    static var logURL: URL { directoryURL.appendingPathComponent("MacGameToolbox.log") }
    private static var eventURL: URL { directoryURL.appendingPathComponent("LastHelperEvent.log") }

    static var lastHelperEvent: String? { read(eventURL, limit: 32 * 1024) }
    static var recentLog: String? { read(logURL, limit: 512 * 1024) }

    static func write(_ message: String) { append(message, helperEvent: false) }
    static func recordHelperEvent(_ message: String) { append(message, helperEvent: true) }

    private static func append(_ message: String, helperEvent: Bool) {
        lock.lock()
        defer { lock.unlock() }
        do {
            try FileManager.default.createDirectory(
                at: directoryURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            let line = "\(ISO8601DateFormatter().string(from: Date())) \(DiagnosticPrivacy.redact(message))\n"
            let data = Data(line.utf8)
            if helperEvent {
                try data.write(to: eventURL, options: .atomic)
            }
            guard let handle = openLog(logURL, flags: O_WRONLY | O_APPEND | O_CREAT) else { return }
            defer { try? handle.close() }
            try handle.write(contentsOf: data)
        } catch {
            // Unified logging remains available if the file cannot be written.
        }
    }

    /// Limit exports without truncating the user's existing log. Drop a partial first line
    /// so that a cut-off field name cannot leave its unlabelled secret in the export.
    private static func read(_ url: URL, limit: UInt64) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openLog(url, flags: O_RDONLY) else { return nil }
        defer { try? handle.close() }
        do {
            let size = try handle.seekToEnd()
            try handle.seek(toOffset: size > limit ? size - limit : 0)
            guard var data = try handle.read(upToCount: Int(limit)) else { return nil }
            if size > limit {
                guard let newline = data.firstIndex(of: 0x0a) else { return "(oversized log entry omitted)" }
                data.removeSubrange(...newline)
            }
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return DiagnosticPrivacy.redact(text)
        } catch {
            return nil
        }
    }

    private static func openLog(_ url: URL, flags: Int32) -> FileHandle? {
        let descriptor = open(url.path, flags | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1, info.st_uid == geteuid() else {
            close(descriptor)
            return nil
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}
