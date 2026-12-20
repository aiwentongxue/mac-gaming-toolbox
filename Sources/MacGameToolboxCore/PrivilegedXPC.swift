import Foundation

public enum PrivilegedRequest: Codable, Equatable, Sendable {
    case healthCheck
    case finalizeInstallation(UUID)
    case addHoYoHosts
    case removeHoYoHosts
    case renice([Int32], Int32)
    case setHostnames(HostnameBackup)
    case createDirectory(String)
}

@objc(PrivilegedHelperXPCProtocol) public protocol PrivilegedHelperXPCProtocol {
    func perform(request: Data, withReply reply: @escaping (Bool, String?) -> Void)
    func clearSystemCacheEntries(request: Data, withReply reply: @escaping (Data?, String?) -> Void)
}

public enum HelperIdentity {
    public static let version = 12
    public static let legacyVersions = [8, 9, 10, 11]
    public static let expectedAppPath = "/Applications/Mac 游戏工具箱.app"
    public static let appIdentifier = "com.iven.macgametoolbox"
    public static let helperIdentifier = "\(appIdentifier).helper"
    public static let serviceName = "\(helperIdentifier).v\(version)"
    public static let installedHelperPath = "/Library/PrivilegedHelperTools/\(serviceName)"
    public static let installedPlistPath = "/Library/LaunchDaemons/\(serviceName).plist"
    public static let requirementPath = "\(installedHelperPath).requirement"
    public static let embeddedRelativePath = "Contents/Library/LaunchServices/MacGameToolboxPrivilegedHelper"
    public static var embeddedURL: URL { URL(fileURLWithPath: expectedAppPath).appendingPathComponent(embeddedRelativePath) }
}

public struct HelperHealth: Codable, Sendable, Equatable {
    public let version: Int
    public let serviceName: String
    public let installationID: UUID?

    public init(version: Int, serviceName: String, installationID: UUID?) {
        self.version = version
        self.serviceName = serviceName
        self.installationID = installationID
    }

    public static func verified(_ data: Data?) throws -> HelperHealth {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data) else {
            throw ToolboxError.installation(.unhealthy)
        }
        guard value.version == HelperIdentity.version, value.serviceName == HelperIdentity.serviceName else {
            throw ToolboxError.installation(.versionMismatch)
        }
        return value
    }
}

public enum InstallationIssue: String, Sendable, CaseIterable {
    case wrongLocation
    case incompleteBundle
    case missingHelper
    case notExecutable
    case invalidSignature
    case unsafePath
    case missing
    case permissions
    case installationFailed
    case registration
    case disabled, enableFailed, bootstrapIO
    case connection
    case unhealthy
    case versionMismatch
    case restart
    case timeout
    case uncertain
    case recovery
    case unavailable

    public var chinese: String {
        switch self {
        case .wrongLocation: "请先将 Mac 游戏工具箱安装至系统“应用程序”文件夹，再从那里打开。"
        case .incompleteBundle: "应用文件不完整，请重新下载并安装。"
        case .missingHelper: "缺少内置辅助服务，请重新下载安装包。"
        case .notExecutable: "辅助服务文件不可执行，请重新安装应用。"
        case .invalidSignature: "应用或辅助服务签名验证失败，请从官方发布页重新下载。"
        case .unsafePath: "安装路径异常，请检查符号链接及文件权限。"
        case .missing: "尚未安装辅助服务。首次使用特权功能时将请求授权。"
        case .permissions: "辅助服务文件权限异常，请修复核心功能。"
        case .installationFailed: "辅助服务安装失败，请导出诊断日志查看详情。"
        case .disabled: "辅助服务已被禁用，可能与清理软件或系统设置有关。请检查启动项拦截设置，再选择“修复核心功能”重新启用。"
        case .enableFailed: "辅助服务未能重新启用。请检查清理软件或设备管理策略是否限制后台服务，并导出诊断日志。"
        case .bootstrapIO: "系统注册辅助服务失败（错误 5）。请检查清理软件和后台项目限制，并导出诊断日志，避免反复授权。"
        case .registration: "系统辅助服务未正确注册，请修复核心功能。"
        case .connection: "无法连接辅助服务，请尝试修复核心功能。"
        case .unhealthy: "辅助服务已安装，但未能正常响应。请修复核心功能。"
        case .versionMismatch: "辅助服务版本不匹配，请修复核心功能以更新。"
        case .restart: "应用文件已变更，请退出并重新打开应用。"
        case .timeout: "辅助服务响应超时，请检查操作结果后再试。"
        case .uncertain: "连接中断，操作结果未知。请先检查实际状态。"
        case .recovery: "辅助服务恢复未完成，请重新打开应用并修复核心功能。"
        case .unavailable: "无法读取辅助服务状态，请检查权限并导出诊断日志。"
        }
    }

    public var english: String {
        switch self {
        case .wrongLocation: "Install Mac Game Toolbox in the system Applications folder and open it there."
        case .incompleteBundle: "The app is incomplete. Download and install it again."
        case .missingHelper: "The bundled helper is missing. Download the installer again."
        case .notExecutable: "The helper is not executable. Reinstall the app."
        case .invalidSignature: "The app or helper signature is invalid. Download a new copy from the official release page."
        case .unsafePath: "Check the installation path for symbolic links or incorrect permissions."
        case .missing: "The helper is not installed. The first privileged action will request authorization."
        case .permissions: "Helper permissions are incorrect. Run Repair Core Features."
        case .installationFailed: "Helper installation failed. Export diagnostics for details."
        case .disabled: "The helper is disabled, possibly by a cleanup utility or system settings. Check startup restrictions, then use Repair Core Features to re-enable it."
        case .enableFailed: "Could not re-enable the helper. Check cleanup utilities or device management restrictions on background services and export diagnostics."
        case .bootstrapIO: "The system could not register the helper (error 5). Check cleanup utilities and background item restrictions, then export diagnostics instead of repeatedly authorizing."
        case .registration: "The system helper is not registered correctly. Run Repair Core Features."
        case .connection: "Cannot connect to the helper. Try Repair Core Features."
        case .unhealthy: "The installed helper did not respond correctly. Run Repair Core Features."
        case .versionMismatch: "Helper version mismatch. Run Repair Core Features to update it."
        case .restart: "App files changed. Quit and reopen the app."
        case .timeout: "The helper timed out. Check the result before trying again."
        case .uncertain: "Connection lost. Check the result before repeating the operation."
        case .recovery: "Helper recovery is incomplete. Reopen the app and run Repair Core Features."
        case .unavailable: "Cannot read helper status. Check permissions and export diagnostics."
        }
    }
}
