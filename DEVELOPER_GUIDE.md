# Developer Guide — Magic Browser (`v1.0.17`)

- **App Name:** Magic Browser
- **Package / Bundle ID:** `com.shibaji.magic`
- **GitHub Repository:** `https://github.com/imshibaji/MagicBrowser`
- **Current Version:** `1.0.17+18`
- **Target Platforms:** Android (`minSdk 24+`), iOS (`15.0+`), Windows, macOS, Linux

For GitHub Actions launching and release instructions, see [`README.md`](README.md).

---

## 1. Architecture Overview

```text
MagicBrowserApp (MaterialApp • live Day / Night / Auto ThemeMode)
 └── HomeShell (LayoutBuilder: NavigationRail >= 800px | NavigationBar < 800px)
      ├── AutoUpdateService (Startup & manual check → GitHub Releases API → Install & Restart)
      ├── BrowserScreen (Multi-Tab Normal & Incognito • Shields • PiP • Find • Reader • Night)
      │      ├── AdBlockerService (ContentBlockers + URL filter + cosmetic JS cleanup)
      │      ├── BackgroundMediaJs (Visibility API override + MediaSession + PiP + Reader + Night)
      │      ├── PipService ↔ MainActivity.kt (MethodChannel com.vidbrowser/pip)
      │      ├── VideoSnifferJs (DOM/MutationObserver/fetch/XHR → skips DRM)
      │      └── BrowserStorageService (Bookmarks & History JSON)
      ├── DownloadsScreen (Dio direct / FFmpeg -c copy HLS & DASH → Auto-chain 144p–4K transcode)
      ├── ConverterScreen (FFprobe inspect • FFmpeg 9.1 libx264 144p–4K • Gallery export)
      └── SettingsScreen (BrowserSettingsService JSON persistence • Clear History/Cookies/Cache)
```

---

## 2. Project Structure

| Path | Responsibility |
| :--- | :--- |
| `lib/main.dart` | Entry point; initializes `BrowserSettingsService` and live `ThemeMode`. |
| `lib/config/app_meta.dart` | Centralized app name, package ID, version, GitHub repo, and platform-aware User-Agent. |
| `lib/models/video_models.dart` | `DetectedVideo`, `ResolutionPreset` (`144p`–`2160p`), `DownloadTaskItem`, `LocalMediaDetails`. |
| `lib/services/ad_blocker_service.dart` | Domain/keyword blocklist, native `ContentBlocker` rules, cosmetic DOM cleanup script. |
| `lib/services/background_media_js.dart` | Background play Visibility override, `MediaSession` handlers, HTML5 PiP, Reader Mode, Night Web. |
| `lib/services/video_sniffer_js.dart` | Detects non-DRM MP4/WebM/HLS/DASH streams from `<video>`, `fetch`, and `XMLHttpRequest`. |
| `lib/services/download_manager.dart` | Direct downloads via `dio`, adaptive stream remuxing via FFmpeg `-c copy`, auto-chaining resolution conversion, and Gallery export via `gal`. |
| `lib/services/video_converter_service.dart` | FFprobe metadata inspector and FFmpeg 9.1 transcoding (`libx264`, `aac`, `yuv420p`, `scale=-2:HEIGHT`, `+faststart`). |
| `lib/services/auto_update_service.dart` | Checks `imshibaji/MagicBrowser/releases/latest`, matches OS artifact, downloads with progress, and installs/relaunches. |
| `lib/services/pip_service.dart` | Android native PiP MethodChannel bridge (`com.vidbrowser/pip`). |
| `lib/services/browser_settings_service.dart` | Persists theme, Shields, media, search engine, update, and quality preferences to JSON. |
| `lib/services/browser_storage_service.dart` | Persists bookmarks and up to 100 browsing history items as JSON. |
| `lib/screens/home_shell.dart` | Responsive desktop/mobile navigation shell + startup update prompt dialog. |
| `lib/screens/browser_screen.dart` | Full multi-tab browser UI, Shields panel, Resolution Picker sheet, Find in Page, Quick Tools. |
| `lib/screens/downloads_screen.dart` | Active/completed download queue with conversion progress & Gallery save button. |
| `lib/screens/converter_screen.dart` | Standalone local video inspector and `144p`–`4K` transcoder with CRF slider. |
| `lib/screens/settings_screen.dart` | Complete Settings screen (Day/Night, Background Play, PiP, Shields, Updates, Clear Data). |
| `ci_overrides/android/` | Verified Android overrides (`MainActivity.kt`, `AndroidManifest.xml`, `file_paths.xml`) copied onto a clean runner generated during CI. |
| `.github/workflows/ci-release.yml` | Clean-room GitHub Actions workflow (`test` → 4 OS builds → partial-success `publish_release`). |
| `test/app_meta_test.dart` | Unit tests verifying app metadata and semantic version comparison. |

---

## 3. Core Engineering Standards

### Versioning Rule
On every update, bump the version consistently across:
1. `pubspec.yaml` (`version: X.Y.Z+BUILD`)
2. `lib/config/app_meta.dart` (`version`, `buildNumber`)
3. `test/app_meta_test.dart`
4. `README.md` (Version Highlights table) and `DEVELOPER_GUIDE.md` (header + Release History)

### FFmpeg 9.1 Notes (`ffmpeg_kit_flutter_new: ^6.0.0`)
- Always use `scale=-2:<HEIGHT>` to preserve aspect ratio with even pixel widths required by `yuv420p`.
- Never use deprecated `-vsync` (removed in FFmpeg 9.1; use `-fps_mode` if frame rate control is needed).
- `FFmpegKitConfig.enableLogCallback(null)` returns `void` — do **not** `await` it.

### Auto-Update Implementation Notes
- **Windows**: Writes detached `magic_browser_update.ps1`, waits for PID exit, runs `Expand-Archive -Force`, relaunches `magic_browser.exe`.
- **macOS**: Writes detached `magic_browser_update.sh`, waits for PID exit, runs `unzip -o`, calls `open -n`.
- **Linux**: Writes detached `magic_browser_update.sh`, waits for PID exit, extracts `.tar.gz`, relaunches via `nohup`.
- **Android**: Invokes `MethodChannel('com.shibaji.magic/updater')` (`installApk`) using `FileProvider` and `REQUEST_INSTALL_PACKAGES`. Android OS always enforces a one-tap user confirmation prompt.

### Platform CI Quirks Handled Automatically
- **Android AGP 9.0**: Never commit a legacy `kotlinOptions` `build.gradle.kts` override; CI generates the fresh runner and patches `minSdk = 24`, `namespace`, and `applicationId` via `sed`.
- **Maven Central `429`**: CI uses `gradle/actions/setup-gradle@v4` caching plus a 3-attempt retry loop.
- **Windows MSVC 14.52**: CI injects `add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)` into `windows/CMakeLists.txt` for `flutter_inappwebview_windows`.
- **Launcher Icons**: CI writes a per-platform temporary YAML config (`-f`) so each runner only generates icons for its own OS.
- **Partial-Success Releases**: `publish_release` runs with `if: always()` whenever at least one OS build succeeds, attaching only completed artifacts and marking others `Pending / On Hold`.

---

## 4. Feature & Release History

- **`v1.0.17` (2026-12-23)**: Added `ci_overrides/macos/Runner/` (`DebugProfile.entitlements`, `Release.entitlements` with `com.apple.security.network.client`, and `MainFlutterWindow.swift` with `titleVisibility = .hidden` / `titlebarAppearsTransparent = true` / `fullSizeContentView`); added macOS traffic-light padding in Desktop tab strip; guarded `useShouldInterceptRequest`/`useHybridComposition` to Android only; added visible `onReceivedError` retry screen.
- **`v1.0.16` (2026-12-23)**: Fixed startup blank-screen risk by guarding `PullToRefreshController` to mobile platforms only (`AppMeta.isMobilePlatform`), initializing the initial New Tab directly without `setState()` in `initState()`, and calling `settings.load()` asynchronously after `runApp()`.
- **`v1.0.15` (2026-12-23)**: Complete Brave-style UI overhaul — replaced `NavigationRail`/`NavigationBar` shell in `HomeShell` with native full-screen browser chrome (`BrowserScreen` + `Navigator.push` routes for Downloads, Converter, Settings), added Desktop tab strip/bookmarks bar/inline Omnibox Shield & Video badges, Mobile top Omnibox + bottom browser bar, and new `NewTabPage` with bundled alpine wallpaper (`assets/images/ntp_wallpaper.png`) and frosted glass Stats / Media / Magic Shield cards.
- **`v1.0.14` (2026-12-23)**: Set `compileSdk = 37` in `build_android` CI step to satisfy `permission_handler_android` AAR metadata requirement.
- **`v1.0.13` (2026-12-23)**: Added `.gitignore` and `analysis_options.yaml`; patched `flutter_inappwebview_android` `proguard-android.txt` → `proguard-android-optimize.txt` for AGP 9 in CI; fixed Windows CMake `add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)` placement right after `project(...)`; added `NormalTheme` and `<queries>` to `ci_overrides/android/app/src/main/AndroidManifest.xml`.
- **`v1.0.12` (2026-12-22)**: Reorganized `README.md` with the permanent GitHub Launching & Release Guide and expanded `DEVELOPER_GUIDE.md` with complete architecture, structure, standards, and trailing release history.
- **`v1.0.11` (2026-12-22)**: Removed legacy `build.gradle.kts` override for AGP 9.0, added Windows MSVC 14.52 coroutine macro fix, enabled partial-success GitHub Releases (`Pending / On Hold` status table).
- **`v1.0.10` (2026-12-22)**: Clean-room CI/CD overhaul using `ci_overrides/android/`, fresh runner generation per OS, Gradle cache + Maven `429` retry, per-OS icon configs, stale `widget_test.dart` cleanup.
- **`v1.0.9` (2026-12-22)**: Fixed `flutter_launcher_icons` CI failure by scoping icon generation per OS job and adding `remove_alpha_ios: true`.
- **`v1.0.8` (2026-12-22)**: Connected Auto-Update directly to `https://github.com/imshibaji/MagicBrowser` with platform-wise Download → Install → Restart.
- **`v1.0.7` (2026-12-22)**: Fixed CI `flutter analyze` errors (multiline string escapes and `await` on void).
- **`v1.0.6` (2026-12-22)**: Added GitHub Actions CI/CD, `AutoUpdateService`, and unit tests.
- **`v1.0.5` (2026-12-22)**: Multi-platform adaptive `NavigationRail` / `NavigationBar` shell and package ID `com.shibaji.magic`.
- **`v1.0.4` (2026-12-22)**: Magic Browser rebrand, custom launcher icon, Day/Night/Auto ThemeMode.
- **`v1.0.3` (2026-12-22)**: Background Play, Android PiP + Auto-PiP, Find in Page, Reader Mode, Night Web, Pull-to-Refresh.
