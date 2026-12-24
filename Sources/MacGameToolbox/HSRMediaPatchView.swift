import AppKit
import SwiftUI
#if SWIFT_PACKAGE
import MacGameToolboxCore
#endif

@MainActor
private final class HoYoPatchModel: ObservableObject {
    // Keep a single operation alive when the user visits another sidebar page.
    static let shared = HoYoPatchModel()
    enum Action { case install, open, remove, diagnose, clean(Set<HoYoOldCopy>) }
    enum Result { case installed, removed, diagnosed, cleaned, cancelled, failed(HoYoFailure) }
    @Published private(set) var states: [HoYoEdition: HoYoInspection] = [:]
    @Published private(set) var old: [HoYoOldCopy] = []
    @Published private(set) var active: HoYoEdition?
    @Published private(set) var busy = false
    @Published private(set) var result: [HoYoEdition: Result] = [:]
    @Published private(set) var step: HoYoStep?
    @Published private(set) var retry: HoYoEdition?
    private var operation: Task<Void, Never>?
    private let service: HoYoPatchService

    private init() {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        service = HoYoPatchService(resources: bundle.resourceURL ?? bundle.bundleURL)
    }

    private func reload() async {
        async let combined = service.inspect(.combined)
        async let preview = service.inspect(.preview)
        async let stable = service.inspect(.stable)
        states = await [.combined: combined, .stable: stable, .preview: preview]
        old = []
        if let copy = states[.combined]?.copy { old = await service.oldCopies(for: copy) }
    }

    func refresh() {
        guard !busy else { return }
        busy = true
        Task {
            await service.recoverInterruptedInstalls()
            await reload()
            busy = false
        }
    }

    func openLogs(_ edition: HoYoEdition) {
        do {
            try FileManager.default.createDirectory(at: service.logs, withIntermediateDirectories: true)
            if !NSWorkspace.shared.open(service.logs) { result[edition] = .failed(.verifying) }
        } catch { result[edition] = .failed(.verifying) }
    }

    func cancel() { operation?.cancel() }

    func run(_ action: Action, _ edition: HoYoEdition) {
        guard !busy, !GenshinPatchModel.shared.busy, let state = states[edition] else { return }
        active = edition
        busy = true
        result[edition] = nil
        retry = nil
        operation = Task {
            defer { busy = false; active = nil; operation = nil; step = nil }
            do {
                switch action {
                case .install:
                    guard state.canInstall else { throw HoYoFailure.conflict }
                    step = .checking
                    _ = try await service.install(edition, replacing: state.copy) { [weak self = self] phase in
                        Task { @MainActor in
                            guard let self, self.active == edition, self.step != nil else { return }
                            self.step = phase
                        }
                    }
                    result[edition] = .installed
                case .diagnose:
                    try await service.diagnose(edition)
                    result[edition] = .diagnosed
                case .open:
                    guard let copy = state.copy else { throw HoYoFailure.conflict }
                    let url = try await service.verifiedURL(copy)
                    let configuration = NSWorkspace.OpenConfiguration()
                    configuration.createsNewApplicationInstance = true
                    _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                    return
                case .remove:
                    guard let copy = state.copy else { throw HoYoFailure.conflict }
                    try await service.remove(copy)
                    result[edition] = .removed
                case .clean(let selected):
                    guard let copy = state.copy else { throw HoYoFailure.conflict }
                    defer { GenshinPatchModel.shared.refresh() }
                    try await service.clean(selected, keeping: copy)
                    result[.preview] = nil
                    result[edition] = .cleaned
                }
            } catch is CancellationError {
                result[edition] = .cancelled
            } catch {
                result[edition] = .failed(error as? HoYoFailure ?? .verifying)
                if case .install = action { retry = edition }
            }
            step = nil
            await reload()
        }
    }
}

struct HoYoPatchCards: View {
    @ObservedObject private var model = HoYoPatchModel.shared
    @ObservedObject private var genshin = GenshinPatchModel.shared

    var body: some View {
        Group {
            ToolboxCard(
                tr("安装所有补丁", "Install All Patches"),
                subtitle: tr("在同一份 CrossOver Preview 副本中安装两项修复。仅支持 Apple 芯片和 Preview 20261223（27.0.0.41531）或 20261211（27.0.0.41428）。", "Apply both fixes to one CrossOver Preview copy. Requires Apple silicon and Preview 20261223 (27.0.0.41531) or 20261211 (27.0.0.41428).")
            ) {
                HoYoPatchRow(model: model, edition: .combined)
            }
            .accessibilityIdentifier("hoyo.allPatches")
            .disabled(genshin.busy)
            Divider()
            GenshinMSyncPatchView().disabled(model.busy)
            Divider()
            ToolboxCard(
                tr("HSR 过场动画黑屏修复", "HSR Cutscene Black Screen Fix"),
                subtitle: tr("为兼容版本的 CrossOver 创建修复副本，解决《崩坏：星穹铁道》新版本过场动画黑屏。", "Create a patched copy of a compatible CrossOver version to fix black cutscenes in Honkai: Star Rail.")
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    HoYoPatchRow(model: model, edition: .stable)
                    Divider()
                    HoYoPatchRow(model: model, edition: .preview)
                }
            }
            .accessibilityIdentifier("hoyo.hsrMedia")
            .disabled(genshin.busy)
        }
        .onAppear { model.refresh() }
        .onChange(of: genshin.result) { _, action in
            if action == .install || action == .remove { model.refresh() }
        }
    }
}

private struct HoYoPatchRow: View {
    @ObservedObject var model: HoYoPatchModel
    let edition: HoYoEdition
    @State private var confirmRemove = false
    @State private var confirmReplace = false
    @State private var showCleanup = false
    private var state: HoYoInspection? { model.states[edition] }
    private var combined: Bool { edition == .combined }
    private var installLabel: String {
        if model.retry == edition { return tr("重试", "Retry") }
        if state?.copy != nil { return tr("重新安装", "Reinstall") }
        return combined ? tr("安装所有补丁", "Install All Patches") : tr("安装修复副本", "Install Patched Copy")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(edition.product).font(.headline)
                Spacer()
                if let state {
                    Text(state.sourceBuild ?? tr("未检测到", "Not detected")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if combined {
                Label(tr("原神 MSync 传送修复", "Genshin Impact MSync Teleport Fix") + " · v" + (state?.copy?.genshinVersion ?? GenshinMSyncPatch.version),
                      systemImage: state?.copy == nil ? "circle" : "checkmark.circle.fill")
                Label(tr("HSR 过场动画黑屏修复", "HSR Cutscene Black Screen Fix") + (state?.copy.map { " · v" + $0.version } ?? ""),
                      systemImage: state?.copy == nil ? "circle" : "checkmark.circle.fill")
            }
            if let state {
                if let copy = state.copy {
                    Text(tr("已安装修复副本。", "Patched copy installed.") + (combined ? "" : " HSR v\(copy.version)") + " · \(copy.build)")
                        .foregroundStyle(.green)
                    if state.compatible && copy.build != state.sourceBuild {
                        Text(tr("副本与原版构建不同。选择「重新安装」可按当前原版更新副本。", "The builds differ. Choose Reinstall to update this copy using the current original app.")).foregroundStyle(.orange)
                    }
                } else if state.conflict {
                    Text(message(.conflict)).foregroundStyle(.orange)
                } else if state.sourceBuild == nil {
                    Text(tr("未检测到原版 CrossOver。", "Original CrossOver app not found.")).foregroundStyle(.secondary)
                } else if state.compatible {
                    Text(tr("已检测到兼容版本，可创建安全副本。", "Compatible version found. You can create a patched copy.")).foregroundStyle(.green)
                } else {
                    Text(message(.incompatible)).foregroundStyle(.orange)
                }
                Text(state.target.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            ViewThatFits(in: .horizontal) {
                HStack { actions }
                VStack(alignment: .leading) { actions }
            }
            .disabled(model.busy)
            if model.active == edition || (model.busy && state == nil) {
                if let step = model.step, model.active == edition {
                    HStack {
                        if case .downloading(let value) = step {
                            ProgressView(value: value) {
                                Text(tr("正在下载 HSR 补丁", "Downloading HSR Patch") + "  \(Int(value * 100))%")
                            }
                        } else {
                            ProgressView(stepLabel(step)).controlSize(.small)
                            Spacer()
                        }
                        Button(tr("取消", "Cancel")) { model.cancel() }
                    }
                } else {
                    ProgressView(tr("正在检查或处理补丁…", "Checking or applying the patch…")).controlSize(.small)
                }
            } else if let result = model.result[edition] {
                resultLabel(result)
            }
            ViewThatFits(in: .horizontal) {
                HStack { utilities }
                VStack(alignment: .leading) { utilities }
            }
            .disabled(model.busy)
            if combined || edition == .preview {
                Text(tr("退出 CrossOver 和游戏后再安装。仅在安装或重新安装时下载最新版 HSR 补丁，用完自动删除压缩包。", "Quit CrossOver and games first. The latest HSR patch downloads only on install or reinstall. The archive is deleted after use."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .alert(tr("将修复副本移到废纸篓？", "Move the patched copy to the Trash?"), isPresented: $confirmRemove) {
            Button(tr("取消", "Cancel"), role: .cancel) {}
            Button(tr("恢复／移除", "Restore / Remove"), role: .destructive) { model.run(.remove, edition) }
        } message: { Text(state?.target.path ?? "") }
        .alert(tr("验证通过后替换现有修复副本？", "Replace the current copy after verification?"), isPresented: $confirmReplace) {
            Button(tr("取消", "Cancel"), role: .cancel) {}
            Button(tr("重新安装", "Reinstall")) { model.run(.install, edition) }
        } message: { Text(state?.target.path ?? "") }
        .sheet(isPresented: $showCleanup) {
            HoYoCleanupSheet(copies: model.old) { selected in model.run(.clean(selected), .combined) }
        }
    }

    @ViewBuilder private var actions: some View {
        Button(installLabel) {
            if state?.copy != nil { confirmReplace = true } else { model.run(.install, edition) }
        }
        .buttonStyle(.borderedProminent)
        .disabled(state?.canInstall != true)
        Button(tr("打开修复版", "Open Patched App")) { model.run(.open, edition) }.disabled(state?.copy == nil)
        Button(tr("恢复／移除", "Restore / Remove")) { confirmRemove = true }.disabled(state?.copy == nil)
        if combined && state?.copy != nil && !model.old.isEmpty {
            Button(tr("清理旧副本", "Clean Up Old Copies")) { showCleanup = true }
        }
    }

    @ViewBuilder private var utilities: some View {
        Button(tr("刷新状态", "Refresh Status")) { model.refresh() }
        Button(tr("运行诊断", "Run Diagnosis")) { model.run(.diagnose, edition) }
        Button(tr("打开诊断日志", "Open Diagnostic Logs")) { model.openLogs(edition) }
    }

    @ViewBuilder private func resultLabel(_ result: HoYoPatchModel.Result) -> some View {
        switch result {
        case .installed: Text(tr("修复副本已安装。请从修复版 CrossOver 启动游戏。", "Patched copy installed. Launch the game from the patched CrossOver app.")).foregroundStyle(.green)
        case .removed: Text(tr("修复副本已移除，原版 CrossOver 已保留。", "Patched copy removed. The original CrossOver app is preserved.")).foregroundStyle(.green)
        case .diagnosed: Text(tr("诊断完成，请查看诊断日志。", "Diagnosis complete. Review the diagnostic logs.")).foregroundStyle(.green)
        case .cleaned: Text(tr("已将所选旧副本移到废纸篓。", "Selected copies moved to the Trash.")).foregroundStyle(.green)
        case .cancelled: Text(tr("已取消", "Cancelled")).foregroundStyle(.secondary)
        case .failed(let error): Text(message(error)).foregroundStyle(.red)
        }
    }

    private func stepLabel(_ step: HoYoStep) -> String {
        switch step {
        case .fetching, .downloading: tr("正在下载 HSR 补丁", "Downloading HSR Patch")
        case .checking: tr("正在检查或处理补丁…", "Checking or applying the patch…")
        case .copying: tr("正在创建临时副本…", "Creating temporary copy…")
        case .media: tr("正在应用 HSR 补丁…", "Applying HSR patch…")
        case .genshin: tr("正在应用原神补丁…", "Applying Genshin patch…")
        case .signing: tr("正在重新签名…", "Signing the copy…")
        case .verifying: tr("正在验证修复副本…", "Verifying the patched copy…")
        }
    }

    private func message(_ error: HoYoFailure) -> String {
        switch error {
        case .network: tr("下载失败，请检查网络和 GitHub 连接后重试。", "Download failed. Check your network and GitHub connection, then retry.")
        case .release: tr("最新版 HSR 补丁的格式不受支持，请检查工具箱更新。", "The latest HSR package format is unsupported. Check for a Toolbox update.")
        case .integrity: tr("补丁文件校验失败，已停止安装。", "Patch integrity check failed. Installation stopped.")
        case .conflict: tr("同名副本或安装记录未通过验证，已保留现有文件。", "The copy or installation record could not be verified. Existing files were preserved.")
        case .incompatible: combined
            ? tr("请检查 Mac 芯片、Preview 版本及原版应用签名。", "Check your Mac chip, Preview version and original app signature.")
            : tr("当前 CrossOver 版本未经此补丁验证。", "This CrossOver version has not been verified with the patch.")
        case .busy: tr("请先退出 CrossOver 和游戏。", "Quit CrossOver and all games first.")
        case .copying, .publishing: tr("无法创建或替换副本，请检查剩余空间和目录权限。", "Could not create or replace the copy. Check free space and folder permissions.")
        case .media: tr("HSR 媒体组件安装或验证失败，请查看诊断日志。", "HSR media installation or verification failed. Check the diagnostic logs.")
        case .genshin: tr("原神 MSync 补丁验证失败，请查看诊断日志。", "Genshin MSync patch verification failed. Check the diagnostic logs.")
        case .signing: tr("副本签名失败，请查看诊断日志。", "Signing failed. Check the diagnostic logs.")
        case .verifying: tr("操作失败。请检查诊断日志。", "Operation failed. Check the diagnostic logs.")
        case .trash: tr("无法将副本移到废纸篓，请检查目录权限。", "Could not move the copy to the Trash. Check folder permissions.")
        }
    }
}

private struct HoYoCleanupSheet: View {
    let copies: [HoYoOldCopy]
    let confirm: (Set<HoYoOldCopy>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<HoYoOldCopy> = []
    @State private var ask = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("清理旧副本", "Clean Up Old Copies")).font(.title2.bold())
            Text(tr("只将勾选的单补丁副本移到废纸篓。原版、合并副本、容器和游戏都会保留。", "Only selected single-patch copies go to the Trash. Your original app, combined copy, bottles and games stay in place."))
            ForEach(copies, id: \.self) { item in
                Toggle(isOn: Binding(get: { selected.contains(item) }, set: { checked in
                    if checked { selected.insert(item) } else { selected.remove(item) }
                })) {
                    Text(item.target.path).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                }.toggleStyle(.checkbox)
            }
            HStack {
                Spacer()
                Button(tr("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("移到废纸篓", "Move to Trash")) { ask = true }.disabled(selected.isEmpty)
            }
        }
        .padding(24).frame(width: 520)
        .alert(tr("将修复副本移到废纸篓？", "Move the patched copies to the Trash?"), isPresented: $ask) {
            Button(tr("取消", "Cancel"), role: .cancel) {}
            Button(tr("移到废纸篓", "Move to Trash"), role: .destructive) { dismiss(); confirm(selected) }
        } message: { Text(selected.map(\.target.path).sorted().joined(separator: "\n")) }
    }
}
