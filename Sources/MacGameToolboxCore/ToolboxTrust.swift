import Darwin
import Foundation
import Security

/// Both sides pin the product and signing team. A matching bundle ID alone is insufficient.
public enum ToolboxTrust {
    private static let team = "HP5WBFL9G3"

    public static var installerPolicy: String {
        "identifier \"\(HelperIdentity.helperIdentifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }

    public static func validateInstalledApp() throws -> String {
        let url = URL(fileURLWithPath: HelperIdentity.expectedAppPath)
        guard url.resolvingSymlinksInPath().path == url.path else { throw ToolboxError.installation(.unsafePath) }
        return try validateApp(at: url)
    }

    public static func validateApp(at url: URL) throws -> String {
        let root = url.standardizedFileURL
        let info = root.appendingPathComponent("Contents/Info.plist")
        let executable = root.appendingPathComponent("Contents/MacOS/Mac 游戏工具箱")
        let helper = root.appendingPathComponent(HelperIdentity.embeddedRelativePath)
        let fm = FileManager.default
        guard root.pathExtension == "app", fm.isExecutableFile(atPath: executable.path),
              let data = try? Data(contentsOf: info),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["CFBundleIdentifier"] as? String == HelperIdentity.appIdentifier,
              plist["CFBundleExecutable"] as? String == executable.lastPathComponent else {
            throw ToolboxError.installation(.incompleteBundle)
        }
        guard fm.fileExists(atPath: helper.path) else { throw ToolboxError.installation(.missingHelper) }
        guard fm.isExecutableFile(atPath: helper.path) else { throw ToolboxError.installation(.notExecutable) }
        for file in [executable, info, helper] {
            var metadata = stat()
            guard lstat(file.path, &metadata) == 0, (metadata.st_mode & S_IFMT) == S_IFREG,
                  file.resolvingSymlinksInPath().path == file.path else {
                throw ToolboxError.installation(.unsafePath)
            }
        }
        _ = try validateHelper(at: helper)
        return try check(root, identifier: HelperIdentity.appIdentifier, nested: true)
    }

    public static func validateHelper(at url: URL) throws -> String {
        try check(url, identifier: HelperIdentity.helperIdentifier, nested: false)
    }

    public static func validateCurrentHelper(at url: URL) throws {
        let dr = try validateHelper(at: url)
        try validateRunning(at: url, requirement: dr)
    }

    public static func validateCurrentApp() throws {
        guard Bundle.main.bundleURL.standardizedFileURL.path == HelperIdentity.expectedAppPath else {
            throw ToolboxError.installation(.wrongLocation)
        }
        let dr = try validateInstalledApp()
        try validateRunning(at: URL(fileURLWithPath: HelperIdentity.expectedAppPath), requirement: dr)
    }

    private static func validateRunning(at url: URL, requirement: String) throws {
        var code: SecCode?
        var ref: SecStaticCode?
        var path: CFURL?
        var disk: SecStaticCode?
        var allowedPaths = [url.standardizedFileURL.path]
        if url.pathExtension == "app" {
            allowedPaths.append(url.appendingPathComponent("Contents/MacOS/Mac 游戏工具箱").standardizedFileURL.path)
        }
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &ref) == errSecSuccess, let ref,
              SecCodeCopyPath(ref, [], &path) == errSecSuccess, let path,
              allowedPaths.contains((path as URL).standardizedFileURL.path),
              SecCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), try makeRequirement(requirement)) == errSecSuccess,
              SecStaticCodeCreateWithPath(url as CFURL, [], &disk) == errSecSuccess, let disk,
              let liveHash = signingInfo(ref)?[kSecCodeInfoUnique as String] as? Data,
              let diskHash = signingInfo(disk)?[kSecCodeInfoUnique as String] as? Data, liveHash == diskHash else {
            throw ToolboxError.installation(.restart)
        }
    }

    private static func makeRequirement(_ text: String) throws -> SecRequirement {
        var value: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &value) == errSecSuccess, let value else {
            throw ToolboxError.installation(.invalidSignature)
        }
        return value
    }

    private static func check(_ url: URL, identifier: String, nested: Bool) throws -> String {
        var ref: SecStaticCode?
        var dr: SecRequirement?
        var text: CFString?
        let policy = "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | (nested ? kSecCSCheckNestedCode : 0))
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &ref) == errSecSuccess, let ref,
              SecStaticCodeCheckValidity(ref, flags, try makeRequirement(policy)) == errSecSuccess,
              let signing = signingInfo(ref), signing[kSecCodeInfoTeamIdentifier as String] as? String == team,
              signing[kSecCodeInfoIdentifier as String] as? String == identifier,
              SecCodeCopyDesignatedRequirement(ref, [], &dr) == errSecSuccess, let dr,
              SecRequirementCopyString(dr, [], &text) == errSecSuccess, let text,
              SecStaticCodeCheckValidity(ref, flags, dr) == errSecSuccess else {
            throw ToolboxError.installation(.invalidSignature)
        }
        // Retain the signer's DR and require the product and team even for custom DRs.
        let result = "(\(policy)) and (\(text as String))"
        _ = try makeRequirement(result)
        return result
    }

    private static func signingInfo(_ code: SecStaticCode) -> [String: Any]? {
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return nil }
        return info as? [String: Any]
    }

    public static func signingKind(at url: URL) -> String {
        var ref: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &ref) == errSecSuccess, let ref,
              let info = signingInfo(ref) else { return "unavailable" }
        guard let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certificates.first, let name = SecCertificateCopySubjectSummary(leaf) as String? else {
            return "ad hoc or unsigned"
        }
        for kind in ["Developer ID Application", "Apple Development", "Apple Distribution", "Mac Developer"] where name.hasPrefix(kind + ":") {
            return kind
        }
        return "other certificate"
    }
}
