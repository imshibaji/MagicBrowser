# Magic Browser (`v1.0.33`)

Fast, multi-platform Flutter browser (`com.shibaji.magic`) with Brave-style Shields, normal/private tabs, background media play, active-video PiP, non-DRM stream capture with size estimates, 144p–4K converter, history & cache manager, VPN, and two-step auto-update.

* **Repository:** `https://github.com/imshibaji/MagicBrowser`

* **Version:** `1.0.31+32`

* **Full Developer Guide, Signing & Troubleshooting:** [`DEVELOPER_GUIDE.md`](DEVELOPER_GUIDE.md)

## 1. Initial Project Setup

```
git clone https://github.com/imshibaji/MagicBrowser.git
cd MagicBrowser
flutter pub get







```

If platform runner folders are missing (clean-room repo), generate them once:

```
flutter create . --org com.shibaji --project-name magic_browser --platforms=android,ios,macos,windows,linux
cp -r ci_overrides/android/* android/
cp -r ci_overrides/macos/* macos/







```

## 2. Install Platform Drivers & Dependencies

* **Android:** Install Android SDK (`compileSdk 37`, `minSdk 24`) and Java 17 via Android Studio or `sdkmanager`. For AGP 9 compatibility with `flutter_inappwebview_android`:

  ```
  # macOS
  sed -i '' 's/proguard-android\.txt/proguard-android-optimize.txt/g'     "$HOME/.pub-cache/hosted/pub.dev/flutter_inappwebview_android-"*/android/build.gradle
  
  
  
  
  
  
  
  ```

* **macOS / iOS:** Install Xcode and Homebrew CocoaPods, then install pods:

  ```
  brew install cocoapods
  cd macos && pod install && cd ..
  # For iOS:
  cd ios && pod install && cd ..
  
  
  
  
  
  
  
  ```

* **Linux:**

  ```
  sudo apt-get update
  sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libwebkit2gtk-4.1-dev libjson-glib-dev
  
  
  
  
  
  
  
  ```

* **Windows:** Install Visual Studio Desktop development with C++ workload (the CI workflow automatically applies the MSVC coroutine flag in `windows/CMakeLists.txt`).

## 3. Run Locally

```
flutter run -d android
flutter run -d ios
flutter run -d macos
flutter run -d windows
flutter run -d linux







```

## 4. Quick Deployment & Application Launch Guide

### Local Builds

* **Android Play Store Bundle (`.aab`):**

  ```
  flutter build appbundle --release
  
  
  
  
  
  
  
  ```

  Output: `build/app/outputs/bundle/release/app-release.aab` *(requires `android/key.properties` pointing to `../../magic-browser-upload.jks` with `keyAlias=upload` — see `DEVELOPER_GUIDE.md` Section 5C).*

* **Android Direct APK (`.apk`):**

  ```
  flutter build apk --release
  
  
  
  
  
  
  
  ```

  Output: `build/app/outputs/flutter-apk/app-release.apk`

* **Desktop Builds:**

  ```
  flutter build macos --release
  flutter build windows --release
  flutter build linux --release
  
  
  
  
  
  
  
  ```

### Automated GitHub Actions Release (All Platforms)

1. In GitHub → **Settings → Actions → General**, enable **Read and write permissions**.

2. Add Android signing secrets under **Settings → Secrets and variables → Actions**:
   `android_key_store_base64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
   *(Optional macOS Developer ID secrets: `MACOS_CERT_P12_BASE64`, `MACOS_CERT_PASSWORD`, `MACOS_SIGN_IDENTITY`.)*

3. Push to `main` (or push a tag like `v1.0.40`):

   ```
   git add .
   git commit -m "Release v1.0.40"
   git push origin main
   git tag v1.0.40 && git push origin v1.0.40
   
   
   
   
   
   
   
   ```

4. Completed installers appear automatically under **GitHub Releases** (`MagicBrowser-Android-v*-arm64-v8a.apk`, `MagicBrowser-macOS-v*.zip`, `MagicBrowser-Windows-v*.zip`, `MagicBrowser-Linux-v*.tar.gz`).

## 5. Latest Release

* **`v1.0.31` (2026-12-23):** Prevented duplicate right-click context menus, added persistent Converted Videos list in `ConverterScreen`, added `HistoryCacheScreen` (browse history & cache details), fixed Download sheet `SafeArea`, and added stream duration/size estimates (`144p`–`4K`). Full history is in [`DEVELOPER_GUIDE.md`](DEVELOPER_GUIDE.md).

* **`v1.0.33` (2026-12-24):** Added InShot-style download features: HTTP `Range` Pause/Resume, live speed & ETA readout, Retry for failed/cancelled downloads, direct audio detection (`.mp3`/`.m4a`/`.aac`/`.ogg`/`.wav`/`.flac`), in-dialog stream Preview before download, and `--split-per-abi` Android APK builds in CI (\~50–70 MB `arm64-v8a` while keeping FFmpeg).

* **`v1.0.35` (2026-12-24):** Redesigned Detected Streams into stacked Media Tile Cards (thumbnail with format & duration badge, 2-line title, resolution/size/duration chips, bottom Preview + Download buttons) and fixed metadata merging (`duration`, `posterUrl`, `contentLength`) plus automatic background `HEAD` size probing for direct streams.

* **`v1.0.36` (2026-12-24):** Added automatic **Multi-Part Clip Grouping & Merge** for non-DRM videos with the same/similar name (`Merge All` banner in Detected Streams + FFmpeg concat with lossless `-c copy` and automatic re-encode fallback).

* **`v1.0.37` (2026-12-24):** Added smart fullscreen video rotation (`16:9` → Landscape, `9:16` → Portrait + manual Rotate button) in both `LocalVideoPlayerScreen` and web fullscreen playback, and switched downloads to run in the background with a compact live progress bar inside the main browser instead of auto-opening the Downloads panel.

* **`v1.0.38` (2026-12-24):** Fixed missing `_streamMetaChip()` method definition in `lib/screens/browser_screen.dart` that broke macOS/multi-platform kernel compilation.

* **`v1.0.39` (2026-12-24):** Added real video thumbnail previews in Downloads (with duration badge & `og:image` fallback), muted-by-default stream Preview with Mute/Unmute toggle, automatic source-file deletion after video conversion, default 3 parallel downloads, and 250ms debounced DOM sniffer for faster browsing.

* **`v1.0.40` (2026-12-24):** Restored missing `_normalizeGroupTitle()` helper method definition in `lib/screens/browser_screen.dart`.

### v1.0.41+42

* Modularized all oversized Dart files so every file in `lib/` is under 600 lines (`browser_screen.dart` → 9 focused modules, `download_manager.dart` → 4 focused modules, `new_tab_page.dart` → 2 focused modules).

### v1.0.42+43

* Added Android foreground `mediaPlayback` service (`BackgroundMediaService.kt`) with `PARTIAL_WAKE_LOCK`, `POST_NOTIFICATIONS`, and Play/Pause/Stop notification controls.

* Added Dart `BackgroundMediaService` bridge wired to browser lifecycle for continuous background audio on any website (including YouTube web) when minimized or screen-off.

* Added iOS `UIBackgroundModes: audio` snippet in `ci_overrides/ios/Runner/Info.plist.audio_bg.xml`.

* Verified video-only PiP frame isolation (enabled only when a video is playing).

### v1.0.43+44

* Fixed extension field `_probeDio` by moving it into `_BrowserScreenState`.

* Fixed `getDownloadsDirectory(category: 'Videos')` shadowing inside `download_adaptive_merge.dart` using `this.getDownloadsDirectory(...)`.

* Made `DownloadAdaptiveMergeExt` public so `mergeMultipleVideos` is accessible across modules.

* Updated `SettingsScreen` and `VpnScreen` widget test expectations.

### v1.0.44+45

* Fixed YouTube 'Something went wrong. Refresh or try again later' by restricting `HTMLMediaElement.prototype.pause` interception strictly to backgrounded state and skipping `fetch`/`XHR` monkey-patching on YouTube.

* Added Brave-style `youtubeAdCleanupJs` (hides promo/banner slots, auto-clicks Skip buttons, and safely fast-forwards active ad segments) + `safeMediaWhitelist` so core playback APIs are never blocked.

* Added `window.__vbForcePauseMedia()` so Android notification Pause/Stop always responds immediately.

### v1.0.45+46

* Restored native Chrome/Brave/Safari right-click context menu (Copy, Cut, Paste, Select All, Copy/Save Image, Inspect Element) and exact text selection by removing `e.preventDefault()` hijacking in `context_menu_js.dart` and enabling `isInspectable: true`.

* Fixed YouTube 'Something went wrong. Refresh or try again later' on macOS WKWebView by switching `userAgentDesktop` to Safari/macOS (matching WKWebView), adding `unlessTopUrl` exclusions for `youtube.com`/`youtu.be` on network `BLOCK` rules, and replacing `currentTime = duration` seeks with safe mute + playbackRate ad-skip.

* Restricted `visibilitychange`/`pagehide`/`freeze` event interception strictly to `window.__vbIsAppBackgrounded === true`.

### v1.0.46+47

* Added OS-aware `BrowserEngineConfig` matching Brave Browser's per-platform engine stack (Chromium/Blink+V8 on Windows, macOS, Linux, Android; WebKit on iOS) with engine-matched active User-Agents.

* Wired `AppMeta.userAgentMobile` and `AppMeta.userAgentDesktop` to `BrowserEngineConfig` so Windows/Linux get Chromium UA while macOS WKWebView gets Safari 18 UA.

* Added `ci_overrides/chromium_cef/MIGRATION_GUIDE.md` with verified `webview_cef` / `flutter_chromium_webview` (Chromium 149 / CEF 149) native desktop migration steps.

* Added `test/config/browser_engine_config_test.dart` registered in `test/all_tests.dart`.

### v1.0.47+48

* Restored **Open in New Tab** / **Open in Private Tab** on right-click via smart hybrid `context_menu_js.dart` (triggers Magic Browser menu strictly on `<a href>` links with no active text selection; preserves native Chrome/Brave/Safari Copy, Cut, Paste, Select All, Copy/Save Image, and Inspect Element everywhere else).

* Confirmed non-DRM Video Downloader FAB, Detected Videos Sheet, and Multi-Part Clip Grouping & Merge remain fully active on all non-DRM public sites.

### v1.0.48+49

* Added Android foreground `dataSync` download service (`BackgroundDownloadService.kt`) with `PARTIAL_WAKE_LOCK` and live status bar progress notifications (percentage, active count, speed).

* Added throttled Dart `BackgroundDownloadService` bridge wired to `DownloadManager._emitChange()`.

* Added live search bar and `All / Videos / Audio / Files` category filter chips with counts to `DownloadsScreen`.

* Added `test/services/background_download_service_test.dart` registered in `test/all_tests.dart`.

### v1.0.49+50

* Fixed mobile/desktop bug where **Open link in new tab** opened thumbnail/icon images instead of the parent `<a href>` link URL.

* Added `window.__vbGetLastTouchTarget()` in `context_menu_js.dart` and updated `onLongPressHitTestResult` to strictly separate `href` (link) from `src` (image/thumbnail) and skip `UNKNOWN_TYPE` / `EDIT_TEXT_TYPE` so native text selection works smoothly.

* Separated **Open image in new tab** and **Copy image address** into dedicated context menu items in `browser_menus.dart`.

* Moved `_showShieldsPanel()` to `browser_sheets.dart` so all Dart files remain well under 600 lines.

### v1.0.50+51
- Fixed macOS WKWebView & cross-platform right-click **Open link in new tab** / **Open link in private tab** / **Open link in new window** / **Open image in new tab** menu by normalizing Text/SVG nodes via `parentElement`, capturing `contextmenu` & `mousedown` on `window`, and enabling `forMainFrameOnly: false` with an `onLoadStop` injection fallback.
