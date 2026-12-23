# Magic Browser (`v1.0.17`)

**Package / Organization ID:** `com.shibaji.magic`  
**Official Repository:** [https://github.com/imshibaji/MagicBrowser](https://github.com/imshibaji/MagicBrowser)  
**Platforms:** Android • iOS • Windows • macOS • Linux  
**Documentation:** See [`DEVELOPER_GUIDE.md`](DEVELOPER_GUIDE.md) for full architecture and development internals.

Magic Browser is a **multi-platform, Brave-style Flutter web browser** featuring default-ON privacy Shields (ad, tracker & popup blocking, HTTPS-Only, DNT), Normal & Incognito multi-tab browsing, **Day/Night/Auto Theme**, **Background Video & Audio Playback**, **Picture-in-Picture (PiP)**, **direct non-DRM video stream tracking**, **144p–4K resolution picker downloads & FFmpeg 9.1 conversion**, **automatic GitHub Releases publishing**, and **in-app Auto-Update (Download → Install → Restart)**.

---

## GitHub Launching & Release Guide

Follow this exact process whenever launching a fresh setup or shipping a new version on GitHub:

### 1. First-Time Repository Setup
1. Create or open the repository: `https://github.com/imshibaji/MagicBrowser`.
2. In GitHub, go to **Settings → Actions → General → Workflow permissions** and enable **Read and write permissions** (so GitHub Actions can create Releases using `GITHUB_TOKEN`).
3. Verify `lib/config/app_meta.dart` has:
   ```dart
   static const String githubRepo = 'imshibaji/MagicBrowser';
   static const String packageName = 'com.shibaji.magic';
   ```

### 2. Clean-Room Push to `main`
Remove any stale local platform stubs or dummy tests before pushing so CI always builds official Flutter runners cleanly:

```bash
rm -rf android ios macos linux windows test/widget_test.dart
git init   # skip if already initialized
git remote add origin https://github.com/imshibaji/MagicBrowser.git  # skip if already set
git add -A
git commit -m "Launch Magic Browser v1.0.17"
git branch -M main
git push -u origin main
```

### 3. Automated CI/CD Pipeline (`.github/workflows/ci-release.yml`)
Every push to `main` (or tag `v*`, or manual **Run workflow**) triggers:
1. **Analyze & Test (`test`)**: Removes stale `test/widget_test.dart`, runs `flutter pub get`, `flutter analyze --no-fatal-infos --no-fatal-warnings`, and `flutter test`.
2. **Parallel Clean-Room Platform Builds**:
   - **Android** (`MagicBrowser-Android-v<version>.apk`) — generates clean AGP 9.0 runner, applies `ci_overrides/android/`, patches `minSdk = 24` & `com.shibaji.magic`, caches Gradle, retries on Maven `429`.
   - **Windows** (`MagicBrowser-Windows-v<version>.zip`) — generates clean Windows runner, defines `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` for MSVC 14.52.
   - **macOS** (`MagicBrowser-macOS-v<version>.zip`) — generates clean macOS runner, sets bundle ID & generates macOS launcher icons.
   - **Linux** (`MagicBrowser-Linux-v<version>.tar.gz`) — installs GTK/WebKit/JSON-glib deps, generates clean Linux runner, sets `APPLICATION_ID`.
3. **Partial-Success Release (`publish_release`)**:
   - Publishes **immediately** with **every platform that succeeded**.
   - Any failed platform is marked **`Pending / On Hold`** in the Release Notes status table so a single runner failure never blocks your launch.

### 4. Shipping a New Version (Release Checklist)
1. Bump version in **both** files:
   - `pubspec.yaml` → `version: X.Y.Z+BUILD`
   - `lib/config/app_meta.dart` → `version = 'X.Y.Z'`, `buildNumber = BUILD`
2. Update `test/app_meta_test.dart` to match the new version.
3. Add a concise entry to **Version Highlights** in `README.md` and **Release History** in `DEVELOPER_GUIDE.md`.
4. Commit and push to `main`:
   ```bash
   git add -A
   git commit -m "Release vX.Y.Z"
   git push origin main
   ```
5. Optionally tag the release:
   ```bash
   git tag vX.Y.Z && git push origin vX.Y.Z
   ```

---

## Local Development Setup

```bash
# Generate platform runners locally
flutter create . --org com.shibaji --project-name magic_browser --platforms=android,ios,windows,macos,linux

# Install packages & generate app icons
flutter pub get
dart run flutter_launcher_icons

# Run tests & launch
flutter test
flutter run -d macos     # or windows / linux / android / ios
```

> **macOS CocoaPods tip:** If `flutter run -d macos` reports CocoaPods broken or missing, run:
> ```bash
> brew install cocoapods && brew link --overwrite cocoapods
> cd macos && pod install --repo-update && cd ..
> ```

---

## Key Features & Auto-Update

- **Brave-Style Browsing**: Multi-tab **Normal + Incognito (Private)** tabs, bookmarks, history, Brave Search / DuckDuckGo / Google / Bing selector, Desktop/Mobile User-Agent, Pull-to-Refresh, Find in Page, Reader Mode, Night Web filter.
- **Default-ON Shields**: Ad, tracker & popup blocking (`AdBlockerService`), HTTPS-Only upgrade, Do Not Track (`DNT: 1`), live blocked counter badge.
- **Media & Background Play**: Page Visibility API override + `MediaSession` controls keep audio/video playing when minimizing or locking the screen; native Android PiP (`MainActivity.kt`) + Auto-PiP + HTML5 PiP fallback.
- **Direct Stream Video Downloader & 144p–4K Converter**: Detects unencrypted HTML5 MP4/WebM and non-DRM HLS (`.m3u8`) / DASH (`.mpd`) streams; lets you rename the file and download as **Original** or auto-convert via **FFmpeg 9.1** (`144p`–`2160p`).
- **Auto-Update (`imshibaji/MagicBrowser`)**: Checks GitHub Releases on startup (and via **Settings → Check for Updates Now**), downloads the matching OS build, replaces & relaunches automatically on Windows/macOS/Linux, and launches the native `FileProvider` APK installer on Android (Android OS requires one-tap confirmation).

### Compliance Note
Magic Browser **only tracks standard, unencrypted / non-DRM web video streams**. DRM-protected streams (Widevine, FairPlay, encrypted EME `mediaKeys`) are intentionally skipped.

---

## Version Highlights (Changelog)

| Version | Highlights |
| :--- | :--- |
| `v1.0.17` | Fixed **macOS webpages not loading** (added `ci_overrides/macos/` network & download entitlements + Android-guarded `useShouldInterceptRequest`/`useHybridComposition`), **hidden native macOS titlebar** (`fullSizeContentView` with traffic lights inside the tab strip), and added visible main-frame `onReceivedError` retry overlay. |
| `v1.0.16` | Fixed blank-screen startup crash on Desktop & slow storage: made `PullToRefreshController` mobile-only (`AppMeta.isMobilePlatform`), initialized first tab without `setState()` in `initState()`, and moved `settings.load()` after `runApp()`. |
| `v1.0.15` | Full **Brave-style Desktop & Mobile Browser UI overhaul**: removed `NavigationRail`/`NavigationBar` wrapper, added Desktop tab strip + pill Omnibox with inline Shield/Video badges + bookmarks bar, Mobile top Omnibox + bottom action bar, and full-bleed scenic **New Tab Page** (`assets/images/ntp_wallpaper.png`) with shortcuts, floating search pill, and frosted glass Stats / Media / Magic Shield cards. |
| `v1.0.14` | Patched Android CI `compileSdk = 37` (required by `permission_handler_android` under `:app:checkReleaseAarMetadata`). |
| `v1.0.13` | Clean-room fresh package: added `.gitignore` & `analysis_options.yaml`, patched AGP 9 `proguard-android-optimize.txt` in `build_android`, fixed Windows MSVC 14.52 CMake macro ordering in `build_windows`, and added `NormalTheme` + `<queries>` to `ci_overrides/android/.../AndroidManifest.xml`. |
| `v1.0.12` | Finalized permanent **GitHub Launching & Release Guide** in `README.md` and complete architecture/development guide in `DEVELOPER_GUIDE.md` with release history placed at the end. |
| `v1.0.11` | Fixed AGP 9.0 `kotlinOptions` error & Windows MSVC 14.52 `<experimental/coroutine>` error; added **partial-success GitHub Releases** (publishes succeeded OS builds immediately and lists failed ones as `Pending / On Hold`). |
| `v1.0.10` | Clean-room CI/CD overhaul: moved Android overrides to `ci_overrides/android/`, fresh runner generation per OS, Gradle cache + Maven `429` retry loop, per-OS launcher icon configs, automatic stale `widget_test.dart` cleanup. |
| `v1.0.9` | Fixed `flutter_launcher_icons` CI failure (`PathNotFoundException` for missing `ios/` folder) and added `remove_alpha_ios: true`. |
| `v1.0.8` | Wired Auto-Update directly to `imshibaji/MagicBrowser` with platform-wise **Download → Install → Restart**. |
| `v1.0.7` | Fixed `flutter analyze` errors (escaped `\n` literals and removed `await` on `void` `FFmpegKitConfig.enableLogCallback(null)`). |
| `v1.0.6` | Added GitHub Actions CI/CD, `AutoUpdateService`, and `test/app_meta_test.dart`. |
| `v1.0.5` | Multi-platform adaptive `NavigationRail` / `NavigationBar` shell and package ID `com.shibaji.magic`. |
| `v1.0.4` | Rebranded to Magic Browser, added custom icon asset and Day/Night/Auto Theme. |
| `v1.0.3` | Background Video/Audio Play, native Android PiP + Auto-PiP, Find in Page, Reader Mode, Night Web, Pull-to-Refresh. |
