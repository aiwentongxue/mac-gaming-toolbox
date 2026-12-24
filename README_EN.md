# Mac Gaming Toolbox

[简体中文](README.md) | [English](README_EN.md)

Mac Gaming Toolbox is a native SwiftUI macOS app for common Mac gaming tasks. In 4.0.13, HoYoGames Launch Assistant supports CrossOver Preview 20261223 for the Genshin Impact MSync teleport fix and Star Rail cutscene fix, individually or together. The app supports nine languages, Intel and Apple silicon.

## Features

- Use a unified two-column sidebar for gaming performance, storage maintenance, ClickFlow, AppDrop, and help pages. Display language and update checks are managed from the unified Settings page.
- Use the built-in ClickFlow 1.0.1 auto clicker, mouse macros, and combined macros. Experimental XInput proxies can replay controller macros in CrossOver games with per-game installation, diagnostics, backup, and safe restore. After accepting the first-use notice, global shortcuts remain available while viewing other tool pages, while preferences, macro files, and adapter records stay completely isolated from the standalone ClickFlow app.
- Enable or disable MetalHUD globally, or use the Recent Apps launcher to enable MetalHUD only for the selected app's next launch. Drag a `.app` from Finder or use the file picker to add shortcuts from Steam and other custom folders. Adding a shortcut does not launch the app; use the play button at the top right of its card. Save parameter presets and apply them when you next launch a game.
- Apply MetalHUD parameter presets to CrossOver bottles, or enable MetalHUD for games on a connected iOS device.
- Assist with launching HoYo games after a configurable 10-, 15-, or 20-second delay, then restore the hosts entries managed by the app when the task finishes or is canceled.
- Automatically detect CrossOver/Wine processes, with improved manual search and selection, favorite processes, and five independent priority levels for each mode.
- Mount a volume at a specified path, save UUID-associated presets, and automatically or manually restore the previous mount. Single-volume actions affect only the current detail volume. Batch mode groups the selected count, Mount, and Restore buttons below the available volumes list, validates destinations, and reports failures and rollback results.
- Clear caches and logs in one click. By default, only user caches and user logs are removed; sensitive-file exclusions can be disabled for a complete, high-risk cleanup.
- Switch to or restore a Steam Deck hostname mode for compatibility testing.
- Export diagnostic information and access Mac gaming and CrossOver tutorials. Settings provides automatic update checks at launch and an immediate GitHub update check.
- The integrated AppDrop includes a wishlist, today's drops, historical lows, and price settings. It supports App Store links, keyword search, 17 storefront regions, `.wishdrop` import/export, price history, and price-drop notifications.
- AppDrop price charts offer 3-, 6-, and 12-month ranges and all recorded history, with a stepped area chart, hover prices, the local history start date, and continuous historical-low period counts. Calculations use the current currency and never invent prices before the first observation.
- AppDrop stores data independently at `~/Library/Application Support/MacGameToolbox/AppDrop` and does not read or modify standalone AppDrop data. Background checks use a dedicated user-level helper that is registered only when enabled in AppDrop Settings.
- AppDrop supports Simplified Chinese, Traditional Chinese, English, Japanese, Korean, German, French, Spanish, and Portuguese. Settings provides separate notification permission, status, and test controls for the toolbox and background helper. After authorization is restored, prices are rechecked before still-valid missed drops are submitted in one summary.

### Install All Patches

Quit CrossOver and your games. Choose Install All Patches below Current Status in HoYoGames Launch Assistant. Use an unmodified CrossOver Preview 20261223 (27.0.0.41531) or 20261211 (27.0.0.41428) on Apple silicon. Toolbox creates one temporary copy, applies both fixes and verifies the signature, ARM64 Wine and the x86_64 media runtime before publishing `CrossOver Preview-HoYoGames.app`. After updating Preview, choose Reinstall to rebuild a verified combined copy. If installation fails, your existing copy is kept.

Choose Open Patched App. Keep using your existing ARM64 Wine bottle with MSync for Genshin and your x86_64 bottle for Star Rail. The installer leaves bottle settings and game files unchanged.

Existing single-patch copies are kept by default. After installation, choose Clean Up Old Copies, select the Preview copies to remove and confirm. Toolbox rechecks the path, receipt and signature before moving each selection to the Trash. Unverified copies, stable CrossOver and bottles are preserved.

### Star Rail cutscene fix

The single HSR patch supports stable CrossOver 26.3 (26.3.0.39832) and Preview builds 27.0.0.41073, 41303, 41428 and 41531. Only installing or reinstalling the HSR or combined patch downloads the latest stable [HSR-Media-Patch](https://github.com/aiwentongxue/HSR-Media-Patch/releases/latest). Toolbox verifies the release digest, media files and layout, then clears temporary files on success, failure or cancellation. Checking status, opening copies, running diagnostics, viewing logs and removing copies work offline.

The media tools use `install_name_tool` and `otool`. Install Command Line Tools when prompted by macOS. Apple silicon Macs also need support for running x86_64 programs. Logs are under `~/Library/Logs/HSR-Media-Patch/`. New receipts are stored in `~/Library/Application Support/MacGameToolbox/HoYoGames/`. Earlier HSR copies are identified by their manifests and signatures.

### Genshin Impact MSync teleport fix

Quit CrossOver Preview and the game. In HoYoGames Launch Assistant, select Install Patched Copy, then Open Patched App. Enable MSync in your existing ARM64 Wine bottle. The bundled [Genshin MSync Patch 1.1.0](https://github.com/aiwentongxue/Genshin-MSync-Patch/releases/tag/v1.1.0) works offline with Preview 20261223 (27.0.0.41531) or 20261211 (27.0.0.41428) on Apple silicon. To update a standalone Genshin copy, choose Restore / Remove and then install a new copy. Removing the verified copy moves it to the Trash and keeps the original application and bottles.

If the system helper is disabled, check background item restrictions and cleanup utilities. Use Help → Repair Core Features to confirm re-enabling the toolbox helper. If registration fails with error 5, export diagnostics before trying again.

## System Requirements

- macOS 14 or later.
- An Intel or Apple Silicon Mac.
- Building from source requires Swift 6, Xcode 16 or a compatible version, and Xcode Command Line Tools.
- Administrator authorization is required for disk mounting, cache cleanup, process priority, hosts, and hostname operations.
- ClickFlow global input features require Accessibility and Input Monitoring permissions to be granted separately to Mac Gaming Toolbox.

## Installation

### Download the DMG

Download `MacGameToolbox-4.0.13.dmg` from the [Releases](https://github.com/aiwentongxue/mac-gaming-toolbox/releases) and drag the app to Applications. The same Universal installer includes both `x86_64` and `arm64`; no separate download is needed for each chip. The app is signed with an Apple Development identity and is not notarized by Apple. The Release also includes a SHA-256 checksum file and a verification report.

### Build the App from Source

```bash
git clone https://github.com/aiwentongxue/mac-gaming-toolbox.git
cd mac-gaming-toolbox
./Scripts/build-release.sh
```

After the build finishes, the app is located at:

```text
build/DerivedData/Build/Products/Release/Mac 游戏工具箱.app
```

Open the app from `/Applications/Mac 游戏工具箱.app`. If launched from the disk image, Desktop or Downloads, choose Move to Applications. Replacing an older copy requires confirmation. If the same or a newer version is installed, open that copy. If installation fails, drag the app into Applications in Finder. Choose Later to continue using nonprivileged features such as MetalHUD on Mac.

Authorize the v12 helper on first use of a privileged feature. For problems, choose Help → Repair Core Features. The toolbox checks its location, signatures and service status before repair and verifies communication afterwards. If problems persist, use Help → Export Diagnostics. AppDrop uses a separate login item.

Release builds require a certificate from the project’s signing team. Use Xcode Debug or Swift Package Manager for development. The location and signature checks still apply to privileged operations. iOS MetalHUD requires full Xcode with Command Line Tools selected in Xcode Settings → Locations.

You can also create a debug build with Swift Package Manager:

```bash
swift build
```

## Usage

1. Verify the download source and SHA-256 checksum. If macOS blocks the app, review its notice in System Settings → Privacy & Security.
2. Launch Mac Gaming Toolbox.
3. Select the feature you need from the main interface and read its instructions.
4. When a feature changes system settings, follow the macOS prompts to grant administrator authorization.
5. After enabling the HoYoGames launch helper, start the game before the countdown ends. Canceling the task will attempt to restore the hosts entries added by this project.
6. Before using custom disk mounting, select the external disk and destination directory. To restore the mount at login, save a preset, enable automatic restoration, and add the app to Login Items.

Video tutorials: [Mac Gaming Toolbox Tutorial Series](https://b23.tv/qW8NuD7) · [YouTube](https://youtu.be/Y9g4F0_6ipI?si=i3G9dxiXMbk2NSzY). The in-app Tutorial Hub also includes Switch game ports, Tears of the Kingdom / Breath of the Wild, MetalFrame, and GalGame guides.

## Testing

```bash
swift test --disable-sandbox
```

## Important Notes

- AppDrop toolbox and helper notifications require separate authorization. Recovery reminders include only the latest missed drops that are still valid after a successful price recheck. “Submitted to the system” does not guarantee a visible banner; Focus and screen-sharing notification suppression still apply.
- If helper notifications retain an old placeholder icon after updating, use Activity Monitor to normally quit Notification Center. macOS restarts its display process and refreshes the icon cache. Deleting notification databases or resetting permission is unnecessary.
- Cache and log cleanup is irreversible and may remove login state, game caches, and diagnostic logs. Quit games and other apps and back up important data before continuing.
- Custom disk mounting, hosts changes, hostname switching, and process-priority adjustments modify system state. Verify the target disk and path, and avoid using these features during system updates, disk activity, or other important tasks.
- Steam Deck mode is intended only for compatibility testing and is not guaranteed to bypass or work with any game's anti-cheat system. Follow the game's terms of service.
- ClickFlow's CrossOver XInput proxy is not a system-wide virtual controller and applies only to selected CrossOver/Wine XInput games. Anti-cheat, DirectInput, raw HID, GameInput, or direct SDL games may reject or bypass the proxy; back up the game and confirm its rules before installation.
- This project is not an official product of Apple, CodeWeavers, HoYoverse, or Valve. All related names and trademarks belong to their respective owners.
- Author's public profiles: [Bilibili](https://b23.tv/dV7YBJQ) · [YouTube](https://youtube.com/channel/UC0TgypOLHt2fXboVw34SKVQ)

## License

Copyright (C) 2026 我是艾文喵

This project is licensed under the [GNU General Public License v3.0](LICENSE). You may use, modify, and distribute it under the terms of GPL-3.0. Modified distributions must retain the same open-source license and make the corresponding source code available.

The integrated ClickFlow 1.0.1 feature is derived from the GPL-3.0 ClickFlow project maintained by the same author, with its copyright and license requirements preserved.
The AppDrop feature is derived from the GPL-3.0 AppDrop No Sandbox project maintained by the same author, with its copyright and license requirements preserved.
