# Chromium (CEF 149) Desktop Migration Guide for Magic Browser

This optional native migration switches **Windows, macOS, and Linux** from OS WebViews to full **Chromium 149 (Blink + V8)** via [`webview_cef`](https://pub.dev/packages/webview_cef) / [`flutter_chromium_webview`](https://pub.dev/packages/flutter_chromium_webview) — matching **Brave Browser**'s exact per-platform engine stack:
- **Android:** System Chromium WebView (Blink + V8)
- **Windows:** Chromium 149 (CEF)
- **macOS:** Chromium 149 (CEF)
- **Linux:** Chromium 149 (CEF)
- **iOS / iPadOS:** Apple WebKit (required by Apple)

## Important Trade-Offs (Verified)
- **Installer size:** Adds roughly **100–330 MB** per desktop build.
- **macOS App Sandbox:** Requires `com.apple.security.app-sandbox = false` (direct distribution outside Mac App Store).
- **Proprietary codecs:** Stock CEF builds omit H.264/AAC; VP8/VP9/AV1 work out of the box (YouTube supports VP9/AV1). For universal H.264/AAC playback, build CEF with `proprietary_codecs=true ffmpeg_branding=Chrome`.

## Steps
1. **Add dependency**
```bash
flutter pub add webview_cef
```
2. **macOS (`macos/Podfile`)**
   - Set deployment target to `platform :osx, '12.0'` (or `13.0` for `flutter_chromium_webview`).
   - Add the helper-bundle hook in `post_install`:
```ruby
require File.expand_path('Flutter/ephemeral/.symlinks/plugins/webview_cef/macos/embed_cef_helpers.rb', __dir__)
WebviewCEF.install_helper_phase(installer)
```
3. **Windows (`windows/runner/main.cpp`)**
   - Call `initCEFProcesses(instance);` at the top of `wWinMain` and forward messages to CEF.
4. **Linux prerequisites**
```bash
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev
```
5. **Rebuild**
```bash
flutter pub get
flutter build macos --release
```
