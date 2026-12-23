# Magic Browser (`v1.0.32`)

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

3. Push to `main` (or push a tag like `v1.0.31`):

   ```
   git add .
   git commit -m "Release v1.0.32"
   git push origin main
   git tag v1.0.32 && git push origin v1.0.32
   ```

4. Completed installers appear automatically under **GitHub Releases** (`MagicBrowser-Android-v*-arm64-v8a.apk`, `MagicBrowser-macOS-v*.zip`, `MagicBrowser-Windows-v*.zip`, `MagicBrowser-Linux-v*.tar.gz`).

## 5. Latest Release

* **`v1.0.31` (2026-12-23):** Prevented duplicate right-click context menus, added persistent Converted Videos list in `ConverterScreen`, added `HistoryCacheScreen` (browse history & cache details), fixed Download sheet `SafeArea`, and added stream duration/size estimates (`144p`–`4K`). Full history is in [`DEVELOPER_GUIDE.md`](DEVELOPER_GUIDE.md).
* **`v1.0.32` (2026-12-24):** Added InShot-style download features: HTTP `Range` Pause/Resume, live speed & ETA readout, Retry for failed/cancelled downloads, direct audio detection (`.mp3`/`.m4a`/`.aac`/`.ogg`/`.wav`/`.flac`), in-dialog stream Preview before download, and `--split-per-abi` Android APK builds in CI (~50–70 MB `arm64-v8a` while keeping FFmpeg).
