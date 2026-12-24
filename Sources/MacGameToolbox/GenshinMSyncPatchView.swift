import AppKit
import SwiftUI
#if SWIFT_PACKAGE
import MacGameToolboxCore
#endif

@MainActor
final class GenshinPatchModel: ObservableObject {
    static let shared = GenshinPatchModel()
    private let service: GenshinMSyncPatch
    @Published private(set) var state: GenshinMSyncPatch.Inspection?
    @Published private(set) var busy = false
    @Published private(set) var result: GenshinMSyncPatch.Action?
    @Published private(set) var failure: GenshinMSyncPatch.Failure?

    init() {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        service = GenshinMSyncPatch(archive: bundle.url(forResource: GenshinMSyncPatch.package, withExtension: "zip"))
    }

    func refresh() { perform(nil) }

    func perform(_ action: GenshinMSyncPatch.Action?) {
        guard !busy else { return }
        busy = true
        result = nil
        failure = nil
        Task {
            defer { busy = false }
            if let action, let state {
                do {
                    try await service.run(action, expectedTarget: state.target)
                    result = action
                } catch { failure = error as? GenshinMSyncPatch.Failure ?? .failed }
            }
            state = await service.inspect()
        }
    }

    func openCopy() {
        guard !busy, state?.copy == .verified else { return }
        busy = true
        failure = nil
        result = nil
        Task {
            defer { busy = false }
            do {
                let url = try await service.verifiedCopy()
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            } catch {
                failure = error as? GenshinMSyncPatch.Failure ?? .failed
                state = await service.inspect()
            }
        }
    }

    func openLogs() {
        do {
            try FileManager.default.createDirectory(at: service.logs, withIntermediateDirectories: true)
            if !NSWorkspace.shared.open(service.logs) { failure = .failed }
        } catch { failure = .failed }
    }
}

struct GenshinMSyncPatchView: View {
    @ObservedObject private var model = GenshinPatchModel.shared
    @State private var confirmRemoval = false

    var body: some View {
        ToolboxCard(
            tr("原神 MSync 传送修复", "Genshin Impact MSync Teleport Fix"),
            subtitle: tr("修复开启 MSync 后《原神》传送时的卡死或闪退。仅支持 Apple 芯片、CrossOver Preview 20261223（27.0.0.41531）或 20261211（27.0.0.41428）和 ARM64 Wine 容器。", "Fix freezes and crashes when teleporting in Genshin Impact with MSync enabled. Requires Apple silicon, CrossOver Preview 20261223 (27.0.0.41531) or 20261211 (27.0.0.41428) and an ARM64 Wine bottle.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("CrossOver Preview").font(.headline)
                    Spacer()
                    if let state = model.state {
                        Text(state.build ?? tr("未检测到", "Not detected")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let state = model.state {
                    inspection(state)
                    if state.copy != .absent || state.compatible {
                        Text(state.target.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack { actions }
                    VStack(alignment: .leading) { actions }
                }
                if model.busy {
                    ProgressView(tr("正在检查或处理补丁…", "Checking or applying the patch…")).controlSize(.small)
                } else if let failure = model.failure {
                    Text(message(failure)).foregroundStyle(.red)
                } else if let result = model.result {
                    Text(success(result)).foregroundStyle(.green)
                }
                ViewThatFits(in: .horizontal) {
                    HStack { utilities; Spacer(); version }
                    VStack(alignment: .leading) { utilities; version }
                }
                Text(tr("安装前请退出 CrossOver 和游戏。修复仅修改新副本；原版、游戏文件和容器保持原样。", "Quit CrossOver and the game before installing. Only the new copy is patched; the original app, game files, and bottle remain intact."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .disabled(model.busy)
            .alert(tr("将原神修复副本移到废纸篓？", "Move the Genshin patched copy to the Trash?"), isPresented: $confirmRemoval) {
                Button(tr("取消", "Cancel"), role: .cancel) {}
                Button(tr("恢复／移除", "Restore / Remove"), role: .destructive) { model.perform(.remove) }
            } message: { Text(model.state?.target.path ?? "") }
        }
        .accessibilityIdentifier("hoyo.genshinMSync")
        .onAppear { if !model.busy { model.refresh() } }
    }

    private var version: some View {
        Text(String(format: tr("补丁版本 %@", "Patch version %@"), GenshinMSyncPatch.version)).foregroundStyle(.secondary)
    }

    @ViewBuilder private var actions: some View {
        Button(tr("安装修复副本", "Install Patched Copy")) { model.perform(.install) }
            .disabled(model.state?.canInstall != true)
        Button(tr("打开修复版", "Open Patched App")) { model.openCopy() }
            .disabled(model.state?.copy != .verified)
        Button(tr("恢复／移除", "Restore / Remove")) { confirmRemoval = true }
            .disabled(model.state?.canRemove != true)
    }

    @ViewBuilder private var utilities: some View {
        Button(tr("刷新状态", "Refresh Status")) { model.refresh() }
        Button(tr("运行诊断", "Run Diagnosis")) { model.perform(.diagnose) }
            .disabled(model.state?.packageValid != true)
        Button(tr("打开诊断日志", "Open Diagnostic Logs")) { model.openLogs() }
    }

    @ViewBuilder private func inspection(_ state: GenshinMSyncPatch.Inspection) -> some View {
        if !state.packageValid {
            Text(message(.invalidPackage)).foregroundStyle(.red)
        } else if state.copy == .conflict {
            Text(message(.conflict)).foregroundStyle(.orange)
        } else if state.copy == .verified {
            Text(tr("已安装修复副本。", "Patched copy installed.") + (state.copyBuild.map { " · " + $0 } ?? ""))
                .foregroundStyle(.green)
            if state.compatible && state.copyBuild != state.build {
                Text(tr("副本与原版构建不同。要更新原神单补丁副本，请先恢复／移除，再安装。", "The builds differ. To update the standalone Genshin copy, choose Restore / Remove, then install it again.")).foregroundStyle(.orange)
            }
        } else if state.build == nil {
            Text(tr("未检测到原版 CrossOver。", "Original CrossOver app not found.")).foregroundStyle(.secondary)
        } else if !state.compatible {
            Text(message(.incompatible)).foregroundStyle(.orange)
        } else {
            Text(tr("已检测到兼容版本，可创建安全副本。", "Compatible version found; a safe patched copy can be created.")).foregroundStyle(.green)
        }
    }

    private func message(_ failure: GenshinMSyncPatch.Failure) -> String {
        switch failure {
        case .invalidPackage: tr("内置补丁文件缺失或校验失败。", "The bundled patch is missing or failed verification.")
        case .conflict: tr("同名副本或安装记录未通过验证，已保留现有文件。", "The existing copy or installation record could not be verified. Existing files were preserved.")
        case .incompatible: tr("请检查 Mac 芯片、Preview 版本及原版应用签名。", "Check your Mac chip, Preview version and original app signature.")
        case .busy: tr("请先退出 CrossOver Preview 和游戏再试。", "Quit CrossOver Preview and the game, then try again.")
        case .failed: tr("操作失败。请检查诊断日志。", "Operation failed. Check the diagnostic logs.")
        }
    }

    private func success(_ action: GenshinMSyncPatch.Action) -> String {
        switch action {
        case .install: tr("修复副本已安装。请从修复版 CrossOver 启动游戏。", "Patched copy installed. Launch the game from the patched CrossOver app.")
        case .remove: tr("修复副本已移除，原版 CrossOver 已保留。", "Patched copy removed; the original CrossOver app is preserved.")
        case .diagnose: tr("诊断完成，请查看诊断日志。", "Diagnosis complete. Review the diagnostic logs.")
        }
    }
}
