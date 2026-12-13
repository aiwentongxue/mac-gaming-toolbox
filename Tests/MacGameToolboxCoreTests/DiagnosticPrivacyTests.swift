import Foundation
import Testing
@testable import MacGameToolboxCore

@Test func diagnosticsPreserveInstallationDetailsAndRemovePersonalData() {
    let input = #"""
    Bundle path: /Users/lee/Downloads/Mac 游戏工具箱.app
    Helper: /Applications/Mac 游戏工具箱.app/Contents/Library/LaunchServices/MacGameToolboxPrivilegedHelper
    File URL: file:///%2FUsers%2Flee%2FDesktop%2FSample.app
    Path: C:\Users\lee\Desktop
    Authority: Apple Development: person@example.com (ID)
    Disk scan: disk1s2[93986D85-40E9-418B-858D-B16FBDE8A909]
    Sending persistent helper request: setHostnames(HostnameBackup(computerName: "Lee's iMac"))
    stage=register exit=1 errno=5
    """#
    let report = DiagnosticPrivacy.redact(input)
    #expect(report.contains("/Users/<user>/Downloads/Mac 游戏工具箱.app"))
    #expect(report.contains("/Applications/Mac 游戏工具箱.app/Contents/Library/LaunchServices/MacGameToolboxPrivilegedHelper"))
    #expect(report.contains("stage=register exit=1 errno=5"))
    for secret in ["lee", "person@example.com", "93986D85", "Lee's iMac"] {
        #expect(!report.contains(secret))
    }
}

@Test func diagnosticsRemoveSensitiveHeadersArgumentsAndCredentials() {
    for value in [
        #"Cookie: key=example-private; other=private"#,
        #"set-cookie: user=private; secure"#,
        #"{"refresh_token":"private", "password":"private"}"#,
        "Authorization: Bearer private",
        "帐号 account=private",
        "用户名：private",
        "https://private:private@example.net/apps?first=private&second=private",
        "xcrun devicectl run --launch-arguments 'private value'",
        "ghp_AAABBBCCCprivate12345",
        "eyJheader.private.sign"
    ] {
        let clean = DiagnosticPrivacy.redact(value + "\nXPC: connected")
        #expect(!clean.contains("private"))
        #expect(clean.hasSuffix("XPC: connected"))
    }
}

@Test func diagnosticProcessesContainOnlyPIDsAndKnownCategories() {
    let table = """
    3768 1 /Users/name/Applications/CrossOver 26.app/Contents/MacOS/CrossOver
    3912 3768 wine64 --user private --token value
    3913 1 /Volumes/Secret/wineserver
    3920 1 Unrelated App
    """
    #expect(DiagnosticPrivacy.processSummary(table) == "3768 1 CrossOver\n3912 3768 Wine\n3913 1 wineserver")
}

@Test func diagnosticDisksExcludePersonalLabelsPathsAndIdentifiers() throws {
    let disks: [String: Any] = [
        "AllDisksAndPartitions": [[
            "DeviceIdentifier": "disk3",
            "APFSVolumes": [[
                "DeviceIdentifier": "disk3s2", "VolumeName": "Lee's photos",
                "VolumeUUID": "private-volume-uuid", "MountPoint": "/Volumes/Lee's photos"
            ]]
        ]]
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: disks, format: .xml, options: 0)
    #expect(try DiagnosticPrivacy.diskSummary(data) == "disk3s2 [under /Volumes]")
    #expect(throws: (any Error).self) { try DiagnosticPrivacy.diskSummary(Data("broken plist".utf8)) }
}

private actor DeviceFailureRunner: CommandRunning {
    let message: String
    private(set) var attempts = 0
    init(_ message: String) { self.message = message }
    func run(_ executable: String, arguments: [String]) async throws -> CommandResult {
        attempts += 1
        #expect(executable == "/usr/bin/xcrun")
        #expect(arguments.first == "devicectl")
        throw ToolboxError.commandFailed(message)
    }
}

@Test func missingDeviceToolIsClassifiedIndependentlyOfPrivilegedHelper() async {
    let runner = DeviceFailureRunner(#"xcrun: error: unable to find utility "devicectl", not a developer tool or in PATH"#)
    let privileged = RecordingPrivilegedOperator()
    let gaming = GamingService(runner: runner, privileged: privileged)
    await #expect(throws: ToolboxError.deviceToolMissing) { try await gaming.iosDevices() }
    await #expect(throws: ToolboxError.deviceToolMissing) { try await gaming.iosApps(on: "test") }
    await #expect(throws: ToolboxError.deviceToolMissing) {
        try await gaming.launchIOSAppWithMetalHUD(deviceID: "test", bundleIdentifier: "com.example.game")
    }
    #expect(await runner.attempts == 3)
    #expect(await privileged.operations.isEmpty)
}

@Test func deviceCommunicationErrorsRemainDistinctFromMissingXcode() async {
    let runner = DeviceFailureRunner("devicectl: device is locked")
    let gaming = GamingService(runner: runner, privileged: RecordingPrivilegedOperator())
    await #expect(throws: ToolboxError.commandFailed("devicectl: device is locked")) {
        try await gaming.iosDevices()
    }
}
