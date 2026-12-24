#if !SWIFT_PACKAGE
import Foundation
import XCTest
@testable import Mac_游戏工具箱

@MainActor
final class HelperIntegrationTests: XCTestCase {
    func testAllNewSupportTextFollowsTheInAppLanguage() throws {
        let defaults = UserDefaults.standard
        let old = defaults.object(forKey: AppLanguage.preferenceKey)
        defer {
            if let old { defaults.set(old, forKey: AppLanguage.preferenceKey) }
            else { defaults.removeObject(forKey: AppLanguage.preferenceKey) }
        }
        let keys = Set(AppLanguage.installationTranslations.keys).union(AppLanguage.helperTranslations.keys)
        let allUpdates = AppLanguage.version412Translations.merging(AppLanguage.version413Translations) { _, new in new }
        let newKeys = allUpdates.keys
        XCTAssertTrue(newKeys.contains { $0.contains("20261223") && $0.contains("27.0.0.41531") })
        let patchLabels: Set<String> = [
            "修复副本已安装。请从修复版 CrossOver 启动游戏。", "修复副本已移除，原版 CrossOver 已保留。", "内置补丁文件缺失或校验失败。",
            "刷新状态", "取消", "安装修复副本", "重试", "HSR 过场动画黑屏修复", "当前 CrossOver 版本未经此补丁验证。",
            "为兼容版本的 CrossOver 创建修复副本，解决《崩坏：星穹铁道》新版本过场动画黑屏。",
            "安装前请退出 CrossOver 和游戏。修复仅修改新副本；原版、游戏文件和容器保持原样。", "已安装修复副本。", "已检测到兼容版本，可创建安全副本。",
            "恢复／移除", "打开修复版", "打开诊断日志",
            "操作失败。请检查诊断日志。", "未检测到", "未检测到原版 CrossOver。",
            "补丁版本 %@", "诊断完成，请查看诊断日志。", "运行诊断",
        ]
        XCTAssertEqual(AppLanguage.Preference.allCases.filter { $0 != .system }.count, 9)
        XCTAssertGreaterThanOrEqual(newKeys.count, 47)
        XCTAssertTrue(newKeys.contains("安装所有补丁"))
        XCTAssertTrue(newKeys.contains("清理旧副本"))
        for translations in allUpdates.values {
            XCTAssertEqual(translations.count, 7)
            XCTAssertTrue(translations.values.allSatisfy { !$0.isEmpty })
        }
        XCTAssertTrue(keys.count >= 40)
        for language in AppLanguage.Preference.allCases where language != .system {
            defaults.set(language.rawValue, forKey: AppLanguage.preferenceKey)
            XCTAssertEqual(AppLanguage.currentLanguage, language)
            let issues = InstallationIssue.allCases.map { toolboxMessage(ToolboxError.installation($0)) }
            XCTAssertEqual(Set(issues).count, InstallationIssue.allCases.count)
            XCTAssertTrue(toolboxMessage(ToolboxError.deviceToolMissing).contains("Xcode"))
            if language != .english && language != .simplifiedChinese {
                for key in keys.union(newKeys).union(patchLabels) {
                    let text = tr(key, "MISSING")
                    XCTAssertFalse(text.isEmpty, key)
                    if key.contains("%@") { XCTAssertTrue(text.contains("%@"), key) }
                    XCTAssertNotEqual(text, "MISSING", "\(language): \(key)")
                }
                for entry in InstallationIssue.allCases {
                    XCTAssertNotEqual(toolboxMessage(ToolboxError.installation(entry)), entry.english)
                }
            }
        }
    }

    func testOnlyGenshinAndOfflineMediaProbesAreBundled() async throws {
        let package = try XCTUnwrap(Bundle.main.url(forResource: GenshinMSyncPatch.package, withExtension: "zip"))
        XCTAssertNil(Bundle.main.url(forResource: "HSR-Media-Patch-v1.3.0", withExtension: "zip"))
        XCTAssertNil(Bundle.main.url(forResource: "Genshin-MSync-Patch-v1.0.0", withExtension: "zip"))
        XCTAssertNil(Bundle.main.url(forResource: "HSR-Media-Patch-v1.2.0", withExtension: "zip"))
        let resources = try XCTUnwrap(Bundle.main.resourceURL)
        XCTAssertTrue(HoYoPatchService(resources: resources).probesValid)
        let files = try FileManager.default.contentsOfDirectory(atPath: resources.appendingPathComponent("HSRMediaPatch").path)
        XCTAssertTrue(files.allSatisfy { !$0.hasSuffix(".zip") && !$0.hasSuffix(".xz") })
        let inspection = await GenshinMSyncPatch(archive: package).inspect()
        XCTAssertTrue(inspection.packageValid)
    }

    func testHoYoPatchOrderAndDividers() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/MacGameToolbox")
        let detail = try String(contentsOf: source.appendingPathComponent("ToolboxGameDetailViews.swift"), encoding: .utf8)
        let section = try XCTUnwrap(detail.components(separatedBy: "struct HoYoGamesDetailView").last)
        let status = try XCTUnwrap(section.range(of: "当前状态"))
        let cards = try XCTUnwrap(section.range(of: "HoYoPatchCards()"))
        XCTAssertLessThan(status.lowerBound, cards.lowerBound)
        let view = try String(contentsOf: source.appendingPathComponent("HSRMediaPatchView.swift"), encoding: .utf8)
        var body = view[try XCTUnwrap(view.range(of: "struct HoYoPatchCards")).upperBound...]
        for label in ["安装所有补丁", "Divider()", "GenshinMSyncPatchView()", "Divider()", "HSR 过场动画黑屏修复"] {
            body = body[try XCTUnwrap(body.range(of: label), label).upperBound...]
        }
    }

    func testRepairResultIsVisibleOutsideGamingAndCanBeDismissed() {
        let result = TaskStatus(phase: .failed, message: "wrong location")
        var bar = ToolboxStatusBarState()
        XCTAssertTrue(bar.shouldShow(result, in: .information, showRepairResult: true))
        bar.dismiss(result)
        XCTAssertFalse(bar.shouldShow(result, in: .information, showRepairResult: true))
    }

    func testDevelopmentHostPreflightStopsBeforeAuthorization() async throws {
        // Never exercise the system installer if tests are run from the installed app.
        try XCTSkipIf(Bundle.main.bundleURL.path == HelperIdentity.expectedAppPath)
        let client = PrivilegedHelperClient()
        let status = await client.readOnlyStatus()
        XCTAssertEqual(status, .issue(.wrongLocation))
        do {
            _ = try await client.repair()
            XCTFail("Expected an installation location error")
        } catch {
            XCTAssertEqual(error as? ToolboxError, .installation(.wrongLocation))
        }
    }

    func testExportCollectsReadOnlyStatusAndRedactsHistoricalCredentials() async throws {
        try XCTSkipIf(Bundle.main.bundleURL.path == HelperIdentity.expectedAppPath)
        let previous = DiagnosticFileLogger.lastHelperEvent
        let client = PrivilegedHelperClient()
        let status = await client.diagnosticStatus()
        let output = await DiagnosticsService().collect(
            taskStatus: TaskStatus(phase: .failed, message: "/Users/ExampleName/Downloads/Toolbox.app",
                                   log: ["Cookie: xyzPrivateValue", "Authorization: Bearer fakeSecret"]),
            helperStatus: status, configuration: AppConfiguration()
        )
        for text in ["===== Application Installation =====", "===== Privileged Helper Status =====", "Expected helper: v12",
                     "Standard installation path: false", "com.iven.macgametoolbox.helper.v12", "devicectl",
                     "launchctl print-disabled system:", "XPC / healthCheck", "Last installation or repair"] {
            XCTAssertTrue(output.contains(text), text)
        }
        for text in ["ExampleName", "xyzPrivateValue", "fakeSecret"] { XCTAssertFalse(output.contains(text)) }
        XCTAssertEqual(previous, DiagnosticFileLogger.lastHelperEvent)
    }
}
#endif
