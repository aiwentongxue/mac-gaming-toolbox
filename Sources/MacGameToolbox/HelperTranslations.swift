extension AppLanguage {
    static let helperTranslations: [String: [Preference: String]] = [
        "请先将 Mac 游戏工具箱安装至系统“应用程序”文件夹，再从那里打开。": [
            .traditionalChinese: "請先將 Mac 遊戲工具箱安裝至系統的「應用程式」檔案夾，再從該處開啟。",
            .japanese: "Macゲームツールボックスをシステムの「アプリケーション」フォルダにインストールし、そこから開いてください。",
            .korean: "Mac 게임 도구 상자를 시스템의 ‘응용 프로그램’ 폴더에 설치한 다음 해당 폴더에서 여세요.",
            .german: "Installieren Sie die Mac-Spiele-Toolbox im Ordner „Programme“ des Systems und öffnen Sie sie von dort.",
            .french: "Installez la Boîte à outils de jeux Mac dans le dossier Applications du système, puis ouvrez-la depuis ce dossier.",
            .spanish: "Instala la Caja de herramientas para juegos Mac en la carpeta Aplicaciones del sistema y ábrela desde allí.",
            .portuguese: "Instale a Caixa de ferramentas de jogos para Mac na pasta Aplicativos do sistema e abra o app por lá."
        ],
        "应用文件不完整，请重新下载并安装。": [
            .traditionalChinese: "應用程式檔案不完整，請重新下載並安裝。",
            .japanese: "アプリのファイルが不足しています。もう一度ダウンロードしてインストールしてください。",
            .korean: "앱 파일이 불완전합니다. 앱을 다시 다운로드하여 설치하세요.",
            .german: "Die App ist unvollständig. Laden Sie sie erneut herunter und installieren Sie sie.",
            .french: "L’app est incomplète. Téléchargez-la et installez-la à nouveau.",
            .spanish: "La app está incompleta. Vuelve a descargarla e instalarla.",
            .portuguese: "O app está incompleto. Baixe e instale o app novamente."
        ],
        "缺少内置辅助服务，请重新下载安装包。": [
            .traditionalChinese: "缺少內建的輔助服務，請重新下載安裝套件。",
            .japanese: "付属のヘルパーが見つかりません。インストーラを再度ダウンロードしてください。",
            .korean: "내장 보조 서비스가 없습니다. 설치 파일을 다시 다운로드하세요.",
            .german: "Der mitgelieferte Hilfsdienst fehlt. Laden Sie das Installationspaket erneut herunter.",
            .french: "Le service auxiliaire intégré est introuvable. Téléchargez à nouveau le programme d’installation.",
            .spanish: "Falta el servicio auxiliar integrado. Vuelve a descargar el instalador.",
            .portuguese: "O serviço auxiliar integrado não foi encontrado. Baixe o instalador novamente."
        ],
        "辅助服务文件不可执行，请重新安装应用。": [
            .traditionalChinese: "無法執行輔助服務檔案，請重新安裝應用程式。",
            .japanese: "ヘルパーのファイルを実行できません。アプリを再インストールしてください。",
            .korean: "보조 서비스 파일을 실행할 수 없습니다. 앱을 다시 설치하세요.",
            .german: "Die Datei des Hilfsdiensts ist nicht ausführbar. Installieren Sie die App erneut.",
            .french: "Le fichier du service auxiliaire ne peut pas être exécuté. Réinstallez l’app.",
            .spanish: "No se puede ejecutar el archivo del servicio auxiliar. Vuelve a instalar la app.",
            .portuguese: "Não foi possível executar o arquivo do serviço auxiliar. Reinstale o app."
        ],
        "应用或辅助服务签名验证失败，请从官方发布页重新下载。": [
            .traditionalChinese: "無法驗證應用程式或輔助服務的簽章。請從官方發布頁面重新下載。",
            .japanese: "アプリまたはヘルパーの署名を検証できません。公式のリリースページから再度ダウンロードしてください。",
            .korean: "앱 또는 보조 서비스의 서명을 확인할 수 없습니다. 공식 릴리스 페이지에서 다시 다운로드하세요.",
            .german: "Die Signatur der App oder des Hilfsdiensts konnte nicht geprüft werden. Laden Sie die App erneut von der offiziellen Release-Seite herunter.",
            .french: "Impossible de vérifier la signature de l’app ou du service auxiliaire. Téléchargez à nouveau l’app depuis la page officielle des versions.",
            .spanish: "No se pudo verificar la firma de la app o del servicio auxiliar. Vuelve a descargar la app desde la página oficial de versiones.",
            .portuguese: "Não foi possível verificar a assinatura do app ou do serviço auxiliar. Baixe o app novamente na página oficial de versões."
        ],
        "安装路径异常，请检查符号链接及文件权限。": [
            .traditionalChinese: "安裝路徑異常。請檢查符號連結和檔案權限。",
            .japanese: "インストール先のパスに問題があります。シンボリックリンクとファイルのアクセス権を確認してください。",
            .korean: "설치 경로에 문제가 있습니다. 심볼릭 링크와 파일 권한을 확인하세요.",
            .german: "Der Installationspfad ist ungültig. Prüfen Sie symbolische Links und Dateiberechtigungen.",
            .french: "Le chemin d’installation est incorrect. Vérifiez les liens symboliques et les autorisations des fichiers.",
            .spanish: "La ruta de instalación no es válida. Revisa los enlaces simbólicos y los permisos de los archivos.",
            .portuguese: "O caminho de instalação é inválido. Verifique os links simbólicos e as permissões dos arquivos."
        ],
        "尚未安装辅助服务。首次使用特权功能时将请求授权。": [
            .traditionalChinese: "尚未安裝輔助服務。首次使用需要特殊權限的功能時，系統會要求授權。",
            .japanese: "ヘルパーは未インストールです。管理者権限が必要な機能を初めて使うときに認証を求められます。",
            .korean: "보조 서비스가 설치되지 않았습니다. 관리자 권한이 필요한 기능을 처음 사용할 때 인증을 요청합니다.",
            .german: "Der Hilfsdienst ist noch nicht installiert. Bei der ersten Aktion mit Administratorrechten werden Sie um Erlaubnis gebeten.",
            .french: "Le service auxiliaire n’est pas encore installé. Une autorisation sera demandée à la première utilisation d’une fonction nécessitant des droits d’administrateur.",
            .spanish: "El servicio auxiliar aún no está instalado. Se pedirá autorización la primera vez que uses una función que requiera privilegios de administrador.",
            .portuguese: "O serviço auxiliar ainda não está instalado. Uma autorização será solicitada na primeira vez que você usar um recurso que exija privilégios de administrador."
        ],
        "辅助服务文件权限异常，请修复核心功能。": [
            .traditionalChinese: "輔助服務檔案的權限異常。請選擇「修復核心功能」。",
            .japanese: "ヘルパーのファイルのアクセス権が正しくありません。「コア機能を修復」を実行してください。",
            .korean: "보조 서비스 파일의 권한이 올바르지 않습니다. ‘핵심 기능 복구’를 실행하세요.",
            .german: "Die Dateiberechtigungen des Hilfsdiensts sind falsch. Wählen Sie „Kernfunktionen reparieren“.",
            .french: "Les autorisations du fichier du service auxiliaire sont incorrectes. Sélectionnez « Réparer les fonctions principales ».",
            .spanish: "Los permisos del archivo del servicio auxiliar son incorrectos. Selecciona «Reparar funciones principales».",
            .portuguese: "As permissões do arquivo do serviço auxiliar estão incorretas. Selecione “Reparar funções principais”."
        ],
        "辅助服务安装失败，请导出诊断日志查看详情。": [
            .traditionalChinese: "輔助服務安裝失敗。請輸出診斷日誌以查看詳細資訊。",
            .japanese: "ヘルパーのインストールに失敗しました。診断ログを書き出して詳細を確認してください。",
            .korean: "보조 서비스 설치에 실패했습니다. 진단 로그를 내보내 자세한 내용을 확인하세요.",
            .german: "Der Hilfsdienst konnte nicht installiert werden. Exportieren Sie das Diagnoseprotokoll, um Details zu sehen.",
            .french: "Échec de l’installation du service auxiliaire. Exportez les diagnostics pour en savoir plus.",
            .spanish: "No se pudo instalar el servicio auxiliar. Exporta los diagnósticos para ver los detalles.",
            .portuguese: "Falha ao instalar o serviço auxiliar. Exporte os diagnósticos para ver os detalhes."
        ],
        "系统辅助服务未正确注册，请修复核心功能。": [
            .traditionalChinese: "系統輔助服務未正確註冊。請選擇「修復核心功能」。",
            .japanese: "システムヘルパーが正しく登録されていません。「コア機能を修復」を実行してください。",
            .korean: "시스템 보조 서비스가 올바르게 등록되지 않았습니다. ‘핵심 기능 복구’를 실행하세요.",
            .german: "Der Systemhilfsdienst ist nicht korrekt registriert. Wählen Sie „Kernfunktionen reparieren“.",
            .french: "Le service auxiliaire est mal enregistré dans le système. Sélectionnez « Réparer les fonctions principales ».",
            .spanish: "El servicio auxiliar no está bien registrado en el sistema. Selecciona «Reparar funciones principales».",
            .portuguese: "O serviço auxiliar não foi registrado corretamente no sistema. Selecione “Reparar funções principais”."
        ],
        "无法连接辅助服务，请尝试修复核心功能。": [
            .traditionalChinese: "無法連接輔助服務。請嘗試「修復核心功能」。",
            .japanese: "ヘルパーに接続できません。「コア機能を修復」をお試しください。",
            .korean: "보조 서비스에 연결할 수 없습니다. ‘핵심 기능 복구’를 실행해 보세요.",
            .german: "Keine Verbindung zum Hilfsdienst. Versuchen Sie es mit „Kernfunktionen reparieren“.",
            .french: "Connexion au service auxiliaire impossible. Essayez « Réparer les fonctions principales ».",
            .spanish: "No se pudo conectar con el servicio auxiliar. Prueba «Reparar funciones principales».",
            .portuguese: "Não foi possível conectar ao serviço auxiliar. Tente “Reparar funções principais”."
        ],
        "辅助服务已安装，但未能正常响应。请修复核心功能。": [
            .traditionalChinese: "輔助服務已安裝，但未正常回應。請選擇「修復核心功能」。",
            .japanese: "ヘルパーはインストールされていますが、正常に応答しません。「コア機能を修復」を実行してください。",
            .korean: "보조 서비스가 설치되어 있지만 정상적으로 응답하지 않습니다. ‘핵심 기능 복구’를 실행하세요.",
            .german: "Der installierte Hilfsdienst antwortet nicht korrekt. Wählen Sie „Kernfunktionen reparieren“.",
            .french: "Le service auxiliaire installé ne répond pas correctement. Sélectionnez « Réparer les fonctions principales ».",
            .spanish: "El servicio auxiliar está instalado, pero no responde correctamente. Selecciona «Reparar funciones principales».",
            .portuguese: "O serviço auxiliar está instalado, mas não responde corretamente. Selecione “Reparar funções principais”."
        ],
        "辅助服务版本不匹配，请修复核心功能以更新。": [
            .traditionalChinese: "輔助服務版本不符。請選擇「修復核心功能」以更新。",
            .japanese: "ヘルパーのバージョンが一致しません。「コア機能を修復」を実行して更新してください。",
            .korean: "보조 서비스 버전이 일치하지 않습니다. ‘핵심 기능 복구’를 실행하여 업데이트하세요.",
            .german: "Die Version des Hilfsdiensts passt nicht zur App. Wählen Sie „Kernfunktionen reparieren“, um ihn zu aktualisieren.",
            .french: "La version du service auxiliaire est incompatible. Sélectionnez « Réparer les fonctions principales » pour le mettre à jour.",
            .spanish: "La versión del servicio auxiliar no coincide. Selecciona «Reparar funciones principales» para actualizarlo.",
            .portuguese: "A versão do serviço auxiliar é incompatível. Selecione “Reparar funções principais” para atualizá-lo."
        ],
        "应用文件已变更，请退出并重新打开应用。": [
            .traditionalChinese: "應用程式檔案已變更。請結束並重新開啟應用程式。",
            .japanese: "アプリのファイルが変更されました。アプリを終了し、開き直してください。",
            .korean: "앱 파일이 변경되었습니다. 앱을 종료한 다음 다시 여세요.",
            .german: "Die App-Dateien wurden geändert. Beenden Sie die App und öffnen Sie sie erneut.",
            .french: "Les fichiers de l’app ont changé. Quittez l’app et ouvrez-la à nouveau.",
            .spanish: "Los archivos de la app han cambiado. Sal de la app y vuelve a abrirla.",
            .portuguese: "Os arquivos do app foram alterados. Encerre o app e abra-o novamente."
        ],
        "辅助服务响应超时，请检查操作结果后再试。": [
            .traditionalChinese: "等待輔助服務回應逾時。請先確認操作結果再重試。",
            .japanese: "ヘルパーの応答がタイムアウトしました。操作結果を確認してから再試行してください。",
            .korean: "보조 서비스 응답 시간이 초과되었습니다. 작업 결과를 확인한 후 다시 시도하세요.",
            .german: "Die Antwortzeit des Hilfsdiensts wurde überschritten. Prüfen Sie das Ergebnis vor einem erneuten Versuch.",
            .french: "Le délai de réponse du service auxiliaire est dépassé. Vérifiez le résultat avant de réessayer.",
            .spanish: "Se agotó el tiempo de espera del servicio auxiliar. Comprueba el resultado antes de volver a intentarlo.",
            .portuguese: "O tempo de espera pela resposta do serviço auxiliar se esgotou. Confira o resultado antes de tentar novamente."
        ],
        "连接中断，操作结果未知。请先检查实际状态。": [
            .traditionalChinese: "連線中斷，操作結果不明。請先確認目前狀態。",
            .japanese: "接続が切れたため、操作結果が不明です。まず現在の状態を確認してください。",
            .korean: "연결이 끊어져 작업 결과를 알 수 없습니다. 먼저 현재 상태를 확인하세요.",
            .german: "Verbindung unterbrochen. Das Ergebnis ist unbekannt. Prüfen Sie zuerst den aktuellen Zustand.",
            .french: "La connexion a été interrompue. Le résultat de l’opération est inconnu. Vérifiez d’abord l’état actuel.",
            .spanish: "Se perdió la conexión y se desconoce el resultado de la operación. Comprueba primero el estado actual.",
            .portuguese: "A conexão foi interrompida e o resultado da operação é desconhecido. Verifique primeiro o estado atual."
        ],
        "辅助服务恢复未完成，请重新打开应用并修复核心功能。": [
            .traditionalChinese: "輔助服務尚未復原。請重新開啟應用程式並選擇「修復核心功能」。",
            .japanese: "ヘルパーの復旧が完了していません。アプリを開き直し、「コア機能を修復」を実行してください。",
            .korean: "보조 서비스 복원이 완료되지 않았습니다. 앱을 다시 열고 ‘핵심 기능 복구’를 실행하세요.",
            .german: "Der Hilfsdienst wurde nicht vollständig wiederhergestellt. Öffnen Sie die App erneut und wählen Sie „Kernfunktionen reparieren“.",
            .french: "La restauration du service auxiliaire est incomplète. Rouvrez l’app et sélectionnez « Réparer les fonctions principales ».",
            .spanish: "La recuperación del servicio auxiliar no ha terminado. Vuelve a abrir la app y selecciona «Reparar funciones principales».",
            .portuguese: "A restauração do serviço auxiliar não foi concluída. Reabra o app e selecione “Reparar funções principais”."
        ],
        "无法读取辅助服务状态，请检查权限并导出诊断日志。": [
            .traditionalChinese: "無法讀取輔助服務狀態。請檢查權限並輸出診斷日誌。",
            .japanese: "ヘルパーの状態を取得できません。アクセス権を確認し、診断ログを書き出してください。",
            .korean: "보조 서비스 상태를 읽을 수 없습니다. 권한을 확인하고 진단 로그를 내보내세요.",
            .german: "Der Status des Hilfsdiensts kann nicht gelesen werden. Prüfen Sie die Berechtigungen und exportieren Sie das Diagnoseprotokoll.",
            .french: "Impossible de lire l’état du service auxiliaire. Vérifiez les autorisations et exportez les diagnostics.",
            .spanish: "No se puede consultar el estado del servicio auxiliar. Revisa los permisos y exporta los diagnósticos.",
            .portuguese: "Não foi possível consultar o estado do serviço auxiliar. Verifique as permissões e exporte os diagnósticos."
        ],
        "iOS 设备功能需要完整的 Xcode。请在 Xcode 设置的位置中选择命令行工具。": [
            .traditionalChinese: "iOS 裝置功能需要完整的 Xcode。請在 Xcode 的 Settings > Locations 中選擇 Command Line Tools。",
            .japanese: "iOSデバイスの機能には完全版のXcodeが必要です。Xcodeの「Settings」>「Locations」で「Command Line Tools」を選択してください。",
            .korean: "iOS 기기 기능을 사용하려면 Xcode 전체 버전이 필요합니다. Xcode의 Settings > Locations에서 Command Line Tools를 선택하세요.",
            .german: "Für iOS-Geräte ist die vollständige Xcode-App erforderlich. Wählen Sie in Xcode unter „Settings“ > „Locations“ die „Command Line Tools“ aus.",
            .french: "Les fonctions pour appareils iOS nécessitent la version complète de Xcode. Dans Xcode, choisissez « Command Line Tools » sous « Settings » > « Locations ».",
            .spanish: "Las funciones para dispositivos iOS requieren la versión completa de Xcode. En Xcode, selecciona «Command Line Tools» en «Settings» > «Locations».",
            .portuguese: "Os recursos para dispositivos iOS exigem a versão completa do Xcode. No Xcode, selecione “Command Line Tools” em “Settings” > “Locations”."
        ],
        "已取消管理员授权": [
            .traditionalChinese: "已取消管理員授權",
            .japanese: "管理者認証がキャンセルされました",
            .korean: "관리자 인증이 취소되었습니다",
            .german: "Administratorfreigabe abgebrochen",
            .french: "Autorisation administrateur annulée",
            .spanish: "Se canceló la autorización de administrador",
            .portuguese: "Autorização de administrador cancelada"
        ],
        "正在修复核心功能": [
            .traditionalChinese: "正在修復核心功能",
            .japanese: "コア機能を修復中",
            .korean: "핵심 기능 복구 중",
            .german: "Kernfunktionen werden repariert",
            .french: "Réparation des fonctions principales en cours",
            .spanish: "Reparando funciones principales",
            .portuguese: "Reparando funções principais"
        ],
        "核心功能已修复": [
            .traditionalChinese: "核心功能已修復",
            .japanese: "コア機能を修復しました",
            .korean: "핵심 기능이 복구되었습니다",
            .german: "Kernfunktionen wurden repariert",
            .french: "Les fonctions principales ont été réparées",
            .spanish: "Se repararon las funciones principales",
            .portuguese: "As funções principais foram reparadas"
        ]
    ]
}
