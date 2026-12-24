import SwiftUI

struct ChangelogView: View {
    @EnvironmentObject private var localization: LocalizationController

    private struct Release: Identifiable {
        let version: String
        let entries: [String]
        var id: String { version }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            ForEach(releases) { release in
                VStack(alignment: .leading, spacing: 12) {
                    Text(release.version)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(release.entries.enumerated()), id: \.offset) { _, entry in
                        Text(entry)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                        Divider()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityIdentifier("about.changelog")
    }

    private var releases: [Release] {
        [
            Release(version: "4.0.13", entries: [
                tr("HoYoGames 启动帮助支持 CrossOver Preview 20261223（27.0.0.41531），可单独或合并安装原神 MSync 传送修复和星铁过场动画修复。", "HoYoGames Launch Assistant supports CrossOver Preview 20261223 (27.0.0.41531). Install the Genshin Impact MSync teleport fix and Star Rail cutscene fix individually or together.")
            ]),
            Release(version: "4.0.12", entries: [
                tr("HoYoGames 新增「安装所有补丁」，在同一份 CrossOver Preview 副本中修复原神传送和星铁过场动画。安装成功后，可选择将旧的单补丁副本移到废纸篓。", "Install All Patches in HoYoGames fixes Genshin teleports and Star Rail cutscenes in one CrossOver Preview copy. After installation you can move selected single-patch copies to the Trash."),
                tr("修复安装所有补丁时可能发生的闪退。安装中断后，再次进入 HoYoGames 会清理未完成的临时副本。", "Fixed a crash when installing all patches. After an interruption, incomplete temporary copies are cleaned up the next time you open HoYoGames."),
                tr("HSR 补丁改为安装或重新安装时下载最新正式版，使用后自动删除压缩包。查看状态、打开、诊断和移除副本均可离线完成。", "The latest stable HSR patch downloads only on install or reinstall. The archive is deleted after use. Checking status, opening, diagnosing and removing copies work offline."),
                tr("HoYoGames 启动帮助新增原神 MSync 传送修复，可创建、打开和移除 CrossOver Preview 修复副本。", "HoYoGames Launch Assistant now lets you create, open and remove a CrossOver Preview copy that fixes Genshin Impact teleport issues with MSync."),
                tr("工具箱可识别被禁用的辅助服务。确认修复后，一次授权即可重新启用和注册服务，并验证版本和 XPC 通信。", "Toolbox detects a disabled helper. Confirm repair to re-enable and register it with one authorization, then verify its version and XPC connection."),
                tr("诊断日志记录辅助服务的禁用、启用和注册结果，并为注册错误 5 提供排查建议。", "Diagnostics record the helper’s disabled state, re-enablement and registration results, with guidance for registration error 5."),
                tr("更新 PC 原神教程，新增 PC 星布谷地教程，移除 PC 鸣潮和 MetalFrame 插帧教程。", "Updated the Genshin Impact PC guide, added Petit Planet for PC and removed the Wuthering Waves PC and MetalFrame frame generation guides.")
            ]),
            Release(version: "4.0.11", entries: [
                tr("从安装镜像或其他位置运行时，可按提示安装到系统“应用程序”文件夹。", "When launched from a disk image or another location, the app offers to install itself in the system Applications folder."),
                tr("修复核心功能前先检查安装状态，修复后验证辅助服务是否正常响应，减少重复授权。", "Core feature repair checks the installation first, verifies the helper response afterwards, and reduces repeated authorization prompts."),
                tr("诊断日志新增安装和服务状态，隐藏敏感信息。iOS MetalHUD 缺少 Xcode 工具时会提示解决方法。", "Diagnostics now include installation and service status and redact sensitive data. iOS MetalHUD offers help when Xcode tools are missing.")
            ]),
            Release(version: "4.0.10", entries: [
                tr("HoYoGames 启动帮助内置的 HSR Media Patch 已更新至 1.2.0，支持修复 CrossOver Preview 20261211（27.0.0.41428）下的高分辨率过场动画黑屏", "HoYoGames Launch Assistant now includes HSR Media Patch 1.2.0 to fix black screens in high-resolution cutscenes on CrossOver Preview 20261211 (27.0.0.41428)"),
                tr("修复存在多份安装备份时，HSR 诊断日志可能显示无备份的问题", "Fixed an issue where the HSR diagnostic log could report no backups when multiple installation backups existed")
            ]),
            Release(version: "4.0.9", entries: [
                tr("HoYoGames 启动帮助新增《星布谷地》的临时 hosts 支持", "Added temporary hosts support for Petit Planet in HoYoGames Launch Assistant")
            ]),
            Release(version: "4.0.8", entries: [
                tr("HoYoGames 启动帮助内置 HSR Media Patch 1.1.0，支持 CrossOver Preview 20261111（27.0.0.41303）的高分辨率过场动画黑屏修复", "HoYoGames Launch Assistant now includes HSR Media Patch 1.1.0 to fix black screens in high-resolution cutscenes on CrossOver Preview 20261111 (27.0.0.41303)"),
                tr("HSR 修复现将完整诊断结果保存到日志目录", "The HSR fix now saves the full diagnosis to its log folder")
            ]),
            Release(version: "4.0.7", entries: [
                tr("内置 ClickFlow 更新至 1.0.3，新增 OJD 系统虚拟手柄，支持原生 Mac 与 PlayCover 游戏的组合宏", "Updated built-in ClickFlow to 1.0.3 with OJD virtual controller macros for native Mac and PlayCover games"),
                tr("组合宏可单独选择 OJD 或 XInput 输出，支持实体手柄混合输入，并兼容旧宏", "Combined macros can choose OJD or XInput output individually, mix physical controller input, and open older macros"),
                tr("HoYoGames 启动帮助新增 HSR 过场动画黑屏修复，可安装、打开和恢复 CrossOver 安全副本", "Added the HSR cutscene black screen fix to HoYoGames Launch Assistant, with safe CrossOver copy installation, launch, and restore"),
                tr("新功能与操作状态支持九种语言，HSR 修复补丁随应用内置", "Localized new features and operation states in nine languages and bundled the HSR patch with the app")
            ]),
            Release(version: "4.0.6", entries: [
                tr("修复目标目录含 .DS_Store 等原有文件时无法挂载的问题，恢复 3.2.1 的目录挂载兼容性", "Fixed mounting into directories containing .DS_Store or other existing files, restoring 3.2.1 compatibility"),
                tr("挂载保留目标目录原有文件，确认界面说明临时遮盖与卸载后恢复的行为", "Mounting preserves existing destination files; confirmation explains that they are hidden until unmounting"),
                tr("修复自动恢复反复显示读取状态、禁用操作按钮的问题，后台扫描不再打断手动操作", "Fixed recurring loading indicators and disabled actions during automatic restoration; background scans no longer interrupt manual actions"),
                tr("没有挂载记录时跳过后台扫描，已在目标路径的磁盘不再重复进入操作状态", "Skip background scans without mount records and avoid repeated busy states for volumes already at their destination")
            ]),
            Release(version: "4.0.5", entries: [
                tr("明确 ClickFlow、AppDrop 与工具箱设置的归属，将工具箱设置固定在侧边栏底部", "Clarified ClickFlow, AppDrop, and toolbox settings, with toolbox settings pinned below the sidebar"),
                tr("进入手动选择时自动读取进程，刷新保留列表及有效勾选，支持读取失败后重试", "Manual process selection now loads automatically, preserves the list and valid selections during refresh, and supports retrying failed reads"),
                tr("进程列表与 MetalHUD 设备区随窗口大小伸缩，底部操作按钮始终可见", "Process and MetalHUD device lists now adapt to the window while keeping their action buttons visible"),
                tr("优化小窗口下的工具栏、设备选择与启动参数编辑布局", "Improved toolbars, device selection, and launch-argument editing in smaller windows"),
                tr("HoYoGames 单独分组展示 SteamDeck 主机名切换，明确当前名称状态与操作", "Separated SteamDeck hostname switching in HoYoGames and clarified its current state and actions"),
                tr("更新 Mac 玩 PC 原神详细教程链接", "Updated the detailed Mac PC Genshin Impact tutorial link")
            ]),
            Release(version: "4.0.4", entries: [
                tr("同步 AppDrop 1.0.5 价格走势图，新增 3、6、12 个月及全部范围", "Synced the AppDrop 1.0.5 price chart with 3-, 6-, and 12-month ranges and all recorded history"),
                tr("新增价格悬停提示、阶梯面积图、本机记录起始日期与历史低价次数统计", "Added price tooltips, a stepped area chart, the local history start date, and historical-low period counts"),
                tr("完善价格时间边界、币种隔离与九语言图表文案，保留已有价格历史", "Improved price timeline boundaries, currency isolation, and chart text in nine languages while preserving existing history"),
                tr("教程导航新增工具箱系列、Switch 移植、塞尔达、MetalFrame 与 GalGame 教程", "Added toolbox series, Switch ports, Zelda, MetalFrame, and GalGame guides to the Tutorial Hub")
            ]),
            Release(version: "4.0.3", entries: [
                tr("将批量挂载及恢复按钮移到可用磁盘列表下方，勾选数量与执行入口集中显示", "Moved batch mount and restore buttons below the volume list, keeping selection counts and actions together"),
                tr("批量模式右侧显示挂载路径配置，提示尚未设置路径的卷数量", "Batch mode now shows path configuration on the right and identifies volumes that still need a destination"),
                tr("MetalHUD 支持从访达拖入 .app 添加最近使用的 App，兼容 Steam 等自定义目录", "MetalHUD now accepts .app files dragged from Finder, including games in Steam and other custom folders"),
                tr("添加 MetalHUD 快捷方式不再自动打开应用，仅点击卡片右上角启动按钮才启动", "Adding a MetalHUD shortcut no longer launches the app; use the play button at the top right of its card"),
                tr("保留磁盘 UUID 识别、路径校验、操作互斥与失败回滚修复", "Retained volume UUID matching, path validation, operation locking, and rollback fixes")
            ]),
            Release(version: "4.0.2", entries: [
                tr("修复磁盘列表选择与详情不同步，单盘操作明确绑定当前磁盘，批量操作提供独立清单", "Fixed mismatched volume selection and details; single-volume actions now target the displayed volume, with a separate batch operation list"),
                tr("磁盘预设按 UUID 识别，完善路径校验、操作互斥、状态刷新和失败回滚", "Volume presets now use UUIDs, with improved path validation, operation locking, state refresh, and rollback"),
                tr("修复后台助手通知显示系统占位图标的问题，统一使用工具箱图标", "Fixed the background helper's placeholder notification icon by sharing the toolbox app icon"),
                tr("修复 AppDrop 详情页价格曲线空白和立即检查导致崩溃的问题", "Fixed missing AppDrop price-history charts and crashes when checking an app from its detail page"),
                tr("区分工具箱与后台助手通知权限，支持前台通知和测试通知", "Added separate toolbox and helper notification permissions, foreground presentation, and test notifications"),
                tr("成功核实价格后合并补发仍有效的漏发降价，避免重复提醒", "Retry missed, still-valid price drops in one summary after successful price verification without repeated alerts"),
                tr("完善 AppDrop 九种语言适配，覆盖设置、价格详情、导入导出与降价通知", "Completed AppDrop localization in nine languages, including settings, price details, import and export, and price-drop notifications"),
                tr("修复部分语言显示内部文本键的问题，并完善缺失翻译的逐项回退", "Fixed internal localization keys appearing in some languages and added per-string translation fallback"),
                tr("修复非简体中文下进入或离开更新日志与关于页面时侧栏位置跳动及无法滚动的问题", "Fixed sidebar jumps and blocked scrolling when entering or leaving About & Log in languages other than Simplified Chinese"),
                tr("重构关于与更新日志页面的滚动布局，改善长文本、窄窗口和浅深色外观显示", "Reworked About & Log scrolling and improved long-text layout, narrow windows, and light and dark appearances")
            ]),
            Release(version: "4.0.1", entries: [
                tr("调整磁盘挂载页面布局，将启动时自动恢复移至默认路径与磁盘预设下方", "Moved automatic mount restoration below default paths and volume presets"),
                tr("修复缓存扫描将受保护目录误判为缺少完全磁盘访问权限的问题，支持跳过受限项目继续清理", "Fixed cache scanning treating protected folders as missing Full Disk Access and allowed cleanup to continue after skipping inaccessible items"),
                tr("缓存清理逐项汇总成功、跳过和失败结果，切换扫描范围后旧结果自动失效", "Cache cleanup now reports removed, skipped, and failed items and invalidates results when the scan scope changes"),
                tr("特权辅助服务升级至 v10，系统清理限定为扫描确认的项目，单项失败不再中断其余清理", "Updated the privileged helper to v10 with cleanup limited to scanned entries and continued processing after individual failures"),
                tr("移除自定义壁纸功能，将原外观与壁纸入口改为全局设置", "Removed custom wallpapers and replaced Appearance & Wallpaper with global Settings"),
                tr("显示语言、启动时检查更新和立即检查更新统一放入设置，支持菜单与 ⌘, 快捷键打开", "Unified display language and automatic and manual update checks in Settings, accessible from the app menu and Command-comma"),
                tr("移除侧边栏底部的 SIP 状态、语言切换和更新按钮", "Removed the SIP indicator, language menu, and update button from the sidebar footer"),
                tr("修复更新检查对 HTTP 429 限流响应的识别", "Fixed detection of HTTP 429 rate limiting during update checks"),
                tr("采用明亮蓝色手柄图标，接入 macOS 26 及以上原生分层图标并修复额外白色底板", "Introduced a bright blue controller icon with native layered icons on macOS 26 and later, removing the extra white backing plate")
            ]),
            Release(version: "4.0.0", entries: [
                tr("采用全局两栏式导航，统一游戏工具、磁盘维护、ClickFlow、AppDrop 和帮助页面", "Introduced global two-column navigation for gaming tools, storage, ClickFlow, AppDrop, and help"),
                tr("移除标题栏控件注入，改用系统原生侧边栏和工具栏", "Removed title-bar control injection in favor of a native sidebar and toolbar"),
                tr("主要功能从弹窗迁入固定详情页面，仅破坏性操作保留确认提示", "Moved primary features from sheets into fixed detail pages, retaining confirmations only for destructive actions"),
                tr("正式接入 AppDrop 心愿单、今日降价、历史低价、价格设置与独立后台检查", "Integrated AppDrop wishlist, today's drops, historical lows, price settings, and an independent background checker"),
                tr("侧边栏功能分组支持收起与展开，并记住展开状态", "Added collapsible sidebar groups with persisted expansion state"),
                tr("修复 GitHub API 限流时更新检查失败，新增 Atom Feed 和 Release 页面备用通道", "Fixed update checks during GitHub API rate limiting with Atom Feed and Release page fallbacks"),
                tr("MetalHUD 最近 App 改为卡片网格，直接显示启动、预设与管理操作", "Redesigned recent MetalHUD apps as a card grid with visible launch, preset, and management actions"),
                tr("SteamDeck 模式移入 HoYoGames，进程优化的三个模式分别保存五档优先级", "Moved SteamDeck mode into HoYoGames and added five independently saved priority levels for each process optimization mode"),
                tr("修复底部状态栏关闭后切换页面重新出现的问题", "Fixed dismissed status bars reappearing after switching pages")
            ]),
            Release(version: "3.2.1", entries: [
                tr("内置 ClickFlow 更新至 1.0.1，改进组合宏手柄回放和设置", "Updated the built-in ClickFlow to 1.0.1 with improved combined-macro controller playback and settings"),
                tr("新增 CrossOver Windows 游戏手柄集成，可将物理手柄与宏输入通过 XInput 代理传递给所选游戏", "Added CrossOver Windows game controller integration that passes physical-controller and macro input to the selected game through XInput proxies"),
                tr("新增按游戏设置、诊断、安装、备份和安全恢复，并同时提供 x86 与 x64 代理资源", "Added per-game setup, diagnostics, installation, backup, and safe restore with both x86 and x64 proxy resources"),
                tr("纯手柄组合宏无需辅助功能权限即可播放，退出应用时会停止手柄直通并释放状态", "Controller-only combined macros can play without Accessibility permission, and quitting the app stops controller passthrough and releases its state"),
                tr("修复组合宏页面的 CrossOver 手柄宏入口未固定在底部，以及二级页面标题与顶部切换器重叠的问题", "Fixed the CrossOver controller-macro entry not staying at the bottom of Combined Macros and the secondary-page title overlapping the top switcher")
            ]),
            Release(version: "3.2.0", entries: [
                tr("新增内置 ClickFlow，集成连点器、鼠标宏、组合宏和设置", "Added built-in ClickFlow with an auto clicker, mouse macros, combined macros, and settings"),
                tr("ClickFlow 获得授权后可在工具箱页面继续响应全局快捷键，并保持播放、暂停和紧急停止能力", "After authorization, ClickFlow global shortcuts remain available on the Toolbox page, including playback, pause, and emergency stop"),
                tr("新增位于窗口标题栏中央的“工具箱 / ClickFlow”分段导航，并记住上次选择", "Added a centered Toolbox / ClickFlow segmented control in the window title bar that remembers the last selection"),
                tr("集成版 ClickFlow 使用独立偏好和宏目录，不显示额外菜单栏图标，也不会读取或修改独立版数据", "The integrated ClickFlow uses separate preferences and macro storage, adds no menu bar icon, and does not read or modify standalone data"),
                tr("ClickFlow 页面接入九种语言，并提供集成版权限和首次使用说明", "Localized ClickFlow in nine languages with integrated permission guidance and a first-use notice"),
                tr("修复从 ClickFlow 返回工具箱时，标题栏按钮可见但鼠标点击无响应的问题", "Fixed the visible Toolbox title-bar button not responding to mouse clicks after opening ClickFlow")
            ]),
            Release(version: "3.1.2", entries: [
                tr("修复缓存扫描无法识别 CloudKit 等受权限保护目录的问题", "Fixed cache scanning for permission-protected directories such as CloudKit"),
                tr("缓存清理现在会显示权限错误、失败项目和实际清理数量", "Cache cleanup now reports permission errors, failed items, and the actual removal count"),
                tr("新增完全磁盘访问权限引导，授权后可重新扫描并继续清理", "Added Full Disk Access guidance so users can rescan and continue cleanup after authorization")
            ]),
            Release(version: "3.1.1", entries: [
                tr("修复日语等多国语言的适配问题", "Fixed multilingual localization issues, including Japanese")
            ]),
            Release(version: "3.1.0", entries: [
                tr("适配多国语言，新增语言设置选项，用户可以自行选择应用程序语言", "Added multilingual support and a language setting so users can choose the app language"),
                tr("新增选项框编辑功能，用户可以隐藏不需要的功能", "Added dashboard-card editing so users can hide features they do not need"),
                tr("新增 MetalHUD 预设功能，用户可以将 MetalHUD 参数保存在下次开启游戏时应用", "Added MetalHUD presets that save parameters for the next game launch"),
                tr("新增为 CrossOver 容器设定 MetalHUD 参数预设功能", "Added MetalHUD parameter presets for CrossOver bottles"),
                tr("优化进程优先级提升功能，优化手动选择搜索机制，新增常用进程优化等多个功能", "Improved process-priority raising and manual search, and added favorite-process optimization and more"),
                tr("新增为 iOS 游戏开启 MetalHUD 功能，用户可以使用工具箱为 iOS 设备开启 MetalHUD", "Added MetalHUD launching for iOS games on connected devices"),
                tr("新增自动检查更新功能，提升用户体验", "Added automatic update checks for a better experience")
            ]),
            Release(version: "3.0.7", entries: [
                tr("HoYoGames 启动帮助部分功能修复", "Fixed parts of the HoYoGames Launch Assistant")
            ]),
            Release(version: "3.0.6", entries: [
                tr("移除默认挂载路径数量限制，支持添加任意数量的默认路径", "Removed the default mount-path limit, allowing any number of default paths to be added"),
                tr("默认路径保存、重新加载和旧配置导入不再截断为三项", "Default paths are no longer truncated to three entries when saved, reloaded, or imported from legacy configuration")
            ]),
            Release(version: "3.0.5", entries: [
                tr("更新应用图标，采用铺满画布的蓝紫色背景", "Updated the app icon with a blue-purple background that fills the canvas"),
                tr("移除磁盘挂载数量限制，支持选择、批量挂载和自动恢复任意数量的磁盘", "Removed the disk mount limit and added support for selecting, batch-mounting, and automatically restoring any number of volumes"),
                tr("优化磁盘选择计数，仅显示当前已选择数量", "Simplified the disk selection counter to show only the current selection count"),
                tr("修复自动恢复将扫描次数误当成秒数的问题，改为按真实经过时间触发", "Fixed automatic restoration treating scan cycles as seconds; it now triggers using real elapsed time"),
                tr("挂载后会等待系统更新状态并核对规范路径，避免实际成功却显示失败", "Mount verification now waits for system state updates and compares canonical paths to avoid false failure reports"),
                tr("挂载确认失败时会完整回滚当前卷和已处理卷，避免残留错误挂载", "A failed mount verification now rolls back both the current volume and previously processed volumes to prevent incorrect residual mounts")
            ]),
            Release(version: "3.0.4", entries: [
                tr("更新应用图标，移除工具箱正面的苹果标志", "Updated the app icon and removed the Apple logo from the front of the toolbox"),
                tr("将同时选择、批量挂载和自动恢复的磁盘上限由 3 提高到 999", "Raised the limit for selected, batch-mounted, and automatically restored volumes from 3 to 999")
            ]),
            Release(version: "3.0.3", entries: [
                tr("恢复 ⌘W 隐藏窗口但保持应用运行，以及 ⌘Q、应用菜单和 Dock 正常退出", "Restored Command-W to hide the window while keeping the app running, while Command-Q, the app menu, and Dock quit normally"),
                tr("稳定菜单栏结构：保留“关于”和系统窗口管理，并将诊断、修复和教程集中到帮助菜单", "Stabilized the menu bar with About, system window controls, and diagnostics, repair, and tutorials in Help"),
                tr("调整首页顺序：导入壁纸、教程总导航、更新日志依次排列", "Reordered the dashboard cards to Import Wallpaper, Tutorial Hub, then Changelog")
            ]),
            Release(version: "3.0.2", entries: [
                tr("修复窗口菜单在启动后闪变的问题，稳定保留最小化、缩放、填充和居中", "Fixed the Window menu changing shortly after launch and kept Minimize, Zoom, Fill, and Center stable"),
                tr("移除“显示”菜单中的标签页栏和所有标签页命令", "Removed the tab bar and tab overview commands from the View menu")
            ]),
            Release(version: "3.0.1", entries: [
                tr("将 MetalHUD 的单 App 启用按钮移动到选项框右下角", "Moved the per-app MetalHUD button to the lower-right corner of its card"),
                tr("修复安全缓存清理遇到无权限文件时提前终止的问题", "Fixed safe cache cleanup stopping when it encounters inaccessible files"),
                tr("修复窗口菜单在应用启动后自动缩减的问题", "Fixed the Window menu collapsing shortly after app launch")
            ]),
            Release(version: "3.0.0", entries: [
                tr("MetalHUD 新增最近 App 启动台，可快速重开、移除记录或选择其他 App", "Added a MetalHUD recent-app launcher with quick reopen, removal, and Other App selection"),
                tr("HoYoGames 启动帮助新增 10、15、20 秒等待时间", "Added 10, 15, and 20 second wait options to the HoYoGames Launch Assistant"),
                tr("CrossOver 优先级优化新增手动选择进程", "Added manual process selection for CrossOver priority optimization"),
                tr("磁盘挂载新增手动恢复上次挂载", "Added manual restoration of previous disk mounts"),
                tr("缓存清理新增默认开启的敏感文件排除模式", "Added a sensitive-file exclusion mode enabled by default for cache cleanup")
            ]),
            Release(version: "2.4.0", entries: [
                tr("MetalHUD 开关更名为“全局启用”，明确其作用范围", "Renamed the MetalHUD switch to “Enable globally” to clarify its scope"),
                tr("新增对单个 App 启用 MetalHUD，可从应用程序目录选择并立即启动", "Added per-app MetalHUD launch from the Applications folder")
            ]),
            Release(version: "2.3.0", entries: [
                tr("更新应用图标，优化品牌识别；同步版本到 2.3.0", "Updated the app icon, refined brand recognition, and synchronized the version to 2.3.0")
            ]),
            Release(version: "2.2.1", entries: [
                tr("恢复默认壁纸时会自动删除已导入的旧壁纸，减少储存空间占用", "Resetting the wallpaper now removes previously imported wallpaper files to save storage space")
            ]),
            Release(version: "2.2.0", entries: [
                tr("新增 macOS 26 液态玻璃主界面效果", "Added macOS 26 Liquid Glass effects to the dashboard"),
                tr("自定义壁纸在玻璃界面下更通透", "Custom wallpapers now show through the glass interface more clearly"),
                tr("导入壁纸后固定使用深色玻璃界面", "After importing a wallpaper, the dashboard now uses the dark glass interface"),
                tr("macOS 14 与 macOS 15 继续使用原有兼容界面", "macOS 14 and macOS 15 continue using the existing compatible interface")
            ]),
            Release(version: "2.1.0", entries: [
                tr("主界面标题移到窗口最上方栏位", "Moved the dashboard title into the top window bar"),
                tr("导出诊断日志入口移到 macOS 顶部菜单栏", "Moved Export Diagnostics to the macOS menu bar"),
                tr("新增导入自定义壁纸，背景会按比例填充界面且不拉伸", "Added custom wallpaper import with proportional fill and no stretching")
            ]),
            Release(version: "2.0.2", entries: [
                tr("修复作为登录项后台启动时自动挂载任务未运行的问题", "Fixed automatic mounting not starting when the app launches as a background login item"),
                tr("自动检测与挂载现在随应用进程启动，不再依赖主窗口打开", "Automatic detection and mounting now start with the app process and no longer depend on opening the main window")
            ]),
            Release(version: "2.0.1", entries: [
                tr("修复开机后未及时识别外接磁盘时无法自动挂载的问题", "Fixed automatic mounting when external volumes are not detected immediately after startup"),
                tr("开启自动恢复后每秒自动刷新可用磁盘", "Available volumes now refresh every second while automatic restoration is enabled"),
                tr("自动恢复等待时间由 5 秒调整为 10 秒", "Changed the automatic restoration delay from 5 seconds to 10 seconds"),
                tr("推出或卸载磁盘不再清除恢复记录，仅恢复默认挂载会清除", "Ejecting or unmounting no longer clears restoration records; only restoring the default mount clears them"),
                tr("使用卷 UUID 识别磁盘，避免重启后设备编号变化导致恢复失败", "Volumes are matched by UUID to handle device identifier changes after restart")
            ]),
            Release(version: "2.0.0", entries: [
                tr("新增开启应用 5 秒后自动恢复上次自定义挂载", "Added automatic restoration of previous custom mounts 5 seconds after launch"),
                tr("可配合系统“登录时打开”实现开机自动挂载", "Works with macOS Open at Login for automatic mounting after startup"),
                tr("磁盘推出或恢复默认挂载后不再自动恢复", "Ejected volumes and volumes restored to default mounting are no longer restored automatically")
            ]),
            Release(version: "1.2.0", entries: [
                tr("更新主界面功能名称与说明", "Updated dashboard feature names and descriptions"),
                tr("新增艾文哔哩哔哩主页快捷链接", "Added a shortcut to Iven's Bilibili profile")
            ]),
            Release(version: "1.1.0", entries: [
                tr("新增首次启动授权引导与系统设置快捷入口", "Added first-launch authorization guidance and System Settings shortcuts"),
                tr("新增专属应用图标", "Added a dedicated application icon"),
                tr("中文与英文界面现在会根据系统语言自动切换", "Chinese and English interfaces now switch automatically based on system language"),
                tr("HoYoGames 启动帮助现在会显示倒计时", "HoYoGames Launch Assistant now displays the remaining countdown time"),
                tr("诊断日志现在可以自定义导出位置", "Diagnostic logs can now be exported to a custom location"),
                tr("界面现在会自动适配系统浅色或深色外观", "The interface now follows the system light or dark appearance"),
                tr("优化了教程导航的字号和行间距", "Improved font size and spacing in the Tutorial Hub")
            ]),
            Release(version: "1.0.4", entries: [
                tr("HoYo 启动帮助固定等待 15 秒后检测", "HoYo checks once after a 15-second wait"),
                tr("使用同一次检测结果提升优先级并恢复 hosts", "Uses one scan result to update process priority and restore hosts")
            ]),
            Release(version: "1.0.3", entries: [
                tr("修复大输出子进程管道死锁", "Fixed a process pipe deadlock with large output"),
                tr("修复 HoYo、CrossOver 扫描与诊断导出卡住", "Fixed blocked HoYo and CrossOver scans and diagnostic exports"),
                tr("诊断文件立即落盘", "Diagnostic files are now created immediately")
            ]),
            Release(version: "1.0.2", entries: [
                tr("修复授权辅助程序更新注册失败", "Fixed privileged helper update registration"),
                tr("为特权请求增加 8 秒超时", "Added an 8-second timeout for privileged requests"),
                tr("诊断日志固定保存并自动在访达中显示", "Made diagnostic export reliable and reveals the file in Finder")
            ]),
            Release(version: "1.0.1", entries: [
                tr("修复 HoYoGames 与 CrossOver 进程识别", "Fixed HoYoGames and CrossOver process detection"),
                tr("修复 APFS 卷遗漏与系统卷过滤", "Fixed APFS volume discovery and system volume filtering"),
                tr("修复未设置设备名称时的 SteamDeck 切换", "Fixed SteamDeck switching when the hostname is missing"),
                tr("新增诊断日志导出", "Added diagnostic log export")
            ]),
            Release(version: "1.0.0", entries: [
                tr("全新原生 SwiftUI 应用", "New native SwiftUI application"),
                tr("整合磁盘挂载工具", "Integrated volume mounting"),
                tr("统一系统授权与任务状态", "Unified system authorization and task status"),
                tr("支持 Intel 与 Apple Silicon", "Added Intel and Apple Silicon support")
            ])
        ]
    }
}
