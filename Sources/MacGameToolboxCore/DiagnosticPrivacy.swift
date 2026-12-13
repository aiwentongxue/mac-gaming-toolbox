import Foundation

/// Diagnostics may include errors from external tools and lines written by older app versions.
/// Keep administrative status and the path *within* a home directory useful for support.
public enum DiagnosticPrivacy {
    private static let rules: [(NSRegularExpression, String)] = [
        (#"([/\\]Users[/\\])[^/\\\r\n]+"#, "$1<user>"),
        (#"(%2fUsers%2f)(?:(?!%2f)[^\r\n])+"#, "$1<user>"),
        (#"((?:http|https)://)[^/\s]+@"#, "$1<redacted>@"),
        (#"((?:http|https)://[^\s?#]+)[?#][^\s]*"#, "$1?<redacted>"),
        (#"(?<![\w.%+-])[\w.%+-]+@[\w.-]+\.[a-z]{2,}"#, "<email>"),
        (#"\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b"#, "<uuid>"),
        (#"\b(?:Bearer|Basic)\h+\S+"#, "<credential>"),
        (#"\b(?:gh[pousr]_|github_pat_|sk-)[a-z0-9_-]{12,}"#, "<credential>"),
        (#"\beyJ[a-z0-9_-]+\.[a-z0-9_-]+\.[a-z0-9_-]+"#, "<credential>"),
        // Discard the rest of a sensitive line, including quoted/escaped values and cookie lists.
        (#"((?<![\p{L}\d])(?:[\w.-]{0,64}token|(?:set-)?cookie|authorization|(?:api|private)[_-]?key|password|passwd|secret|session(?:[_-]?id)?|user(?:[_-]?(?:name|id))?|account(?:[_-]?id)?|账号|帐号|用户名|密码)["']?\h*[:=：]\h*)[^\r\n]+"#, "$1<redacted>"),
        (#"(\b(?:setHostnames|HostnameBackup)\()[^\r\n]*"#, "$1<redacted>)"),
        (#"(\h--?[a-z][\w.-]*)(?:=|\h+)[^\r\n]+"#, "$1 <arguments omitted>")
    ].map { (try! NSRegularExpression(pattern: $0.0, options: .caseInsensitive), $0.1) }

    public static func redact(_ text: String) -> String {
        rules.reduce(text) { result, rule in
            rule.0.stringByReplacingMatches(
                in: result, range: NSRange(result.startIndex..., in: result), withTemplate: rule.1
            )
        }
    }

    /// Allowlist process categories. Even executable names can contain account or document names.
    public static func processSummary(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            let columns = line.split(maxSplits: 2, whereSeparator: \.isWhitespace)
            guard columns.count == 3, let pid = Int32(columns[0]), let parent = Int32(columns[1]) else { return nil }
            let name = columns[2].lowercased()
            let category: String
            if name.contains("wineserver") { category = "wineserver" }
            else if name.contains("wine") { category = "Wine" }
            else if name.contains("crossover") { category = "CrossOver" }
            else { return nil }
            return "\(pid) \(parent) \(category)"
        }
        return lines.isEmpty ? "(none)" : lines.joined(separator: "\n")
    }

    /// Never emit raw diskutil output, including on parse failure.
    public static func diskSummary(_ data: Data) throws -> String {
        let volumes = try DiskService.parseVolumes(data, excludingWholeDisk: nil)
        let lines = volumes.map { volume in
            let location: String
            switch volume.mountPoint {
            case nil, "": location = "no mount point reported"
            case "/": location = "root"
            case let path? where path.hasPrefix("/Volumes/"): location = "under /Volumes"
            default: location = "other mount point"
            }
            return "\(volume.id) [\(location)]"
        }
        return lines.isEmpty ? "(no named volumes reported)" : lines.joined(separator: "\n")
    }
}
