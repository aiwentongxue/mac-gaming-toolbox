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
        XCTAssertTrue(keys.count >= 40)
        for language in AppLanguage.Preference.allCases where language != .system {
            defaults.set(language.rawValue, forKey: AppLanguage.preferenceKey)
            XCTAssertEqual(AppLanguage.currentLanguage, language)
            let issues = InstallationIssue.allCases.map { toolboxMessage(ToolboxError.installation($0)) }
            XCTAssertEqual(Set(issues).count, InstallationIssue.allCases.count)
            XCTAssertTrue(toolboxMessage(ToolboxError.deviceToolMissing).contains("Xcode"))
            if language != .english && language != .simplifiedChinese {
                for key in keys {
                    let text = tr(key, "MISSING")
                    XCTAssertFalse(text.isEmpty, key)
                    XCTAssertNotEqual(text, "MISSING", "\(language): \(key)")
                }
                for entry in InstallationIssue.allCases {
                    XCTAssertNotEqual(toolboxMessage(ToolboxError.installation(entry)), entry.english)
                }
            }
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
                     "XPC / healthCheck", "Last installation or repair"] {
            XCTAssertTrue(output.contains(text), text)
        }
        for text in ["ExampleName", "xyzPrivateValue", "fakeSecret"] { XCTAssertFalse(output.contains(text)) }
        XCTAssertEqual(previous, DiagnosticFileLogger.lastHelperEvent)
    }
}
#endif
