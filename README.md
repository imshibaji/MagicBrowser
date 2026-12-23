# Magic Browser

**Package / Organization ID:** `com.shibaji.magic`  
**Official Repository:** [https://github.com/imshibaji/MagicBrowser](https://github.com/imshibaji/MagicBrowser)  
**Platforms:** Android (`minSdk 24+`, `compileSdk 37`) • iOS (`15.0+`) • Windows • macOS • Linux  
**Full Internals & Bug-Fix Runbook:** [`DEVELOPER_GUIDE.md`](DEVELOPER_GUIDE.md)

Magic Browser is a **multi-platform, Brave-style Flutter web browser** featuring a full-bleed scenic **New Tab Page** (`assets/images/ntp_wallpaper.png`), native **Desktop Tab Strip & hidden macOS titlebar**, **Mobile Top Omnibox & Bottom Action Bar**, default-ON **Magic Shields** (ad, tracker & popup blocking, HTTPS-Only, DNT), Normal & Private multi-tab browsing, **Day/Night/Auto Theme**, **Background Video & Audio Play**, **Picture-in-Picture (PiP)**, **direct non-DRM video stream tracking**, **144p–4K FFmpeg 9.1 conversion**, **partial-success GitHub Actions Releases**, and **in-app Auto-Update**.

---

## 1. GitHub Launching & Automated Release Guide

### First-Time Repository Setup
1. Open or create `https://github.com/imshibaji/MagicBrowser`.
2. Go to **Settings → Actions → General → Workflow permissions** and enable **Read and write permissions** (required so `GITHUB_TOKEN` can publish GitHub Releases).
3. Confirm `lib/config/app_meta.dart` matches:
   ```dart
   static const String githubRepo = 'imshibaji/MagicBrowser';
   static const String packageName = 'com.shibaji.magic';
   ```

### Clean-Room Push to `main`
Local generated folders (`android/`, `ios/`, `macos/`, `linux/`, `windows/`, `build/`, `.dart_tool/`) are excluded by `.gitignore` so GitHub Actions always compiles from clean official Flutter runners plus `ci_overrides/`.

```bash
git add -A
git commit -m "Launch Magic Browser v1.0.19"
git branch -M main
git push origin main
```

If Git rejects the push because remote `main` has older commits (`non-fast-forward` / `fetch first`):
```bash
git push --force-with-lease origin main
# or overwrite remote main directly with your clean local release:
git push -f origin main
```

### CI/CD Pipeline (`.github/workflows/ci-release.yml`)
Every push to `main`, `v*` tag, or manual **Run workflow** triggers:
1. **Analyze & Test (`test`)**: Removes stale `test/widget_test.dart`, runs `flutter pub get`, `flutter analyze --no-fatal-infos --no-fatal-warnings`, and `flutter test`.
2. **Parallel Clean-Room Platform Builds**:
   - **Android (`MagicBrowser-Android-v<ver>.apk`)**: Generates clean AGP 9 runner, copies `ci_overrides/android/`, patches `compileSdk = 37`, `minSdk = 24`, `com.shibaji.magic`, patches `flutter_inappwebview_android` ProGuard for AGP 9, caches Gradle, retries on Maven `429`.
   - **Windows (`MagicBrowser-Windows-v<ver>.zip`)**: Generates clean Windows runner and injects `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` right after `project(...)` in `windows/CMakeLists.txt`.
   - **macOS (`MagicBrowser-macOS-v<ver>.zip`)**: Generates clean macOS runner, copies `ci_overrides/macos/` (network/file entitlements + hidden native titlebar), sets bundle ID, and generates macOS icons.
   - **Linux (`MagicBrowser-Linux-v<ver>.tar.gz`)**: Installs GTK/WebKit/JSON-glib dependencies, generates clean Linux runner, sets `APPLICATION_ID`.
3. **Partial-Success Release (`publish_release`)**: Publishes **immediately** with every platform that succeeded and marks any failed platform as **`Pending / On Hold`** in the release notes table.

### Shipping a New Version Checklist
1. Bump version consistently in `pubspec.yaml`, `lib/config/app_meta.dart`, `test/app_meta_test.dart`, `README.md`, and `DEVELOPER_GUIDE.md`.
2. Commit and push to `main` (optionally tag `git tag vX.Y.Z && git push origin vX.Y.Z`).

---

## 2. Local Development Launch Commands

```bash
# Generate platform runners & copy verified overrides
flutter create . --org com.shibaji --project-name magic_browser --platforms=android,ios,windows,macos,linux
cp -r ci_overrides/android/* android/
cp -r ci_overrides/macos/* macos/
rm -f android/app/src/main/kotlin/com/shibaji/magic_browser/MainActivity.kt

# Install dependencies & generate app icons
flutter pub get
dart run flutter_launcher_icons

# Patch local Android pub-cache for AGP 9 (macOS command)
find "$HOME/.pub-cache/hosted/pub.dev" -path "*/flutter_inappwebview_android-*/android/build.gradle" -exec sed -i '' 's/proguard-android\.txt/proguard-android-optimize.txt/g' {} +

# Run tests & launch
flutter test
flutter run -d macos      # or android / ios / windows / linux
```

For troubleshooting Android Studio, Emulator locks, CocoaPods/Ruby 2.6, SwiftCompile cache, macOS network sandbox, and Windows MSVC errors, see the **Bug-Fixing Command & Code Runbook** in [`DEVELOPER_GUIDE.md`](DEVELOPER_GUIDE.md).

---

## 3. Google Play Store Quick Overview

To publish **Magic Browser (`com.shibaji.magic`)** on your own Google Play Console account:
1. Create an upload keystore (`keytool`) and configure `android/key.properties` + `signingConfigs.release` in `android/app/build.gradle.kts`.
2. **Important Policy Step:** Remove `<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />` from `AndroidManifest.xml` for the Play Store build (Google Play handles updates directly and strictly restricts self-updating APKs).
3. Build the signed App Bundle:
   ```bash
   flutter build appbundle --release
   ```
   Upload `build/app/outputs/bundle/release/app-release.aab` to **Google Play Console**.
4. Complete Store Listing (icon, 1024×500 feature graphic, phone/tablet screenshots), Privacy Policy URL, Data Safety, Content Rating, and required testing track before promoting to Production.

Full step-by-step instructions are in [`DEVELOPER_GUIDE.md`](DEVELOPER_GUIDE.md).

---

## 4. Key Features & Compliance

- **Brave-Style Desktop & Mobile Chrome**: Desktop tab strip with macOS traffic lights integrated into the tab bar, wide pill Omnibox with inline Shield & Video Detector badges, horizontal bookmarks bar; Mobile top Omnibox + bottom action bar (`<`, `>`, `+`, `[Tab count]`, `⋮`).
- **Scenic New Tab Page**: Bundled alpine wallpaper, Top Sites shortcuts (`+ Add site`), floating search pill, and frosted glass **STATS**, **MEDIA & DOWNLOADS**, and **MAGIC SHIELD** cards.
- **Privacy & Media**: Default-ON ad/tracker/popup blocking, HTTPS-Only, DNT, Normal & Private multi-tab browsing, Background Play, native Android PiP + Auto-PiP, Find in Page, Reader Mode, Night Web.
- **Video Stream Downloader & 144p–4K Converter**: Detects unencrypted MP4/WebM and non-DRM HLS/DASH streams; supports custom file naming and FFmpeg 9.1 conversion (`Original`, `144p`–`2160p`).
- **Compliance Note**: Magic Browser **only tracks standard, unencrypted / non-DRM web video streams**. DRM-protected streams (Widevine, FairPlay, encrypted EME `mediaKeys`) are intentionally skipped.

---

## 5. Version Updates (Changelog)

| Version | Highlights |
| :--- | :--- |
| `v1.0.30` | Removed **New Tab Group**, upgraded **Right-Click Context Menu** to a compact native browser-style popup anchored at the cursor (`Open link in new tab`, `private tab`, `new window`, `Download video`, `Copy link`, `Back`, `Forward`, `Reload`), and rebuilt **Auto-Update** into a reliable two-step **Download Locally → Install Update** flow (`MagicBrowser/Updates/` + `Open Folder` + fixed desktop staging/quarantine scripts with `update.log`). |
| `v1.0.29` | Added **Normal Tab Session Restore & Caching** (all non-private tabs restore their last visited URL, title, group, and active tab on relaunch) while enforcing **zero cache, zero storage, zero history, and automatic wipe on close** for all Private tabs. |
| `v1.0.28` | Restricted **PiP strictly to actively playing videos** (disabled on normal webpages and paused videos) with a live `onVideoPlaybackChanged` bridge and pure black backdrop isolating only the playing video frame. |
| `v1.0.27` | Fixed **0.1 MB corrupted video downloads** (auto-sniffs `#EXTM3U` HLS playlists and routes to FFmpeg, rejects HTML/login pages), upgraded **YouTube background play** (`AT_DOCUMENT_START` injection + auto-pause guard + resume hook), added **right-click / long-press context menu** (New Tab, Private Tab, New Window, New Tab Group, Download Video, Copy Link), and made the floating red **Download button draggable** anywhere inside SafeArea. |
| `v1.0.26` | Fixed single-quoted string newline escapes (`\r\n` / `\n`) inside `lib/services/auto_update_service.dart` that caused the macOS/desktop Dart snapshot compile error. |
| `v1.0.25` | Hardened **in-app Auto-Update**: strictly selects `.apk` (never `.aab`) on Android, adds 3-attempt CDN retry with file-size verification, checks Android `canRequestPackageInstalls()` permission, prevents dialog overflow from long signed URLs, and adds a full troubleshooting roadmap in `DEVELOPER_GUIDE.md`. |
| `v1.0.24` | Fixed macOS/desktop build error (`_enterVideoPipForActiveTab()` now returns `Future<bool>` and guards native PiP isolation to `AppMeta.isAndroid` so desktop/iOS fall back cleanly to HTML5 PiP). |
| `v1.0.23` | Upgraded **Android video tracking & downloading** (scans `data-src`, `og:video`, `<a href>` links, merges video metadata, sends `Referer` + `Origin` + page/CDN cookies, adds 403 hotlink fallback & FFmpeg `-reconnect 1`, hooks `onDownloadStartRequest`, re-scans on Download tap) and **dynamic video-dimension PiP** (highlights only the active `<video>` player at its exact clamped aspect ratio inside Android PiP, hiding browser chrome until exit). |
| `v1.0.22` | Fixed **mobile SafeArea & floating Download button clipping**: moved the floating red Download button inside the `Expanded` browser viewport `Stack` with `SafeArea(minimum: EdgeInsets.all(14))` so it never goes off-screen or overlaps navigation bars, and enabled full horizontal/vertical `SafeArea` on mobile top & bottom bars. |
| `v1.0.21` | Added **Magic VPN** (`VpnScreen` + `VpnService`) with **Enable / Disable** toggle and **two modes across all platforms**: **Browser-Only** (routes in-app browser & download proxy config via `ProxyController` on Android) and **Full-System** (native Android `MagicVpnService` TUN + system consent prompt; `wg-quick`/NetworkManager/WireGuard CLI/Settings integration on macOS, Windows, Linux; `.conf` export & `NEPacketTunnelProvider` guide on iOS). Added VPN controls inside Settings & the Shields panel. |
| `v1.0.20` | Added **built-in Local Video Player** (`LocalVideoPlayerScreen` via loopback HTTP `Range`/`206` streaming inside `InAppWebView`, zero extra plugins), **live MB / Total MB size badge** (`sizeSummary`), dedicated local `MagicBrowser/Downloads` folder with visible path, and **Share / Reveal in Folder** button (native Android `FileProvider` share sheet + Finder/Explorer/Linux folder reveal). |
| `v1.0.19` | Added **cross-platform floating red Download button** (auto-appears whenever non-DRM video streams are detected on Android, iOS, Windows, macOS, Linux), injected `kVideoSnifferUserScript` at `AT_DOCUMENT_START`, added `onLoadResource` hook, and upgraded JS sniffer with `PerformanceResourceTiming` + same-origin iframe scanning. |
| `v1.0.18` | Expanded `README.md` and `DEVELOPER_GUIDE.md` with complete launch details, full bug-fixing command/code runbook, Google Play Store publishing checklist, and version updates kept at the very end. |
| `v1.0.17` | Fixed **macOS webpages not loading** (`ci_overrides/macos/` entitlements + Android-only WebView flags), **hidden native macOS titlebar** (`fullSizeContentView`), macOS traffic-light tab padding, and visible `onReceivedError` retry overlay. |
| `v1.0.16` | Fixed blank-screen startup risk: `PullToRefreshController` restricted to mobile (`AppMeta.isMobilePlatform`), non-blocking `settings.load()` after `runApp()`, safe initial tab creation. |
| `v1.0.15` | Full **Brave-style Desktop & Mobile UI overhaul**: removed `NavigationRail`/`NavigationBar`, added Desktop tab strip/Omnibox/bookmarks bar, Mobile top Omnibox + bottom bar, and full-bleed scenic **New Tab Page**. |
| `v1.0.14` | Patched Android CI `compileSdk = 37` (required by `permission_handler_android` under `:app:checkReleaseAarMetadata`). |
| `v1.0.13` | Clean-room fresh package: added `.gitignore` & `analysis_options.yaml`, AGP 9 `proguard-android-optimize.txt` patch, Windows CMake macro ordering fix, `NormalTheme` + `<queries>` in AndroidManifest. |
| `v1.0.12` | Reorganized permanent GitHub Launching & Release Guide in `README.md` and architecture docs in `DEVELOPER_GUIDE.md`. |
| `v1.0.11` | Fixed AGP 9 `kotlinOptions` & Windows MSVC 14.52 coroutine error; enabled partial-success GitHub Releases (`Pending / On Hold`). |
| `v1.0.10` | Clean-room CI/CD overhaul with `ci_overrides/android/`, Gradle cache + Maven `429` retry, per-OS icon configs. |
| `v1.0.9` | Scoped `flutter_launcher_icons` per OS job and added `remove_alpha_ios: true`. |
| `v1.0.8` | Connected Auto-Update directly to `imshibaji/MagicBrowser` (Download → Install → Restart). |
| `v1.0.7` | Fixed `flutter analyze` multiline string escapes and `await` on void. |
| `v1.0.6` | Added GitHub Actions CI/CD, `AutoUpdateService`, and `test/app_meta_test.dart`. |
| `v1.0.5` | Initial multi-platform shell and package ID `com.shibaji.magic`. |
| `v1.0.4` | Rebranded to Magic Browser, custom icon asset, Day/Night/Auto Theme. |
| `v1.0.3` | Background Play, Android PiP + Auto-PiP, Find in Page, Reader Mode, Night Web, Pull-to-Refresh. |
