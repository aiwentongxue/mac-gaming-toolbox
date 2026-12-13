import Foundation
#if SWIFT_PACKAGE
import MacGameToolboxCore
#endif

actor DiagnosticsService {
    private let runner: any CommandRunning

    init(runner: any CommandRunning = ProcessCommandRunner()) {
        self.runner = runner
    }

    func collect(taskStatus: TaskStatus, helperStatus: String, configuration: AppConfiguration) async -> String {
        let report = """
        Generated: \(ISO8601DateFormatter().string(from: Date()))
        App: Mac Game Toolbox \(GitHubReleaseChecker.currentVersion)
        Task phase: \(taskStatus.phase.rawValue)
        Task message: \(taskStatus.message)
        """
        let mounts = configuration.restorableDiskMounts.map { item in
            let disk = InputValidation.diskIdentifier(item.diskIdentifier) ? item.diskIdentifier : "(invalid identifier)"
            return "\(disk) [UUID present: \(item.volumeUUID != nil), custom path: \(item.mountPath != nil)]"
        }.joined(separator: "\n")
        let summary = """
        Default paths: \(configuration.defaultPaths.count)
        Disk presets: \(configuration.diskPresets.count)
        Automatic restore enabled: \(configuration.automaticallyRestoreMountsOnLaunch)
        Restorable mounts:
        \(mounts.isEmpty ? "(none)" : mounts)
        MetalHUD recent apps: \(configuration.recentMetalHUDApps.count)
        HoYo wait: \(configuration.hoYoWaitSeconds)s
        Sensitive cache exclusion: \(configuration.excludesSensitiveCacheFiles)
        Legacy imported: \(configuration.didImportLegacyConfiguration)
        Hostname backup present: \(configuration.hostnameBackup != nil)
        """
        func section(_ title: String, _ value: String) -> String { "===== \(title) =====\n\(value)" }

        let sections = [
            section("Report", report),
            helperStatus,
            section("iOS MetalHUD", await deviceToolStatus()),
            section("Configuration Summary", summary),
            section("Task Log", taskStatus.log.isEmpty ? "(empty)" : taskStatus.log.joined(separator: "\n")),
            section("Persistent App Log", DiagnosticFileLogger.recentLog ?? "(not available)"),
            section("macOS", await command("/usr/bin/sw_vers", [])),
            section("Kernel and Architecture", await command("/usr/bin/uname", ["-mrs"])),
            section("Hostnames", await hostnames()),
            section("Disk summary", await diskSummary()),
            section("CrossOver and Wine Processes", await relevantProcesses())
        ]
        let hint = section("Unified Log Hint", "Run this in Terminal if deeper system logs are needed:\nlog show --last 10m --style compact --predicate 'subsystem == \"com.iven.macgametoolbox\"'")
        return DiagnosticPrivacy.redact(sections.joined(separator: "\n\n")) + "\n\n" + hint + "\n"
    }

    private func deviceToolStatus() async -> String {
        // xcrun may display the developer tools installer. Never invoke it or enumerate devices here.
        let dependency = "iOS device features require devicectl from full Xcode."
        guard let directory = try? await runner.run("/usr/bin/xcode-select", arguments: ["--print-path"]).outputString,
              directory.hasPrefix("/") else {
            return "\(dependency)\nActive developer directory: unavailable\ndevicectl: unknown"
        }
        let developer = URL(fileURLWithPath: directory)
        let path = developer.appendingPathComponent("usr/bin/devicectl").path
        let status: String
        do {
            _ = try FileManager.default.attributesOfItem(atPath: path)
            status = FileManager.default.isExecutableFile(atPath: path) ? "executable" : "not executable"
        } catch CocoaError.fileReadNoSuchFile {
            status = "not found in active developer directory"
        } catch CocoaError.fileReadNoPermission {
            status = "permission denied"
        } catch {
            status = "unknown"
        }
        let selection = directory.hasPrefix("/Applications/") || directory == "/Library/Developer/CommandLineTools"
            ? directory : "(custom path)"
        return "\(dependency)\nActive developer directory: \(selection)\ndevicectl: \(status)"
    }

    private func hostnames() async -> String {
        var lines: [String] = []
        for key in ["ComputerName", "HostName", "LocalHostName"] {
            let name = try? await runner.run("/usr/sbin/scutil", arguments: ["--get", key]).outputString
            let summary = name.map { $0.lowercased() == "steamdeck" ? "steamdeck" : "(custom)" } ?? "(not set or unavailable)"
            lines.append("\(key): \(summary)")
        }
        return lines.joined(separator: "\n")
    }

    private func diskSummary() async -> String {
        do {
            let result = try await runner.run("/usr/sbin/diskutil", arguments: ["list", "-plist"])
            return try DiagnosticPrivacy.diskSummary(result.standardOutput)
        } catch {
            return "Disk inventory unavailable"
        }
    }

    private func relevantProcesses() async -> String {
        guard let result = try? await runner.run("/bin/ps", arguments: ["-axo", "pid=,ppid=,comm="]) else {
            return "Unable to read process list"
        }
        return DiagnosticPrivacy.processSummary(result.outputString)
    }

    private func command(_ executable: String, _ arguments: [String]) async -> String {
        do {
            let result = try await runner.run(executable, arguments: arguments)
            return result.outputString.isEmpty ? "(empty)" : result.outputString
        } catch {
            return "ERROR: \(error.localizedDescription)"
        }
    }
}
