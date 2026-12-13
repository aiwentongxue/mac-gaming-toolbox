import AppKit
#if SWIFT_PACKAGE
import MacGameToolboxCore
#endif

@MainActor
final class InstallationGuide {
    static let shared = InstallationGuide()
    private var didCheck = false
    private var isPresenting = false
    private let destination = ApplicationInstallation.destination

    func presentIfNeeded() async {
        #if !DEBUG && !SWIFT_PACKAGE
        guard !didCheck else { return }
        await presentManually()
        #endif
    }

    func presentManually() async {
        guard !isPresenting, !ProcessInfo.processInfo.arguments.contains("--unregister-appdrop-helper") else { return }
        isPresenting = true
        didCheck = true
        defer { isPresenting = false }

        let installation = await ApplicationInstallation.inspect()
        let source = installation.currentURL
        do {
            try await Task.detached(priority: .userInitiated) {
                if installation.location == .standard { try ToolboxTrust.validateCurrentApp() }
                else { _ = try ToolboxTrust.validateApp(at: source) }
            }.value
        } catch {
            DiagnosticFileLogger.write("Installation check failed: \(error)")
            let alert = NSAlert()
            alert.messageText = tr("无法验证 Mac 游戏工具箱", "Unable to verify Mac Game Toolbox")
            alert.informativeText = toolboxMessage(error)
            alert.addButton(withTitle: tr("前往下载", "Download"))
            alert.addButton(withTitle: tr("稍后处理", "Later")).keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: tr("退出应用", "Quit"))
            switch alert.runModal() {
            case .alertFirstButtonReturn: NSWorkspace.shared.open(GitHubReleaseChecker.releasesPageURL)
            case .alertThirdButtonReturn: MenuCommandCoordinator.shared.quitApplication()
            default: break
            }
            return
        }
        guard installation.location != .standard else { return }

        let alert = NSAlert()
        alert.messageText = tr("需要将 Mac 游戏工具箱安装至应用程序", "Install Mac Game Toolbox in Applications")
        var body = tr(
            "当前 Mac 游戏工具箱未安装在正确的位置，部分需要管理员权限的核心功能暂时无法使用。请将应用移至系统「应用程序」文件夹后重新启动。",
            "Mac Game Toolbox is running from the wrong location. Some features requiring administrator privileges are unavailable. Move the app to the system Applications folder and reopen it."
        )
        if [.renamed, .numberedCopy].contains(installation.location) {
            body += "\n" + tr("应用名称已更改，请使用下方的标准名称。", "The app was renamed. Use the original name shown below.")
        }
        alert.informativeText = body
        let paths = NSStackView()
        paths.orientation = .vertical
        paths.alignment = .leading
        paths.spacing = 5
        for (label, url) in [(tr("当前运行路径", "Running from"), source), (tr("正确安装路径", "Install at"), destination)] {
            let heading = NSTextField(labelWithString: label)
            heading.textColor = .secondaryLabelColor
            heading.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            let field = NSTextField(wrappingLabelWithString: url.path)
            field.lineBreakMode = .byCharWrapping
            field.isSelectable = true
            field.preferredMaxLayoutWidth = 340
            field.widthAnchor.constraint(equalToConstant: 340).isActive = true
            paths.addArrangedSubview(heading)
            paths.addArrangedSubview(field)
        }
        paths.setFrameSize(paths.fittingSize)
        alert.accessoryView = paths
        alert.addButton(withTitle: tr("移至应用程序", "Move to Applications"))
        alert.addButton(withTitle: tr("稍后处理", "Later")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: tr("退出应用", "Quit"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: await install(source: source)
        case .alertThirdButtonReturn: MenuCommandCoordinator.shared.quitApplication()
        default: break
        }
    }

    private func install(source: URL) async {
        let installer = ApplicationInstaller()
        do {
            let proposal = try await Task.detached(priority: .userInitiated) { try installer.proposal() }.value
            if let version = proposal.installedVersion {
                let alert = NSAlert()
                alert.informativeText = destination.path + "\n\n" + tr("已安装版本", "Installed version") + "  " + version +
                    "\n" + tr("当前运行版本", "Running version") + "  " + proposal.sourceVersion
                if proposal.action == .openInstalled {
                    alert.messageText = tr("已安装相同或更新的版本，是否打开？", "The same or a newer version is installed. Open it?")
                    alert.addButton(withTitle: tr("打开已安装版本", "Open Installed App"))
                } else {
                    let running = NSRunningApplication.runningApplications(withBundleIdentifier: HelperIdentity.appIdentifier)
                    guard !running.contains(where: { $0.bundleURL?.standardizedFileURL.path == destination.path && !$0.isTerminated })
                    else {
                        alert.messageText = tr("请先退出已安装的旧版本，再重试。", "Quit the installed version and try again.")
                        alert.addButton(withTitle: tr("关闭", "Close"))
                        alert.runModal()
                        return
                    }
                    alert.messageText = tr("是否替换应用程序中的旧版本？", "Replace the older version in Applications?")
                    alert.addButton(withTitle: tr("替换旧版本", "Replace Older Version")).hasDestructiveAction = true
                }
                alert.addButton(withTitle: tr("取消", "Cancel")).keyEquivalent = "\u{1b}"
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            try await installer.execute(proposal) { target in
                let config = NSWorkspace.OpenConfiguration()
                config.allowsRunningApplicationSubstitution = false
                config.createsNewApplicationInstance = proposal.action != .openInstalled
                let app = try await NSWorkspace.shared.openApplication(at: target, configuration: config)
                guard app.processIdentifier > 0, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                      !app.isTerminated, app.bundleURL?.standardizedFileURL.path == target.path,
                      app.bundleIdentifier == HelperIdentity.appIdentifier else {
                    throw ToolboxError.installation(.restart)
                }
            }
            MenuCommandCoordinator.shared.quitApplication()
        } catch {
            DiagnosticFileLogger.write("App installation failed: \(error)")
            let alert = NSAlert()
            alert.messageText = tr("无法自动安装或打开应用", "Unable to Install or Open the App Automatically")
            var folder = destination.deletingLastPathComponent()
            switch error {
            case ApplicationInstaller.Failure.unableToRestore(let backup):
                folder = backup
                alert.informativeText = tr("未能自动恢复，请在访达中检查保留的文件。", "Automatic recovery failed. Review the preserved files in Finder.") + "\n" + backup.path
            case ApplicationInstaller.Failure.unsafeTarget, ApplicationInstaller.Failure.changed:
                alert.informativeText = tr("目标应用无法验证或已更改。请先在访达中核对，避免覆盖其他文件。", "The destination could not be verified or has changed. Check it in Finder before replacing any files.")
            case let issue as ToolboxError:
                alert.informativeText = toolboxMessage(issue)
            default:
                alert.informativeText = tr("请在访达中将应用拖入系统「应用程序」文件夹，按提示授权并重新打开。", "In Finder, drag the app into the system Applications folder, approve any prompts, then reopen it.") + "\n" + destination.path
            }
            alert.addButton(withTitle: tr("在 Finder 中打开", "Show in Finder"))
            alert.addButton(withTitle: tr("取消", "Cancel")).keyEquivalent = "\u{1b}"
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([source])
                NSWorkspace.shared.open(folder)
            }
        }
    }
}

extension AppLanguage {
    static let installationTranslations: [String: [Preference: String]] = [
        "无法验证 Mac 游戏工具箱": [.traditionalChinese: "無法驗證 Mac 遊戲工具箱", .japanese: "Macゲームツールボックスを検証できません", .korean: "Mac 게임 도구 상자를 확인할 수 없음", .german: "Mac-Spiele-Toolbox konnte nicht verifiziert werden", .french: "Impossible de vérifier Boîte à outils de jeux Mac", .spanish: "No se ha podido verificar Caja de herramientas para juegos Mac", .portuguese: "Não foi possível verificar a Caixa de ferramentas de jogos para Mac"],
        "前往下载": [.traditionalChinese: "前往下載", .japanese: "ダウンロード", .korean: "다운로드", .german: "Laden", .french: "Télécharger", .spanish: "Descargar", .portuguese: "Baixar"],
        "稍后处理": [.traditionalChinese: "稍後處理", .japanese: "あとで", .korean: "나중에", .german: "Später", .french: "Plus tard", .spanish: "Más tarde", .portuguese: "Mais tarde"],
        "退出应用": [.traditionalChinese: "結束應用程式", .japanese: "終了", .korean: "종료", .german: "Beenden", .french: "Quitter", .spanish: "Salir", .portuguese: "Sair"],
        "需要将 Mac 游戏工具箱安装至应用程序": [.traditionalChinese: "需要將 Mac 遊戲工具箱安裝至「應用程式」", .japanese: "Macゲームツールボックスを「アプリケーション」にインストールしてください", .korean: "Mac 게임 도구 상자를 응용 프로그램 폴더에 설치하세요", .german: "Mac-Spiele-Toolbox unter „Programme“ installieren", .french: "Installer Boîte à outils de jeux Mac dans Applications", .spanish: "Instala Caja de herramientas para juegos Mac en Aplicaciones", .portuguese: "Instale a Caixa de ferramentas de jogos para Mac em Aplicativos"],
        "当前 Mac 游戏工具箱未安装在正确的位置，部分需要管理员权限的核心功能暂时无法使用。请将应用移至系统「应用程序」文件夹后重新启动。": [.traditionalChinese: "目前 Mac 遊戲工具箱未安裝在正確的位置，部分需要管理者權限的核心功能暫時無法使用。請將 App 移至系統「應用程式」檔案夾後重新開啟。", .japanese: "現在の場所では、管理者権限が必要な一部の機能を利用できません。アプリをシステムの「アプリケーション」フォルダに移動し、開き直してください。", .korean: "현재 위치에서는 관리자 권한이 필요한 일부 기능을 사용할 수 없습니다. 앱을 시스템의 응용 프로그램 폴더로 옮긴 후 다시 여세요.", .german: "Am aktuellen Speicherort sind einige Funktionen mit Administratorrechten nicht verfügbar. Verschiebe die App in den systemweiten Ordner „Programme“ und öffne sie erneut.", .french: "À cet emplacement, certaines fonctions nécessitant des droits d’administration sont indisponibles. Déplacez l’app dans le dossier Applications du système et rouvrez-la.", .spanish: "En esta ubicación, algunas funciones que requieren permisos de administrador no están disponibles. Traslada la app a la carpeta Aplicaciones del sistema y vuelve a abrirla.", .portuguese: "Neste local, alguns recursos que exigem privilégios de administrador estão indisponíveis. Mova o app para a pasta Aplicativos do sistema e abra-o novamente."],
        "应用名称已更改，请使用下方的标准名称。": [.traditionalChinese: "應用程式名稱已更改，請使用下方的標準名稱。", .japanese: "アプリ名が変更されています。下記の元の名前を使ってください。", .korean: "앱 이름이 변경되었습니다. 아래의 원래 이름을 사용하세요.", .german: "Die App wurde umbenannt. Verwende den unten angegebenen Originalnamen.", .french: "L’app a été renommée. Utilisez le nom d’origine indiqué ci-dessous.", .spanish: "Se ha cambiado el nombre de la app. Usa el nombre original que aparece abajo.", .portuguese: "O nome do app foi alterado. Use o nome original indicado abaixo."],
        "当前运行路径": [.traditionalChinese: "目前執行路徑", .japanese: "現在の起動場所", .korean: "현재 실행 경로", .german: "Aktueller Pfad", .french: "Emplacement actuel", .spanish: "Ruta actual", .portuguese: "Caminho atual"],
        "正确安装路径": [.traditionalChinese: "正確安裝路徑", .japanese: "正しいインストール先", .korean: "올바른 설치 경로", .german: "Installationspfad", .french: "Chemin d’installation", .spanish: "Ruta de instalación", .portuguese: "Local de instalação"],
        "移至应用程序": [.traditionalChinese: "移至「應用程式」", .japanese: "「アプリケーション」に移動", .korean: "응용 프로그램으로 이동", .german: "Nach „Programme“ bewegen", .french: "Déplacer vers Applications", .spanish: "Trasladar a Aplicaciones", .portuguese: "Mover para Aplicativos"],
        "已安装版本": [.traditionalChinese: "已安裝版本", .japanese: "インストール済みのバージョン", .korean: "설치된 버전", .german: "Installierte Version", .french: "Version installée", .spanish: "Versión instalada", .portuguese: "Versão instalada"],
        "当前运行版本": [.traditionalChinese: "目前執行版本", .japanese: "起動中のバージョン", .korean: "실행 중인 버전", .german: "Laufende Version", .french: "Version en cours d’utilisation", .spanish: "Versión en ejecución", .portuguese: "Versão em execução"],
        "已安装相同或更新的版本，是否打开？": [.traditionalChinese: "已安裝相同或更新的版本，要開啟嗎？", .japanese: "同じか新しいバージョンがインストール済みです。開きますか？", .korean: "이미 동일하거나 더 최신 버전이 설치되어 있습니다. 여시겠습니까?", .german: "Diese oder eine neuere Version ist bereits installiert. Öffnen?", .french: "La même version ou une version plus récente est déjà installée. L’ouvrir ?", .spanish: "Ya está instalada la misma versión o una más reciente. ¿Quieres abrirla?", .portuguese: "A mesma versão ou uma mais recente já está instalada. Deseja abri-la?"],
        "打开已安装版本": [.traditionalChinese: "開啟已安裝版本", .japanese: "インストール済みのアプリを開く", .korean: "설치된 버전 열기", .german: "Installierte App öffnen", .french: "Ouvrir la version installée", .spanish: "Abrir versión instalada", .portuguese: "Abrir versão instalada"],
        "请先退出已安装的旧版本，再重试。": [.traditionalChinese: "請先結束已安裝的舊版本，再重試。", .japanese: "インストール済みの旧バージョンを終了し、やり直してください。", .korean: "설치된 이전 버전을 종료한 후 다시 시도하세요.", .german: "Beende die installierte Version und versuche es erneut.", .french: "Quittez la version installée et réessayez.", .spanish: "Cierra la versión instalada y vuelve a intentarlo.", .portuguese: "Feche a versão instalada e tente novamente."],
        "是否替换应用程序中的旧版本？": [.traditionalChinese: "要取代「應用程式」中的舊版本嗎？", .japanese: "「アプリケーション」にある旧バージョンを置き換えますか？", .korean: "응용 프로그램 폴더의 이전 버전을 교체하시겠습니까?", .german: "Ältere Version unter „Programme“ ersetzen ?", .french: "Remplacer l’ancienne version dans Applications ?", .spanish: "¿Reemplazar la versión anterior de Aplicaciones?", .portuguese: "Substituir a versão anterior na pasta Aplicativos?"],
        "替换旧版本": [.traditionalChinese: "取代舊版本", .japanese: "旧バージョンを置き換える", .korean: "이전 버전 교체", .german: "Ältere Version ersetzen", .french: "Remplacer l’ancienne version", .spanish: "Reemplazar versión anterior", .portuguese: "Substituir versão anterior"],
        "无法自动安装或打开应用": [.traditionalChinese: "無法自動安裝或開啟應用程式", .japanese: "アプリを自動的にインストールまたは起動できません", .korean: "앱을 자동으로 설치하거나 열 수 없음", .german: "App kann nicht automatisch installiert oder geöffnet werden", .french: "Impossible d’installer ou d’ouvrir l’app automatiquement", .spanish: "No se puede instalar o abrir la app automáticamente", .portuguese: "Não foi possível instalar ou abrir o app automaticamente"],
        "未能自动恢复，请在访达中检查保留的文件。": [.traditionalChinese: "未能自動還原，請在 Finder 中檢查保留的檔案。", .japanese: "自動復元に失敗しました。Finderで保管されたファイルを確認してください。", .korean: "자동으로 복구할 수 없습니다. Finder에서 보존된 파일을 확인하세요.", .german: "Automatische Wiederherstellung fehlgeschlagen. Prüfe die aufbewahrten Dateien im Finder.", .french: "La restauration automatique a échoué. Vérifiez les fichiers conservés dans le Finder.", .spanish: "Ha fallado la restauración automática. Revisa los archivos conservados en el Finder.", .portuguese: "A restauração automática falhou. Verifique os arquivos preservados no Finder."],
        "目标应用无法验证或已更改。请先在访达中核对，避免覆盖其他文件。": [.traditionalChinese: "目標應用程式無法驗證或已更改。請先在 Finder 中核對，避免覆寫其他檔案。", .japanese: "インストール先を検証できないか、変更されています。ほかのファイルを上書きしないよう、Finderで確認してください。", .korean: "대상 앱을 확인할 수 없거나 앱이 변경되었습니다. 다른 파일을 덮어쓰지 않도록 Finder에서 확인하세요.", .german: "Das Ziel konnte nicht verifiziert werden oder wurde verändert. Prüfe es im Finder, bevor du Dateien ersetzt.", .french: "La destination a changé ou n’a pas pu être vérifiée. Vérifiez-la dans le Finder avant de remplacer des fichiers.", .spanish: "El destino ha cambiado o no se ha podido verificar. Revísalo en el Finder antes de reemplazar archivos.", .portuguese: "O destino foi alterado ou não pôde ser verificado. Confira no Finder antes de substituir arquivos."],
        "请在访达中将应用拖入系统「应用程序」文件夹，按提示授权并重新打开。": [.traditionalChinese: "請在 Finder 中將 App 拖入系統「應用程式」檔案夾，依提示授權並重新開啟。", .japanese: "Finderでアプリをシステムの「アプリケーション」フォルダにドラッグし、画面の指示に従って認証してから開き直してください。", .korean: "Finder에서 앱을 시스템의 응용 프로그램 폴더로 드래그하고 안내에 따라 승인한 후 다시 여세요.", .german: "Ziehe die App im Finder in den systemweiten Ordner „Programme“, bestätige die Berechtigungsanfrage und öffne die App erneut.", .french: "Dans le Finder, faites glisser l’app dans le dossier Applications du système, autorisez l’opération si nécessaire, puis rouvrez l’app.", .spanish: "En el Finder, arrastra la app a la carpeta Aplicaciones del sistema, concede los permisos solicitados y vuelve a abrirla.", .portuguese: "No Finder, arraste o app para a pasta Aplicativos do sistema, autorize a operação se solicitado e abra-o novamente."],
    ]
}
