# Mac 游戏工具箱

[简体中文](README.md) | [English](README_EN.md)

Mac 游戏工具箱是一款原生 SwiftUI macOS 应用。4.0.13 的 HoYoGames 启动帮助支持 CrossOver Preview 20261223，可单独或合并安装原神 MSync 传送修复和星铁过场动画修复。支持九种语言和 Intel、Apple Silicon 两种架构。

## 功能

- 使用统一的两栏侧边栏访问游戏性能、存储维护、ClickFlow、AppDrop 与帮助页面，在统一的“设置”页面管理显示语言和更新检查。
- 内置 ClickFlow 1.0.1 连点器、鼠标宏和组合宏；支持通过实验性 XInput 代理为 CrossOver 游戏回放手柄宏，并提供按游戏安装、诊断、备份和安全恢复。接受首次使用声明后，即使停留在其他工具页面也能通过全局快捷键使用，并与独立版 ClickFlow 的偏好、宏文件和适配记录完全隔离。
- 全局开启或关闭 MetalHUD，或通过最近 App 启动台仅为选定 App 的本次启动启用 MetalHUD。可从访达拖入 `.app` 或通过文件选择器添加快捷方式，支持 Steam 等自定义目录；添加不会自动启动，点击卡片右上角播放按钮才启动。可保存参数预设，并在下次开启游戏时应用。
- 可为 CrossOver 容器写入 MetalHUD 参数预设，也可为已连接的 iOS 设备上的游戏开启 MetalHUD。
- 按 10、15 或 20 秒的可选等待时间辅助启动 HoYoGames，并在任务结束或取消时恢复应用管理的 hosts 配置。
- 自动检测 CrossOver/Wine 进程，支持优化后的手动搜索与选择、常用进程，以及三个模式独立保存的五档进程优先级。
- 将磁盘挂载到指定路径，保存按 UUID 关联的预设，并自动或手动恢复上次挂载。单盘操作仅作用于当前详情磁盘；批量模式在可用磁盘列表下集中显示勾选数量、批量挂载和批量恢复按钮，并校验目标路径、报告失败和回滚结果。
- 一键清理缓存日志，默认仅清理用户缓存和用户日志，也可关闭敏感文件排除执行完整高风险清理。
- 在 HoYoGames 页面切换或恢复用于兼容性测试的 Steam Deck 主机名模式。
- 导出诊断信息，并提供 Mac 游戏与 CrossOver 教程入口；在“设置”中开启启动时检查更新或立即检查 GitHub 更新。
- 内置 AppDrop 心愿单、今日降价、历史低价和价格设置；支持 App Store 链接、关键词搜索、17 个商店区域、`.wishdrop` 导入导出、价格历史与降价通知。
- AppDrop 价格走势图支持 3、6、12 个月及全部范围，显示阶梯面积图、悬停价格、本机记录起始日期和连续史低区间次数；按当前币种统计，不补造首次记录之前的数据。
- AppDrop 使用工具箱独立的 `~/Library/Application Support/MacGameToolbox/AppDrop` 数据目录，不读取或修改独立版 AppDrop 数据；需要后台检查时，可在 AppDrop 设置中注册专用的用户级 Helper。
- AppDrop 支持简体中文、繁体中文、英文、日语、韩语、德语、法语、西班牙语和葡萄牙语。设置中分别提供工具箱与后台助手的通知授权、状态和测试入口；恢复授权后会先重新核实价格，再合并提醒仍有效的漏发降价。

### 安装所有补丁

在「HoYoGames 启动帮助」的「当前状态」下方，选择「安装所有补丁」。请先退出游戏和 CrossOver。此功能需要 Apple 芯片 Mac 和未修改的 CrossOver Preview 20261223（27.0.0.41531）或 20261211（27.0.0.41428）。工具箱会在同一份临时副本中应用原神和星铁两项修复。签名、ARM64 Wine 和 x86_64 媒体组件都验证通过后，才会生成 `CrossOver Preview-HoYoGames.app`。原版更新后，选择「重新安装」可将已验证的二合一副本更新至新构建。

通过「打开修复版」启动副本。原神继续使用启用 MSync 的 ARM64 Wine 容器，星铁使用原来的 x86_64 容器。工具箱不会切换容器架构或修改游戏文件。安装失败时保留已有副本，可以重试。

默认保留所有单补丁副本。要腾出空间，请在合并安装成功后选择「清理旧副本」，勾选要移除的 Preview 副本并确认。工具箱会重新验证路径、安装记录和签名，仅将选中项移到废纸篓。无法确认归属的副本、正式版 CrossOver 和容器均保留。

### 星铁过场动画黑屏修复

单独安装支持 CrossOver 26.3（26.3.0.39832）和 Preview 27.0.0.41073、41303、41428、41531。安装和重新安装星铁或合并补丁时，从 [HSR-Media-Patch](https://github.com/aiwentongxue/HSR-Media-Patch/releases/latest) 获取最新正式版，核对发布摘要、媒体文件和运行时结构。安装结束、失败或取消后自动清理临时文件。查看状态、打开副本、运行诊断、查看日志和移除副本均可离线完成。

媒体组件的安装使用系统开发工具 `install_name_tool` 和 `otool`，请按 macOS 提示安装命令行工具。Apple 芯片 Mac 还需能运行 x86_64 程序。诊断日志保存在 `~/Library/Logs/HSR-Media-Patch/`。新版安装记录保存在 `~/Library/Application Support/MacGameToolbox/HoYoGames/`。旧版 HSR 副本按原安装清单和签名识别。

### 原神 MSync 传送修复

在 HoYoGames 启动帮助中，退出 CrossOver Preview 和游戏后，点击“安装修复副本”。通过“打开修复版”启动新副本，在 ARM64 Wine 容器中启用 MSync。仅支持 Apple 芯片 Mac 上的 Preview 20261223（27.0.0.41531）或 20261211（27.0.0.41428）。内置 [Genshin MSync Patch 1.1.0](https://github.com/aiwentongxue/Genshin-MSync-Patch/releases/tag/v1.1.0)，可离线安装，保留原版和已有容器。升级原神单补丁副本时，先选择「恢复／移除」，再安装新副本。确认移除时，只将安装记录和签名匹配的修复副本移到废纸篓。

## 系统要求

- macOS 14 或更高版本。
- Intel 或 Apple Silicon Mac。
- 从源码构建需要 Swift 6、Xcode 16 或兼容版本，以及 Xcode Command Line Tools。
- 使用磁盘挂载、缓存清理、进程优先级、hosts 或主机名相关功能时，需要管理员授权。
- ClickFlow 的全局输入功能需要单独为 Mac 游戏工具箱授予“辅助功能”和“输入监控”权限。

## 安装

### 下载安装包

从 [Releases](https://github.com/aiwentongxue/mac-gaming-toolbox/releases) 下载 `MacGameToolbox-4.0.13.dmg`，将应用拖入 `Applications`。同一个 Universal 安装包同时包含 `x86_64` 与 `arm64`，无需按芯片分别下载。安装包使用 Apple Development 身份签名，未经过 Apple 公证；Release 同时提供 SHA-256 校验文件和核验记录。

### 从源码构建应用

```bash
git clone https://github.com/aiwentongxue/mac-gaming-toolbox.git
cd mac-gaming-toolbox
./Scripts/build-release.sh
```

构建完成后，应用位于：

```text
build/DerivedData/Build/Products/Release/Mac 游戏工具箱.app
```

请从 `/Applications/Mac 游戏工具箱.app` 打开应用。直接从安装镜像、桌面或下载文件夹运行时，点击“移至应用程序”。替换旧版需要确认，已有相同或更新版本时可直接打开。无法自动安装时，按访达提示拖入安装。选择“稍后处理”仍可使用 Mac 上的 MetalHUD 等非特权功能。

首次使用特权功能时，按系统提示授权安装 v12 辅助服务。如有异常，打开“帮助 → 修复核心功能”。应用会先检查安装位置、签名和服务状态，修复后验证实际通信。若服务被禁用，请检查系统后台项目和清理软件的启动项限制。确认修复并授权后，工具箱只会重新启用自身的特权服务。遇到注册错误 5 时，请先检查上述限制，避免反复授权。仍无法使用时，选择“帮助 → 导出诊断日志”。AppDrop 的后台检查使用独立登录项。

发行构建需要本项目签名团队的有效证书。开发调试请使用 Xcode Debug 或 Swift Package，非标准路径不能使用特权操作。iOS MetalHUD 需要完整的 Xcode，请在 Xcode 设置的“位置”中选择命令行工具。

也可以使用 Swift Package Manager 进行调试构建：

```bash
swift build
```

## 使用方法

1. 核对下载来源和 SHA-256。若系统阻止启动，请核对“系统设置 → 隐私与安全性”中的应用提示。
2. 启动“Mac 游戏工具箱”。
3. 在主界面选择需要的功能，并阅读对应说明。
4. 涉及系统修改时，按 macOS 提示完成管理员授权。
5. HoYoGames 启动帮助开启后，请在倒计时内启动游戏；取消任务会尝试恢复由本项目添加的 hosts 项目。
6. 自定义磁盘挂载前先选择外接磁盘和目标目录；需要开机恢复时，可保存预设、启用自动恢复，并将应用加入登录项。

视频教程：[Mac 游戏工具箱系列教程](https://b23.tv/qW8NuD7) · [YouTube](https://youtu.be/Y9g4F0_6ipI?si=i3G9dxiXMbk2NSzY)。应用内教程导航另含 Switch 游戏移植、王国之泪/旷野之息、MetalFrame 和 GalGame 等专题。

## 测试

```bash
swift test --disable-sandbox
```

## 注意事项

- AppDrop 的工具箱通知与后台助手通知需要分别授权。恢复授权后的漏发提醒只包含成功重新核实、仍然有效的最新降价；界面中的“已提交给系统”不代表用户一定看到横幅，专注模式及屏幕共享静音设置仍然生效。
- 更新后如后台助手通知仍显示旧占位图，可在“活动监视器”中正常退出“通知中心”进程，让系统重新启动显示进程并刷新图标缓存。无需删除通知数据库或重置授权。
- 缓存与日志清理属于不可撤销的高风险操作，可能导致登录状态、游戏缓存和诊断日志丢失。执行前请退出游戏及其他应用，并备份重要数据。
- 自定义磁盘挂载、hosts 修改、主机名切换和进程优先级调整会改变系统状态。请确认目标磁盘和路径无误，并避免在系统更新、磁盘读写或重要任务进行时操作。
- Steam Deck 模式只用于兼容性测试，不能保证绕过或兼容任何游戏的反作弊机制；请遵守游戏服务条款。
- ClickFlow 的 CrossOver XInput 代理不是系统级虚拟手柄，仅适用于所选 CrossOver/Wine XInput 游戏。部分反作弊、DirectInput、Raw HID、GameInput 或 SDL 直连游戏可能拒绝或绕过该代理；安装前请备份并确认游戏规则。
- 本项目不是 Apple、CodeWeavers、HoYoverse 或 Valve 的官方产品，相关名称和商标归各自权利人所有。
- 作者公开主页：[哔哩哔哩](https://b23.tv/dV7YBJQ) · [YouTube](https://youtube.com/channel/UC0TgypOLHt2fXboVw34SKVQ)

## License

Copyright (C) 2026 我是艾文喵

本项目基于 [GNU General Public License v3.0](LICENSE) 开源。你可以在遵守 GPL-3.0 条款的前提下使用、修改和分发本项目；分发修改版本时必须保留相同的开源许可并提供相应源代码。

内置 ClickFlow 1.0.1 功能来源于同一作者维护的 GPL-3.0 项目 ClickFlow，并保留其版权与许可要求。
AppDrop 功能来源于同一作者维护的 GPL-3.0 项目 AppDrop No Sandbox，并保留其版权与许可要求。
