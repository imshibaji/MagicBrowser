# Developer Guide — Magic Browser (`v1.0.31`)

* **App Name:** Magic Browser

* **Package / Bundle ID:** `com.shibaji.magic`

* **Official Repository:** `https://github.com/imshibaji/MagicBrowser`

* **Current Version:** `1.0.31+32`

* **Target Platforms:** Android (`minSdk 24`, `compileSdk 37`), iOS (`15.0+`), Windows, macOS, Linux

For GitHub Actions launching and high-level features, see [`README.md`](README.md).

## 1. Architecture Overview

```
MagicBrowserApp (MaterialApp • live Day / Night / Auto ThemeMode)
 └── HomeShell (Full-screen browser host • startup AutoUpdateService check)
      └── BrowserScreen (Responsive Chrome: Desktop >= 760px | Mobile < 760px)
           ├── Desktop Chrome: Tab Strip (macOS traffic lights) → Pill Omnibox → Bookmarks Bar
           ├── Mobile Chrome:  Top Omnibox (Shield + Video badge) → Bottom Browser Bar
           ├── NewTabPage (Alpine wallpaper • Shortcuts • Search Pill • Glass Stats/Media/Shield cards)
           ├── InAppWebView (AdBlockerService + VideoSnifferJs + BackgroundMediaJs + onReceivedError)
           ├── PipService ↔ MainActivity.kt (MethodChannel com.vidbrowser/pip)
           ├── BrowserStorageService (Bookmarks & History JSON)
           └── Clean Navigator routes:
                ├── DownloadsScreen (Dio / FFmpeg -c copy → Auto-chain 144p–4K transcode)
                ├── ConverterScreen (FFprobe inspect • FFmpeg 9.1 libx264 144p–4K • Gallery export)
                └── SettingsScreen (BrowserSettingsService JSON • Updates • Clear Data)
```

## 2. Project Structure

| Path | Responsibility |
| ----- | ----- |
| `lib/main.dart` | Calls `runApp()` immediately (non-blocking) and loads saved settings asynchronously. |
| `lib/config/app_meta.dart` | App name, package ID, version, GitHub repo, platform helpers (`isAndroid`, `isMacOS`, `isDesktopPlatform`, `isMobilePlatform`), and User-Agents. |
| `lib/models/video_models.dart` | `DetectedVideo`, `ResolutionPreset` (`144p`–`2160p`), `DownloadTaskItem`, `LocalMediaDetails`. |
| `lib/screens/home_shell.dart` | Full-screen browser container + startup auto-update check dialog + route navigation. |
| `lib/screens/browser_screen.dart` | Responsive Brave-style Desktop/Mobile browser, multi-tab Normal & Private, inline Shield/Video badges, error retry overlay. |
| `lib/screens/new_tab_page.dart` | Full-bleed scenic New Tab Page with shortcuts, floating search bar, and dark frosted glass dashboard cards. |
| `lib/screens/downloads_screen.dart` | Download queue, conversion progress, and Gallery export. |
| `lib/screens/converter_screen.dart` | Standalone local video inspector and `144p`–`4K` FFmpeg transcoder. |
| `lib/screens/settings_screen.dart` | Persistent Day/Night, Shields, media, search engine, updates, and clear-data settings. |
| `lib/services/ad_blocker_service.dart` | Domain/keyword blocklist, native `ContentBlocker` rules, cosmetic DOM cleanup JS. |
| `lib/services/background_media_js.dart` | Visibility API override, `MediaSession`, HTML5 PiP, Reader Mode, Night Web. |
| `lib/services/video_sniffer_js.dart` | Detects non-DRM MP4/WebM/HLS/DASH streams (skips Widevine/FairPlay/EME DRM). |
| `lib/services/download_manager.dart` | Direct downloads via `dio`, adaptive stream remux via FFmpeg, auto-chained transcode, Gallery export via `gal`. |
| `lib/services/video_converter_service.dart` | FFprobe metadata + FFmpeg 9.1 transcoding (`libx264`, `aac`, `yuv420p`, `scale=-2:HEIGHT`, `+faststart`). |
| `lib/services/auto_update_service.dart` | GitHub Releases checker + OS-specific Download → Install → Restart. |
| `lib/services/pip_service.dart` | Android native PiP MethodChannel bridge (`com.vidbrowser/pip`). |
| `lib/services/browser_settings_service.dart` | JSON persistence for all user preferences. |
| `lib/services/browser_storage_service.dart` | JSON persistence for bookmarks and up to 100 history items. |
| `ci_overrides/android/` | Verified Android overrides (`AndroidManifest.xml`, `MainActivity.kt`, `file_paths.xml`). |
| `ci_overrides/macos/` | Verified macOS overrides (`DebugProfile.entitlements`, `Release.entitlements`, `MainFlutterWindow.swift`). |
| `.github/workflows/ci-release.yml` | Clean-room GitHub Actions pipeline (`test` → 4 OS builds → partial-success `publish_release`). |
| `assets/icon/magic_browser_icon.png` | Custom app launcher icon. |
| `assets/images/ntp_wallpaper.png` | Bundled offline alpine wallpaper for the New Tab Page. |
| `test/app_meta_test.dart` | Unit tests for branding, repo ID, version, and semantic version comparison. |

## 3. Bug-Fixing Command & Code Runbook

### A. Android — AGP 9 `proguard-android.txt` Error (`flutter_inappwebview_android`)

Error: `getDefaultProguardFile('proguard-android.txt') is no longer supported`

```
# macOS local fix
sed -i '' 's/proguard-android\.txt/proguard-android-optimize.txt/g' \
  "$HOME/.pub-cache/hosted/pub.dev/flutter_inappwebview_android-1.1.3/android/build.gradle"

# Linux / CI fix (already included in .github/workflows/ci-release.yml)
find "$HOME/.pub-cache/hosted/pub.dev" -path "*/flutter_inappwebview_android-*/android/build.gradle" \
  -exec sed -i "s/proguard-android\.txt/proguard-android-optimize.txt/g" {} +
```

### B. Android — `compileSdk = 37` & `minSdk = 24` (`:app:checkReleaseAarMetadata`)

* `permission_handler_android` requires `compileSdk = 37`.

* `ffmpeg_kit_flutter_new: ^6.0.0` requires `minSdk = 24`.

```
# In android/app/build.gradle.kts:
#   namespace = "com.shibaji.magic"
#   applicationId = "com.shibaji.magic"
#   compileSdk = 37
#   minSdk = 24
```

### C. Android Emulator — "Running multiple emulators with the same AVD"

```
killall -9 qemu-system-aarch64 2>/dev/null || true
adb kill-server && adb start-server
rm -f ~/.android/avd/<YOUR_AVD_NAME>.avd/*.lock
```

### D. Android Studio — Missing `sdk.dir` or Stale Runner

```
# Check android/local.properties contains both:
#   flutter.sdk=/Users/shibaji/flutter
#   sdk.dir=/Users/shibaji/Library/Android/sdk

# Reset local Android runner cleanly:
rm -rf android
flutter create . --org com.shibaji --project-name magic_browser --platforms=android
cp -r ci_overrides/android/* android/
rm -f android/app/src/main/kotlin/com/shibaji/magic_browser/MainActivity.kt
```

### E. macOS — Broken CocoaPods / System Ruby 2.6 `nkf` Build Failure

Never use `sudo brew` or system Ruby 2.6 `gem install cocoapods`. Remove leftover `.gem` shims and use Homebrew's CocoaPods:

```
rm -f ~/.gem/bin/pod ~/.gem/specifications/cocoapods-*.gemspec
brew reinstall cocoapods
brew link --overwrite cocoapods
hash -r
which pod && pod --version
```

### F. macOS — `SwiftCompile ... failed with exit code 0` / Stale DerivedData

```
flutter clean
rm -rf macos/Pods macos/Podfile.lock ~/Library/Developer/Xcode/DerivedData/Runner-*
flutter pub get
cd macos && pod install && cd ..
flutter run -d macos
```

### G. macOS — Webpages Not Loading & Hiding Extra Native Titlebar

Ensure `ci_overrides/macos/*` is copied into `macos/`:

```
cp -r ci_overrides/macos/* macos/
```

* `DebugProfile.entitlements` & `Release.entitlements` must contain `<key>com.apple.security.network.client</key><true/>`.

* `MainFlutterWindow.swift` applies:

  ```
  self.titleVisibility = .hidden
  self.titlebarAppearsTransparent = true
  self.styleMask.insert(.fullSizeContentView)
  self.isMovableByWindowBackground = true
  ```

### H. Windows — MSVC 14.52 `<experimental/coroutine>` Error

In `windows/CMakeLists.txt`, inject the macro **immediately after `project(...)`** (before `add_subdirectory(flutter)`):

```
add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)
```

*(Handled automatically in `.github/workflows/ci-release.yml`.)*

### I. Git Push Rejected (`fetch first` / `non-fast-forward`)

```
# Safe force push when replacing remote with a fresh clean-room release:
git push --force-with-lease origin main
# or:
git push -f origin main
```

## 4. Google Play Store Publishing Guide (Step by Step)

1. **Generate an Upload Keystore (keep secret & backed up):**

   ```
   keytool -genkey -v -keystore ~/magic-browser-upload.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. **Create `android/key.properties` (never commit to Git):**

   ```
   storePassword=YOUR_STORE_PASSWORD
   keyPassword=YOUR_KEY_PASSWORD
   keyAlias=upload
   storeFile=/Users/shibaji/magic-browser-upload.jks
   ```

3. **Wire Release Signing in `android/app/build.gradle.kts`:** Load `key.properties` into `signingConfigs.create("release")` and assign `signingConfig = signingConfigs.getByName("release")` inside `buildTypes.release`.

4. **Play Store Policy Cleanup (Important!):**

   * **Remove `REQUEST_INSTALL_PACKAGES`** from the Play Store `AndroidManifest.xml` (Google Play strictly restricts self-updating APKs; Play Store handles app updates).

   * Keep **in-app self-updater (`AutoUpdateService`) disabled** or pointing to Play Store for Play Store builds.

   * Ensure store listing and video features clearly state **non-DRM / user-authorized direct streams only**.

5. **Build the Signed App Bundle (`.aab`):**

   ```
   flutter clean
   flutter pub get
   flutter build appbundle --release
   ```

   Output: `build/app/outputs/bundle/release/app-release.aab`.

6. **Upload to Google Play Console (`https://play.google.com/console`):**

   * Pay one-time `$25` developer fee (if new account) & complete identity verification.

   * Create App → Name: **Magic Browser**, Default Language, Type: **App**, Free.

   * Complete **App Content**: Privacy Policy URL, Data Safety, Ads declaration, Content Rating (IARC), Target Audience.

   * Complete **Store Listing**: 512×512 PNG icon, 1024×500 feature graphic, short & full description, phone screenshots (2–8).

   * **Testing Requirement (Personal accounts created after Nov 2023):** Run a **Closed Testing** track with at least **12 opted-in testers for 14 continuous days** before applying for Production access.

   * Create a **Production** release → Upload `app-release.aab` → Roll out!

## 5. Core Engineering Standards

* **Versioning Rule**: Always bump version consistently across `pubspec.yaml`, `lib/config/app_meta.dart`, `test/app_meta_test.dart`, `README.md`, and `DEVELOPER_GUIDE.md`.

* **FFmpeg 9.1**: Always use `scale=-2:<HEIGHT>` for even widths with `yuv420p`; avoid removed `-vsync` (use `-fps_mode`); never `await` `FFmpegKitConfig.enableLogCallback(null)`.

* **Desktop WebView Safety**: Guard `PullToRefreshController`, `useShouldInterceptRequest`, and `useHybridComposition` to Android/mobile only so macOS/Windows/Linux never crash on startup.

* **Docs Rule**: Keep launch/developer/bug-fix details in the main sections, and keep version update history **at the very end** of both `README.md` and `DEVELOPER_GUIDE.md`.

## 5B. In-App Auto-Update Troubleshooting & Manual Roadmap

If an Android update detects a new version and starts downloading but fails at installation:

| Root Cause | Symptom | Permanent Fix |
| ----- | ----- | ----- |
| **Wrong asset picked (`.aab` instead of `.apk`)** | Downloads `*-android.aab` and fails to install | `.aab` is strictly for **Google Play Store upload**. In `AutoUpdateService._pickAssetForCurrentPlatform`, match **`.apk` only** (`!name.endsWith('.aab')`). |
| **GitHub CDN connection drop** | `HttpException: Connection closed while receiving data` | Use `Accept: application/octet-stream`, `followRedirects: true`, `maxRedirects: 10`, automatic **3-attempt retry**, delete partial files before retry, and verify downloaded file size before launching installer. |
| **Dialog overflow from long signed JWT URL** | `Later` and `Update & Restart` buttons pushed off screen | Wrap `AlertDialog.content` in `SingleChildScrollView`, cap error text to 4 lines, and strip `uri = ...` before displaying errors (`AutoUpdateService.formatFriendlyError`). |
| **Missing "Install unknown apps" permission** | Installer silently closes on Android 8+ | Check `packageManager.canRequestPackageInstalls()` in `MainActivity.kt` and open `Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES` when false. |
| **Different signing key (`App not installed`)** | Installer shows conflict error | Always sign GitHub release APKs with the **same release keystore** across versions. Debug-signed APKs cannot overwrite release-signed APKs. |

### Manual Fallback Steps (If an Older Installed Build Fails to Self-Update)

1. Open the app's GitHub Releases page (`https://github.com/imshibaji/MagicBrowser/releases/latest` or `VideoEditsPro/releases/latest`).

2. Download the **`.apk`** file (never `.aab`) manually in Chrome/browser.

3. Tap the downloaded `.apk` → allow **Install unknown apps** if prompted → tap **Update / Install**.

4. If Android shows **App not installed** due to signing mismatch (debug vs. release build), uninstall the old copy once and install the new signed `.apk`.

## 5C. Permanent Android Release Signing (GitHub Actions Secrets)

To prevent Android's **"App not installed / package conflicts with an existing package"** error across CI builds, every release APK must be signed with the **same permanent release keystore**.

### Required GitHub Secrets (`Settings` → `Secrets and variables` → `Actions`)

| Secret Name | Value |
| ----- | ----- |
| `android_key_store_base64` | Base64 string of `upload-keystore.jks` (single line, no line breaks). *(`ANDROID_KEYSTORE_BASE64` is also accepted as a fallback by the workflow.)* |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Key alias (e.g. `upload` for `magic-browser-upload.jks`) |
| `ANDROID_KEY_PASSWORD` | Key password |

### One-Time Keystore & Base64 Generation

```
keytool -genkey -v -keystore upload-keystore.jks \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias magicbrowser
```

* **macOS / Linux:**

  ```
  base64 -i upload-keystore.jks | tr -d '\n' > keystore_base64.txt
  ```

* **Windows (PowerShell):**

  ```
  [Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks")) | Set-Content -NoNewline keystore_base64.txt
  ```

### Notes & Migration

* `.github/workflows/ci-release.yml` decodes the keystore to `android/app/upload-keystore.jks`, generates `android/key.properties`, patches `android/app/build.gradle.kts` (Kotlin DSL, `import` before `plugins {}`, `keystoreProperties` loader before `android {}`), and deletes both sensitive files in an `if: always()` cleanup step.

* If `android_key_store_base64` is not yet configured, CI emits a warning and falls back to debug signing so builds keep running.

* **Important (first time only):** Uninstall any older differently-signed APK from your phone once before installing the newly signed APK. All future in-app updates (`Download Update` → `Install Update`) will then upgrade smoothly over the existing app.

### Which Key & Build Format to Use? (GitHub Release vs. Google Play Store)

| Distribution Channel | Output File | Which Keystore / Alias to Use | `REQUEST_INSTALL_PACKAGES` | How Users Update |
| ----- | ----- | ----- | ----- | ----- |
| **GitHub Releases** *(Direct Download / Sideload)* | **`.apk`** (`MagicBrowser-Android-v*.apk`) | Permanent **Release Key** (`magic-browser-release.jks`, or the same `magic-browser-upload.jks` stored in `android_key_store_base64`) — **must stay identical across all versions** | **Keep ON** (required for in-app auto-update) | In-app **Download Update → Install Update** |
| **Google Play Store** *(Internal / Closed / Production)* | **`.aab`** (`app-release.aab`) | **Upload Key** (`magic-browser-upload.jks`, `keyAlias=upload`, `storeFile=../../magic-browser-upload.jks`) — Google Play App Signing re-signs the final app for users | **Remove / Disable** (Play Store handles updates and restricts self-updating APKs) | Automatic via **Google Play Store** |

> **Tip:** You can safely use **`magic-browser-upload.jks`** (`keyAlias=upload`) for **both** Play Store uploads (via local `android/key.properties`) and GitHub Releases (encoded in `android_key_store_base64`) — OR keep a separate `magic-browser-release.jks` strictly for GitHub sideloads. Whichever key you choose for a channel, **never change it** after the first release.

### Local Build Signing Using Project-Root `magic-browser-upload.jks`

If `magic-browser-upload.jks` is stored directly in your project root directory (already ignored by `.gitignore` along with `key.properties`):

1. **Create `android/key.properties`:**

   ```
   storePassword=YOUR_STORE_PASSWORD
   keyPassword=YOUR_KEY_PASSWORD
   keyAlias=upload
   storeFile=../../magic-browser-upload.jks
   ```

   *(Paths inside `android/app/build.gradle.kts` resolve relative to `android/app/`, so a keystore in the project root uses `../../magic-browser-upload.jks`. Use `magic-browser-release.jks` only if you deliberately keep a separate keystore for GitHub APK builds.)*

2. **Wire release signing in `android/app/build.gradle.kts`:**

   ```
   import java.util.Properties
   import java.io.FileInputStream

   plugins {
       id("com.android.application")
       id("kotlin-android")
       id("dev.flutter.flutter-gradle-plugin")
   }

   val keystoreProperties = Properties()
   val keystorePropertiesFile = rootProject.file("key.properties")
   if (keystorePropertiesFile.exists()) {
       FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
   }

   android {
       // ... existing namespace, compileSdk, defaultConfig ...

       signingConfigs {
           create("release") {
               val storeFilePath = keystoreProperties.getProperty("storeFile")
               if (!storeFilePath.isNullOrBlank()) {
                   storeFile = file(storeFilePath)
                   storePassword = keystoreProperties.getProperty("storePassword")
                   keyAlias = keystoreProperties.getProperty("keyAlias")
                   keyPassword = keystoreProperties.getProperty("keyPassword")
               }
           }
       }

       buildTypes {
           release {
               signingConfig = signingConfigs.getByName("release")
           }
       }
   }
   ```

3. **Build & install commands (run from project root):**

   * **Google Play Store bundle (`.aab`):**

     ```
     flutter build appbundle --release
     ```

     Output: `build/app/outputs/bundle/release/app-release.aab`

   * **Direct-install APK (`.apk`):**

     ```
     flutter build apk --release
     ```

     Output: `build/app/outputs/flutter-apk/app-release.apk`

   * **Install directly on a connected phone:**

     ```
     flutter install --release
     ```

### Common Android Signing Mistakes & Verification Command

1. **Edit `android/app/build.gradle.kts`, NOT `android/build.gradle.kts`:**
   Flutter has two files named `build.gradle.kts`. Putting `signingConfigs` in `android/build.gradle.kts` causes Gradle to silently fall back to the **Android Debug** key (builds finish in seconds without failing even if `storeFile` is wrong).

2. **Use `../../` (not `./../`) for a project-root keystore:**
   Inside `android/app/build.gradle.kts`, `file(...)` resolves relative to `android/app/`.

   * Wrong: `storeFile=./../magic-browser-upload.jks` *(points to `android/`)*

   * Correct: `storeFile=../../magic-browser-upload.jks` *(points to project root)*

3. **Verify the generated `.aab` or `.apk` is actually signed with your release key:**

   ```
   keytool -printcert -jarfile build/app/outputs/bundle/release/app-release.aab | grep -E "Owner:|SHA1:"
   ```

   * If it prints `Owner: C=US, O=Android, CN=Android Debug` (or warns about `SHA1withRSA`), the build is still **debug-signed** and Google Play Console will reject it.

   * If it prints your own keystore owner/SHA1, the release bundle is properly signed and ready for Play Console upload.

4. **Play Console Pre-Release Gotchas:**

   * **3 empty-release errors** (*"You need to upload an APK or Android App Bundle"* / *"does not add or remove any app bundles"*) mean you must upload a signed **`.aab`** (`build/app/outputs/bundle/release/app-release.aab`) under **App bundles → Upload**.

   * **Advertising ID warning** (Android 13+): go to **Policy and programs → App content → Advertising ID** and select **`No`** (unless you add an Ads SDK later).

   * **Never share or commit `key.properties` or `.jks` passwords** (both are already ignored by `.gitignore`).

## 5D. macOS Auto-Update, Gatekeeper & Code Signing Fix

### Why macOS Previously Failed to Update & Restart Cleanly

1. **`unzip` & `cp -R` break framework symlinks:** Flutter macOS `.app/Contents/Frameworks/*.framework` rely on symlinks (`Versions/Current`). Using `unzip`/`cp -R` can flatten or corrupt them and prevent relaunch.

2. **Gatekeeper `AppTranslocation` / read-only DMG paths:** If the user runs the app directly from Downloads/DMG, macOS translocates it to a read-only path where replacing `$appBundle` fails silently.

3. **Inconsistent / unsigned builds:** Without a consistent code signature, macOS blocks the updated bundle with *"damaged"* or *"developer cannot be verified"*.

### Permanent Fix Implemented in `AutoUpdateService` & CI

* **In `lib/services/auto_update_service.dart`:**

  * Uses `ditto -x -k` (instead of `unzip`) and `ditto` copy (instead of `cp -R`) to preserve symlinks, permissions, and attributes.

  * Detects `*AppTranslocation*` and `/Volumes/*` and automatically redirects the installation target to `/Applications/Magic Browser.app`.

  * Performs an **atomic swap with `.bak` rollback** so the previous `.app` is restored if copying fails.

  * Clears quarantine via `xattr -cr`, verifies signature with `codesign --verify --deep --strict`, applies a clean ad-hoc signature (`codesign --force --deep --sign -`) if unsigned, logs everything to `MagicBrowser/Updates/update.log`, and relaunches with `open -n`.

* **In `.github/workflows/ci-release.yml`:**

  * Packages the macOS release archive with `ditto -c -k --sequesterRsrc --keepParent`.

  * Supports **optional permanent Developer ID signing** using GitHub Secrets (cleanly falls back to ad-hoc signing when secrets are absent, and deletes the temporary CI keychain in `if: always()`):

| Optional macOS Secret | Value |
| ----- | ----- |
| `MACOS_CERT_P12_BASE64` | Base64-encoded Apple Developer ID Application `.p12` certificate |
| `MACOS_CERT_PASSWORD` | Password for the `.p12` file |
| `MACOS_SIGN_IDENTITY` | Exact signing identity string, e.g. `Developer ID Application: Your Name (TEAMID)` |

### Manual Fallback Command (macOS Quarantine Fix)

If macOS ever warns *"Magic Browser is damaged and can't be opened"* on an unsigned build:

```
xattr -cr "/Applications/Magic Browser.app"
codesign --force --deep --sign - "/Applications/Magic Browser.app"
```

## 5E. GitHub Push Process, Repository Settings & Release Checklist

### 1. Required GitHub Repository Settings (One-Time Setup)

Open your repository on GitHub (`https://github.com/imshibaji/MagicBrowser`) and verify these settings before pushing:

| Setting Path | Required Value | Why It Matters |
| ----- | ----- | ----- |
| **Visibility** (`Settings` → `General`) | **Public** *(recommended)* | In-app `AutoUpdateService` checks `releases/latest` without requiring a user login token, and GitHub Actions minutes are free for public repos. |
| **Workflow Permissions** (`Settings` → `Actions` → `General`) | **Read and write permissions** | Required so CI (`softprops/action-gh-release@v2`) can create tags, publish releases, and upload `.apk`/`.zip`/`.tar.gz` binaries. |
| **Android Signing Secrets** (`Settings` → `Secrets and variables` → `Actions`) | `android_key_store_base64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | Keeps the same signing key on every Android release APK so in-app updates install cleanly (see Section **5C**). |
| **macOS Signing Secrets** *(optional)* | `MACOS_CERT_P12_BASE64`, `MACOS_CERT_PASSWORD`, `MACOS_SIGN_IDENTITY` | Signs macOS `.app` with your Apple Developer ID; falls back to clean ad-hoc signing if omitted (see Section **5D**). |

### 2. GitHub Authentication (If `git push` Prompts for Credentials)

GitHub no longer accepts account passwords over HTTPS. Choose either option:

* **Option A — GitHub CLI (Recommended):**

  ```
  gh auth login
  ```

* **Option B — Personal Access Token (Classic):**

  1. Go to GitHub → **Settings** → **Developer settings** → **Personal access tokens** → **Tokens (classic)** → **Generate new token**.

  2. Enable **`repo`** and **`workflow`** scopes (the `workflow` scope is mandatory to push changes inside `.github/workflows/`).

  3. Paste the token as your password when `git push` asks.

### 3. Pre-Push Local Checklist

* Confirm the **same version** (e.g., `1.0.31+32`) is set in `pubspec.yaml`, `lib/config/app_meta.dart`, `test/app_meta_test.dart`, `README.md`, and `DEVELOPER_GUIDE.md`.

* Verify **no secrets are staged** — never commit `upload-keystore.jks`, `keystore_base64.txt`, `android/key.properties`, or `.p12` certificates.

* Optional local sanity check (if Flutter is installed on your machine):

  ```
  flutter pub get
  flutter analyze --no-fatal-infos --no-fatal-warnings
  flutter test
  ```

### 4. Step-by-Step Git Push & Release Tag Commands

* **First-time repository initialization (skip if already cloned):**

  ```
  git init
  git branch -M main
  git remote add origin https://github.com/imshibaji/MagicBrowser.git
  ```

* **Standard push to trigger CI build & release:**

  ```
  git status
  git add .
  git commit -m "Release v1.0.30: updated updater, signing workflow & docs"
  git push -u origin main
  ```

* **Push a version tag (optional, also triggers release workflow):**

  ```
  git tag v1.0.30
  git push origin v1.0.30
  ```

* **If remote history conflicts (`fetch first` / `non-fast-forward`):**

  ```
  git push --force-with-lease origin main
  ```

### 5. Post-Push Verification

1. Open the **Actions** tab on GitHub and confirm `Analyze & Test` passes, followed by the 4 parallel builds (`Android`, `Windows`, `macOS`, `Linux`).

2. Confirm `Publish Succeeded Platform Releases` completes and creates a release under **Releases** (`https://github.com/imshibaji/MagicBrowser/releases/latest`).

3. Verify the uploaded assets match each OS: `MagicBrowser-Android-v*.apk`, `MagicBrowser-Windows-v*.zip`, `MagicBrowser-macOS-v*.zip`, and `MagicBrowser-Linux-v*.tar.gz`.

## 6. Version Updates & Release History

* **`v1.0.40` (2026-12-24)**: Restored missing `_normalizeGroupTitle()` helper definition in `lib/screens/browser_screen.dart` and cross-checked all private helper method calls inside `_BrowserScreenState`.
* **`v1.0.39` (2026-12-24)**: Added real video thumbnails (`Image.network` + duration overlay + `og:image`/`twitter:image` fallback in `video_sniffer_js.dart`) to `DownloadsScreen`, muted-by-default preview playback with Mute/Unmute toggle in `_showStreamPreviewDialog`, automatic source-file deletion after manual conversion in `ConverterScreen` (`replaceSourceWithConverted` in `DownloadManager`), bumped default `maxConcurrentDownloads` to `3`, and debounced `MutationObserver` (`250ms`) in `video_sniffer_js.dart` for lower CPU usage and faster browsing.
* **`v1.0.38` (2026-12-24)**: Fixed compile error `The method '_streamMetaChip' isn't defined for the type '_BrowserScreenState'` by adding the missing `_streamMetaChip()` helper definition in `lib/screens/browser_screen.dart` and verifying all recent helper definitions.
* **`v1.0.37` (2026-12-24)**: Added smart fullscreen rotation (`ratio >= 1.15` → Landscape, `< 1.15` → Portrait) via `onEnterFullscreen`/`onExitFullscreen` in both `lib/screens/local_video_player_screen.dart` (with manual Rotate toggle button in the AppBar) and `lib/screens/browser_screen.dart`. Also kept the main browser open when starting a download (removed forced `widget.onOpenDownloadsTab()`) and added `_buildBackgroundDownloadBar()` showing live progress percentage, speed, and active download count above the browser bottom bar.
* **`v1.0.36` (2026-12-24)**: Added automatic **Multi-Part Clip Grouping & Merge** for non-DRM videos sharing the same normalized title (`_normalizeGroupTitle` in `lib/screens/browser_screen.dart` + `mergeMultipleVideos()` in `lib/services/download_manager.dart`): shows a **Merge All** group banner in Detected Streams when `>= 2` non-DRM clips match, downloads each clip in order (supports direct MP4/WebM & HLS/DASH), and concatenates them into a single `.mp4` via FFmpeg (`-f concat -safe 0 -c copy` first, with automatic `libx264`/`aac` re-encode fallback for mismatched codecs/resolutions).
* **`v1.0.35` (2026-12-24)**: Redesigned `_showDetectedVideosSheet` from a cramped single-row `ListTile` into clean stacked Media Tile Cards (thumbnail with format & duration overlay, 2-line title, metadata chips for resolution/size/duration, and full-width bottom `Preview` + red `Download` buttons). Fixed `_registerDetectedVideo` metadata merge bug where later `duration`, `posterUrl`, `contentLength`, and `title` updates were silently dropped or overwritten, and added `_probeContentLengthIfMissing()` (`HEAD` request) to populate real file sizes for direct streams automatically.

* **`v1.0.34` (2026-12-24)**: Fixed Android `FileProvider` crash (`Failed to find configured root that contains /data/data/com.shibaji.magic/app_flutter/MagicBrowser/Updates/...`) when tapping **Install Update** or **Share / Folder**: added `<external-files-path>` and `app_flutter` `<root-path>` entries in `ci_overrides/android/app/src/main/res/xml/file_paths.xml`, and added `resolveShareableUri()` in `MainActivity.kt` to transparently stage files into `cacheDir` (`updates/` or `shared/`) if `FileProvider.getUriForFile` throws `IllegalArgumentException`. Also added `_formatReleaseNotes()` in `lib/screens/home_shell.dart` to render clean text instead of raw Markdown headers/tables inside the Update Available dialog.

* **`v1.0.33` (2026-12-24)**: Implemented FDM-style native download engine inside `DownloadManager` (no external app required, all 5 platforms): 4-connection parallel HTTP `Range` chunked downloads (`_downloadDirectChunked`) for files `>= 2 MB` with `Accept-Ranges: bytes` probe and sequential part merge, persistent JSON download queue (`MagicBrowser/download_queue.json` with auto-pause restoration on restart), configurable concurrency limit (`1–4` parallel downloads + `Clear completed / cancelled`), **Update Expired URL** resume flow (`updateTaskUrl` in `DownloadsScreen`), and auto-categorized download directories (`Downloads/Videos`, `Downloads/Audio`, `Downloads/Files`). Trimmed all leading/trailing extra blank lines inside fenced code blocks in `README.md` and `DEVELOPER_GUIDE.md`.

* **`v1.0.32` (2026-12-24)**: Added InShot-style non-DRM download workflow without adding heavy native player packages or removing FFmpeg: true HTTP `Range` Pause/Resume with partial file preservation (`ResponseType.stream` + `FileMode.append`), live EMA download speed & ETA readout, one-tap Retry for failed/cancelled tasks (`lib/models/video_models.dart`, `lib/services/download_manager.dart`, `lib/screens/downloads_screen.dart`), direct audio stream detection & download (`.mp3`, `.m4a`, `.aac`, `.ogg`, `.wav`, `.flac` and `<audio>` elements in `lib/services/video_sniffer_js.dart`), in-dialog Preview player before downloading direct streams (`_showStreamPreviewDialog` in `lib/screens/browser_screen.dart`), and `--split-per-abi` Android APK builds in `.github/workflows/ci-release.yml` to reduce per-device `arm64-v8a` APK size while keeping HLS/DASH merging and the `144p`–`4K` converter.

* **`v1.0.31` (2026-12-23)**: Fixed duplicate right-click context menu via `_isContextMenuOpen` + 450ms Dart debounce (`browser_screen.dart`) and 350ms JS guard (`context_menu_js.dart`). Upgraded `ConverterScreen` to show an immediate converted-output card (`Play`, `Gallery`, `Open / Share`) and persistent **Converted Videos** list scanned from `MagicBrowser/Downloads`. Added `HistoryCacheScreen` (`lib/screens/history_cache_screen.dart`) with Browse History viewer/cleaner and live Cache & Storage breakdown (Web/Temp Cache, History, Session, Updates, Bookmarks, Downloads), linked from both `SettingsScreen` and `_showBrowserMenu()`. Wrapped Download quality picker and Detected Videos sheets in `SafeArea(top: false)` with a pinned bottom Download button. Added `contentLengthBytes`, `sourceSizeLabel`, `formatBytesCompact()`, and per-preset `estimateSizeLabel()` (`144p`–`4K`) in `lib/models/video_models.dart`, surfaced in the Download sheet, Detected Videos sheet, and Converter.

* **`v1.0.30` (2026-12-23)**: Removed `Open in New Tab Group` (`groupName`/`_groupCounter`). Replaced modal bottom-sheet context menu with anchored browser-style `showMenu` popup (`clientX`/`clientY` from `context_menu_js.dart`). Rebuilt `AutoUpdateService` + `HomeShell` update dialog into a persistent two-step **Download Update → Install Update** flow saved under `MagicBrowser/Updates/`, with `findExistingDownload()`, `revealUpdateFile()` (`Open Folder`), Android non-terminating APK install launch, desktop staging-dir `.app`/`.exe`/binary auto-discovery with macOS `ditto` extraction/copy, `AppTranslocation`/`/Volumes` → `/Applications` redirect, atomic `.bak` rollback, `xattr -cr`, ad-hoc re-sign fallback, and `update.log`. Added permanent Android (`android_key_store_base64`) and optional macOS Developer ID (`MACOS_CERT_P12_BASE64`) signing + `ditto` packaging in `.github/workflows/ci-release.yml`, and documented Sections **5C** & **5D** in `DEVELOPER_GUIDE.md`.

* **`v1.0.29` (2026-12-23)**: Added `SavedTabItem`/`SavedTabSession` (`loadOpenTabs`/`saveOpenTabs` in `magic_browser_session.json`) to `BrowserStorageService` to persist and restore all normal tabs (`url`, `title`, `groupName`, `activeIndex`) across app restarts. Hardened Private tabs (`isIncognito == true`) with `cacheEnabled: false`, `clearCache: true`, `CacheMode.LOAD_NO_CACHE`, `domStorageEnabled: false`, `databaseEnabled: false`, `thirdPartyCookiesEnabled: false`, `saveFormData: false`, skipped history recording, and added `_wipePrivateTabData()` on close.

* **`v1.0.28` (2026-12-23)**: Strictly gated PiP on active playback (`isVideoPlaying` via `onVideoPlaybackChanged` JS handler + `findActiveVideo()` requiring `!paused && !ended && readyState >= 2 && currentTime > 0`). Normal webpages and paused videos never trigger Auto-PiP or manual PiP. Added full-screen `#000` backdrop (`__vb_pip_backdrop`) during PiP so only the active video frame appears inside the PiP window.

* **`v1.0.27` (2026-12-23)**: Fixed `0.1 MB` corrupted video downloads by inspecting the first 256 bytes in `DownloadManager._downloadDirectFile` (auto-reroutes `#EXTM3U` HLS playlists to FFmpeg `_downloadAdaptiveStream`, deletes & reports HTML/JSON error pages, enforces `>= 32 KB` FFmpeg output). Upgraded `BackgroundMediaJs.keepPlayingInBackgroundScript` with `AT_DOCUMENT_START` injection, `hasFocus` override, background auto-pause guard, and `window.__vbResumeBackgroundMedia()` hook on lifecycle pause. Added `lib/services/context_menu_js.dart` + `onLongPressHitTestResult` + `_showContextMenuSheet` (New Tab, Private Tab, New Window, New Tab Group via `groupName`, Download Video, Copy Link). Made the floating red Download button draggable anywhere inside SafeArea bounds via `GestureDetector.onPanUpdate`.

* **`v1.0.26` (2026-12-23)**: Fixed single-quoted string literal newline escapes (`\r\n` and `\n`) in `lib/services/auto_update_service.dart` (lines 245–313) for Windows PowerShell and macOS/Linux shell update scripts.

* **`v1.0.25` (2026-12-23)**: Hardened `AutoUpdateService` (strict `.apk`-only Android asset match, 3-attempt retry on GitHub CDN drops, `Accept: application/octet-stream`, partial-file cleanup, size verification, friendly error formatter stripping raw JWT URLs), added `canRequestPackageInstalls()` permission prompt in `MainActivity.kt`, wrapped update `AlertDialog` in `SingleChildScrollView` in `HomeShell`, and added Section **5B. In-App Auto-Update Troubleshooting & Manual Roadmap** to `DEVELOPER_GUIDE.md`.

* **`v1.0.24` (2026-12-23)**: Fixed Dart compile error at `lib/screens/browser_screen.dart:344` by changing `_enterVideoPipForActiveTab()` return type from `Future<void>` to `Future<bool>` and adding `if (!AppMeta.isAndroid) return false;` guard so macOS/Windows/Linux/iOS safely use `BackgroundMediaJs.triggerVideoPipScript`.

* **`v1.0.23` (2026-12-23)**: Fixed Android video tracking/download failures: upgraded `video_sniffer_js.dart` (`data-src`/`data-video`, `og:video`, `<a href>`, `window.__vidBrowserScanNow()`, metadata re-reporting when dimensions arrive), merged metadata & collected both page + CDN cookies + `Origin` in `_registerDetectedVideo`, hooked `onDownloadStartRequest`, added 403 hotlink retry & empty-file check in `DownloadManager`, and added FFmpeg `-reconnect 1 -reconnect_streamed 1 -movflags +faststart`. Added **dimension-matched Android PiP**: `window.__vidBrowserEnterVideoPip()`/`ExitVideoPip()` isolates the active `<video>` fullscreen, `PipService` passes exact `width`/`height`, and `MainActivity.kt` clamps `Rational(w, h)` to `[0.42, 2.39]` and fires `onPipModeChanged` to hide/restore browser chrome.

* **`v1.0.22` (2026-12-23)**: Fixed mobile browser layout overflow/clipping by moving the floating circular red Download button out of `Scaffold.floatingActionButton` into the `Expanded` viewport `Stack` wrapped in `SafeArea(top: false, left: false, bottom: isDesktop, minimum: EdgeInsets.all(14))` (always inside safe edges and cleanly above the mobile bottom navigation bar). Added explicit `left`/`right`/`top`/`bottom` `SafeArea` insets to `_buildMobileTopBar` and `_buildMobileBottomBar`.

* **`v1.0.21` (2026-12-23)**: Added cross-platform `VpnService` (`lib/services/vpn_service.dart`) and `VpnScreen` (`lib/screens/vpn_screen.dart`) supporting **Browser-Only** (`ProxyController` on Android + saved proxy config) and **Full-System** (`ci_overrides/android/.../MagicVpnService.kt` + `com.shibaji.magic/vpn` MethodChannel in `MainActivity.kt` + `BIND_VPN_SERVICE`/`FOREGROUND_SERVICE_SPECIAL_USE` in `AndroidManifest.xml`; `wg-quick`/`nmcli`/System VPN hooks on macOS/Linux/Windows; `.conf` export for iOS). Persisted VPN settings in `BrowserSettingsService` and exposed 1-tap controls in Settings & Shields panel.

* **`v1.0.20` (2026-12-23)**: Added `LocalVideoPlayerScreen` (loopback HTTP `Range`/`206 Partial Content` streaming inside `InAppWebView` with speed controls `0.5×–2.0×`, zero new pub.dev plugins); added `formattedDownloadedMb`, `formattedTotalMb`, and `sizeSummary` getters on `DownloadTaskItem`; renamed local storage directory to `MagicBrowser/Downloads`; added `shareOrReveal()` in `DownloadManager` + native Android `shareFile` handler in `MainActivity.kt` (`FileProvider` + `Intent.ACTION_SEND`) and macOS/Windows/Linux folder reveal.

* **`v1.0.19` (2026-12-23)**: Added cross-platform floating circular red Download button (`#FF3B30`) with multi-stream count badge visible only when non-DRM videos are detected; injected `kVideoSnifferUserScript` via `initialUserScripts` (`AT_DOCUMENT_START`); added `onLoadResource` hook for iOS/macOS/Windows/Android capture; upgraded `video_sniffer_js.dart` with `PerformanceResourceTiming`, `canplay`/`playing` listeners, and same-origin iframe scanning.

* **`v1.0.18` (2026-12-23)**: Rebuilt `README.md` and `DEVELOPER_GUIDE.md` with complete launch details, full bug-fixing command/code runbook (AGP 9 ProGuard, `compileSdk 37`, AVD lock, CocoaPods/Ruby 2.6, SwiftCompile cache, macOS sandbox entitlements & titlebar, MSVC 14.52 CMake, Git force-push), and step-by-step Google Play Store publishing guide. All version updates placed at the end.

* **`v1.0.17` (2026-12-23)**: Added `ci_overrides/macos/Runner/` (`DebugProfile.entitlements`, `Release.entitlements` with `com.apple.security.network.client`, and `MainFlutterWindow.swift` with `titleVisibility = .hidden` / `titlebarAppearsTransparent = true` / `fullSizeContentView`); added macOS traffic-light padding in Desktop tab strip; guarded `useShouldInterceptRequest`/`useHybridComposition` to Android only; added visible `onReceivedError` retry screen.

* **`v1.0.16` (2026-12-23)**: Fixed startup blank-screen risk by guarding `PullToRefreshController` to mobile platforms only (`AppMeta.isMobilePlatform`), initializing the initial New Tab directly without `setState()` in `initState()`, and calling `settings.load()` asynchronously after `runApp()`.

* **`v1.0.15` (2026-12-23)**: Complete Brave-style UI overhaul — replaced `NavigationRail`/`NavigationBar` shell in `HomeShell` with native full-screen browser chrome (`BrowserScreen` + `Navigator.push` routes for Downloads, Converter, Settings), added Desktop tab strip/bookmarks bar/inline Omnibox Shield & Video badges, Mobile top Omnibox + bottom browser bar, and new `NewTabPage` with bundled alpine wallpaper (`assets/images/ntp_wallpaper.png`) and frosted glass Stats / Media / Magic Shield cards.

* **`v1.0.14` (2026-12-23)**: Set `compileSdk = 37` in `build_android` CI step to satisfy `permission_handler_android` AAR metadata requirement.

* **`v1.0.13` (2026-12-23)**: Added `.gitignore` and `analysis_options.yaml`; patched `flutter_inappwebview_android` `proguard-android.txt` → `proguard-android-optimize.txt` for AGP 9 in CI; fixed Windows CMake `add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)` placement right after `project(...)`; added `NormalTheme` and `<queries>` to `ci_overrides/android/app/src/main/AndroidManifest.xml`.

* **`v1.0.12` (2026-12-22)**: Reorganized `README.md` with the permanent GitHub Launching & Release Guide and expanded `DEVELOPER_GUIDE.md`.

* **`v1.0.11` (2026-12-22)**: Removed legacy `build.gradle.kts` override for AGP 9.0, added Windows MSVC 14.52 coroutine macro fix, enabled partial-success GitHub Releases (`Pending / On Hold` status table).

* **`v1.0.10` (2026-12-22)**: Clean-room CI/CD overhaul using `ci_overrides/android/`, fresh runner generation per OS, Gradle cache + Maven `429` retry, per-OS icon configs, stale `widget_test.dart` cleanup.

* **`v1.0.9` (2026-12-22)**: Scoped `flutter_launcher_icons` generation per OS job and added `remove_alpha_ios: true`.

* **`v1.0.8` (2026-12-22)**: Connected Auto-Update directly to `https://github.com/imshibaji/MagicBrowser` with platform-wise Download → Install → Restart.

* **`v1.0.7` (2026-12-22)**: Fixed CI `flutter analyze` errors (multiline string escapes and `await` on void).

* **`v1.0.6` (2026-12-22)**: Added GitHub Actions CI/CD, `AutoUpdateService`, and unit tests.

* **`v1.0.5` (2026-12-22)**: Initial multi-platform shell and package ID `com.shibaji.magic`.

* **`v1.0.4` (2026-12-22)**: Magic Browser rebrand, custom launcher icon, Day/Night/Auto ThemeMode.

* **`v1.0.3` (2026-12-22)**: Background Play, Android PiP + Auto-PiP, Find in Page, Reader Mode, Night Web, Pull-to-Refresh.

### v1.0.41+42
- Modularized all oversized Dart files so every file in `lib/` is under 600 lines (`browser_screen.dart` → 9 focused modules, `download_manager.dart` → 4 focused modules, `new_tab_page.dart` → 2 focused modules).

### v1.0.42+43
- Added Android foreground `mediaPlayback` service (`BackgroundMediaService.kt`) with `PARTIAL_WAKE_LOCK`, `POST_NOTIFICATIONS`, and Play/Pause/Stop notification controls.
- Added Dart `BackgroundMediaService` bridge wired to browser lifecycle for continuous background audio on any website (including YouTube web) when minimized or screen-off.
- Added iOS `UIBackgroundModes: audio` snippet in `ci_overrides/ios/Runner/Info.plist.audio_bg.xml`.
- Verified video-only PiP frame isolation (enabled only when a video is playing).

### v1.0.43+44
- Fixed extension field `_probeDio` by moving it into `_BrowserScreenState`.
- Fixed `getDownloadsDirectory(category: 'Videos')` shadowing inside `download_adaptive_merge.dart` using `this.getDownloadsDirectory(...)`.
- Made `DownloadAdaptiveMergeExt` public so `mergeMultipleVideos` is accessible across modules.
- Updated `SettingsScreen` and `VpnScreen` widget test expectations.

### v1.0.44+45
- Fixed YouTube 'Something went wrong. Refresh or try again later' by restricting `HTMLMediaElement.prototype.pause` interception strictly to backgrounded state and skipping `fetch`/`XHR` monkey-patching on YouTube.
- Added Brave-style `youtubeAdCleanupJs` (hides promo/banner slots, auto-clicks Skip buttons, and safely fast-forwards active ad segments) + `safeMediaWhitelist` so core playback APIs are never blocked.
- Added `window.__vbForcePauseMedia()` so Android notification Pause/Stop always responds immediately.

### v1.0.45+46
- Restored native Chrome/Brave/Safari right-click context menu (Copy, Cut, Paste, Select All, Copy/Save Image, Inspect Element) and exact text selection by removing `e.preventDefault()` hijacking in `context_menu_js.dart` and enabling `isInspectable: true`.
- Fixed YouTube 'Something went wrong. Refresh or try again later' on macOS WKWebView by switching `userAgentDesktop` to Safari/macOS (matching WKWebView), adding `unlessTopUrl` exclusions for `youtube.com`/`youtu.be` on network `BLOCK` rules, and replacing `currentTime = duration` seeks with safe mute + playbackRate ad-skip.
- Restricted `visibilitychange`/`pagehide`/`freeze` event interception strictly to `window.__vbIsAppBackgrounded === true`.

### v1.0.46+47
- Added OS-aware `BrowserEngineConfig` matching Brave Browser's per-platform engine stack (Chromium/Blink+V8 on Windows, macOS, Linux, Android; WebKit on iOS) with engine-matched active User-Agents.
- Wired `AppMeta.userAgentMobile` and `AppMeta.userAgentDesktop` to `BrowserEngineConfig` so Windows/Linux get Chromium UA while macOS WKWebView gets Safari 18 UA.
- Added `ci_overrides/chromium_cef/MIGRATION_GUIDE.md` with verified `webview_cef` / `flutter_chromium_webview` (Chromium 149 / CEF 149) native desktop migration steps.
- Added `test/config/browser_engine_config_test.dart` registered in `test/all_tests.dart`.

### v1.0.47+48
- Restored **Open in New Tab** / **Open in Private Tab** on right-click via smart hybrid `context_menu_js.dart` (triggers Magic Browser menu strictly on `<a href>` links with no active text selection; preserves native Chrome/Brave/Safari Copy, Cut, Paste, Select All, Copy/Save Image, and Inspect Element everywhere else).
- Confirmed non-DRM Video Downloader FAB, Detected Videos Sheet, and Multi-Part Clip Grouping & Merge remain fully active on all non-DRM public sites.

### v1.0.48+49
- Added Android foreground `dataSync` download service (`BackgroundDownloadService.kt`) with `PARTIAL_WAKE_LOCK` and live status bar progress notifications (percentage, active count, speed).
- Added throttled Dart `BackgroundDownloadService` bridge wired to `DownloadManager._emitChange()`.
- Added live search bar and `All / Videos / Audio / Files` category filter chips with counts to `DownloadsScreen`.
- Added `test/services/background_download_service_test.dart` registered in `test/all_tests.dart`.

### v1.0.49+50
- Fixed mobile/desktop bug where **Open link in new tab** opened thumbnail/icon images instead of the parent `<a href>` link URL.
- Added `window.__vbGetLastTouchTarget()` in `context_menu_js.dart` and updated `onLongPressHitTestResult` to strictly separate `href` (link) from `src` (image/thumbnail) and skip `UNKNOWN_TYPE` / `EDIT_TEXT_TYPE` so native text selection works smoothly.
- Separated **Open image in new tab** and **Copy image address** into dedicated context menu items in `browser_menus.dart`.
- Moved `_showShieldsPanel()` to `browser_sheets.dart` so all Dart files remain well under 600 lines.

### v1.0.50+51
- Fixed macOS WKWebView & cross-platform right-click **Open link in new tab** / **Open link in private tab** / **Open link in new window** / **Open image in new tab** menu by normalizing Text/SVG nodes via `parentElement`, capturing `contextmenu` & `mousedown` on `window`, and enabling `forMainFrameOnly: false` with an `onLoadStop` injection fallback.
