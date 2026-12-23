import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_meta.dart';

class UpdateInfo {
  final String latestVersion;
  final String tagName;
  final String releaseNotes;
  final String releasePageUrl;
  final String? assetName;
  final String? assetDownloadUrl;
  final int assetSizeBytes;

  const UpdateInfo({
    required this.latestVersion,
    required this.tagName,
    required this.releaseNotes,
    required this.releasePageUrl,
    this.assetName,
    this.assetDownloadUrl,
    this.assetSizeBytes = 0,
  });
}

class AutoUpdateService {
  static const MethodChannel _updaterChannel =
      MethodChannel('com.shibaji.magic/updater');

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 10),
      followRedirects: true,
      maxRedirects: 10,
      headers: const {'Accept': 'application/vnd.github+json'},
    ),
  );

  /// Persistent local directory where downloaded updates remain stored so the
  /// user can install or re-install them manually even after closing the app.
  Future<Directory> getUpdatesDirectory() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${baseDir.path}/MagicBrowser/Updates');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Compares semantic versions like `1.0.30` vs `1.0.29`.
  static bool isNewerVersion(String current, String remote) {
    final c = current
        .replaceFirst(RegExp(r'^v', caseSensitive: false), '')
        .split('+')
        .first
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final r = remote
        .replaceFirst(RegExp(r'^v', caseSensitive: false), '')
        .split('+')
        .first
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();

    for (int i = 0; i < 3; i++) {
      final cv = i < c.length ? c[i] : 0;
      final rv = i < r.length ? r[i] : 0;
      if (rv > cv) return true;
      if (rv < cv) return false;
    }
    return false;
  }

  /// Checks `https://github.com/imshibaji/MagicBrowser` latest release.
  Future<UpdateInfo?> checkForUpdate({String? repoOverride}) async {
    final repo = repoOverride ?? AppMeta.githubRepo;
    final url = 'https://api.github.com/repos/$repo/releases/latest';

    try {
      final res = await _dio.get<Map<String, dynamic>>(url);
      final data = res.data;
      if (data == null) return null;

      final tagName = data['tag_name']?.toString() ?? '';
      final latestVersion =
          tagName.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      if (!isNewerVersion(AppMeta.version, latestVersion)) return null;

      final assets = (data['assets'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final matched = _pickAssetForCurrentPlatform(assets);

      return UpdateInfo(
        latestVersion: latestVersion,
        tagName: tagName,
        releaseNotes: data['body']?.toString() ?? 'New release available.',
        releasePageUrl: data['html_url']?.toString() ??
            'https://github.com/$repo/releases/latest',
        assetName: matched?['name']?.toString(),
        assetDownloadUrl: matched?['browser_download_url']?.toString(),
        assetSizeBytes: (matched?['size'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// Returns an already-downloaded complete installer path if present locally.
  Future<String?> findExistingDownload(UpdateInfo info) async {
    final name = info.assetName;
    if (name == null || name.isEmpty) return null;
    final dir = await getUpdatesDirectory();
    final file = File('${dir.path}/$name');
    if (!await file.exists()) return null;
    final actual = await file.length();
    final expected = info.assetSizeBytes;
    final ok = expected > 0 ? actual >= (expected * 0.98) : actual > 100 * 1024;
    return ok ? file.path : null;
  }

  /// Strictly selects an installable asset for each OS:
  /// - Android: `.apk` ONLY (never `.aab`, which is Play Store upload-only).
  /// - Windows/macOS: `.zip`; Linux: `.tar.gz`.
  Map<String, dynamic>? _pickAssetForCurrentPlatform(
    List<Map<String, dynamic>> assets,
  ) {
    for (final asset in assets) {
      final name = (asset['name']?.toString() ?? '').toLowerCase();
      if (Platform.isAndroid &&
          name.endsWith('.apk') &&
          !name.endsWith('.aab')) {
        return asset;
      }
      if (Platform.isWindows &&
          name.contains('windows') &&
          name.endsWith('.zip')) {
        return asset;
      }
      if (Platform.isMacOS &&
          name.contains('macos') &&
          name.endsWith('.zip')) {
        return asset;
      }
      if (Platform.isLinux &&
          name.contains('linux') &&
          name.endsWith('.tar.gz')) {
        return asset;
      }
    }
    return null;
  }

  /// Downloads the release asset persistently to `MagicBrowser/Updates/` with
  /// up to 3 automatic retries and file-size verification.
  Future<String?> downloadUpdateAsset(
    UpdateInfo info, {
    void Function(double progress, String statusText)? onProgress,
  }) async {
    final downloadUrl = info.assetDownloadUrl;
    final name = info.assetName;
    if (downloadUrl == null || name == null) return null;

    final dir = await getUpdatesDirectory();
    final targetPath = '${dir.path}/$name';
    final expectedSize = info.assetSizeBytes;

    for (int attempt = 1; attempt <= 3; attempt++) {
      try {
        final partial = File(targetPath);
        if (await partial.exists()) {
          await partial.delete();
        }
        onProgress?.call(
          0,
          attempt == 1
              ? 'Downloading $name...'
              : 'Retrying download ($attempt/3)...',
        );

        await _dio.download(
          downloadUrl,
          targetPath,
          options: Options(
            headers: const {
              'Accept': 'application/octet-stream',
              'User-Agent': 'MagicBrowser-Updater/1.0',
            },
            followRedirects: true,
            maxRedirects: 10,
            receiveTimeout: const Duration(minutes: 10),
          ),
          onReceiveProgress: (received, total) {
            final denom = total > 0 ? total : expectedSize;
            final mb = (received / (1024 * 1024)).toStringAsFixed(1);
            if (denom > 0) {
              final totalMb = (denom / (1024 * 1024)).toStringAsFixed(1);
              final ratio = (received / denom).clamp(0.0, 1.0);
              onProgress?.call(ratio, 'Downloading $mb / $totalMb MB');
            } else {
              onProgress?.call(0, 'Downloading $mb MB...');
            }
          },
        );

        final file = File(targetPath);
        if (await file.exists()) {
          final actual = await file.length();
          final looksComplete = expectedSize > 0
              ? actual >= (expectedSize * 0.98)
              : actual > 100 * 1024;
          if (looksComplete) {
            return targetPath;
          }
        }
      } catch (e) {
        if (attempt == 3) {
          rethrow;
        }
        await Future<void>.delayed(Duration(seconds: attempt * 2));
      }
    }
    return null;
  }

  /// Opens the local folder containing the downloaded update installer.
  Future<String> revealUpdateFile(String path) async {
    final file = File(path);
    if (!await file.exists()) return 'File not found: $path';
    try {
      if (Platform.isAndroid) {
        await _updaterChannel.invokeMethod<void>('shareFile', {
          'path': path,
          'mimeType': 'application/vnd.android.package-archive',
        });
        return 'Opened share menu for APK.';
      }
      if (Platform.isMacOS) {
        await Process.run('open', ['-R', path]);
        return 'Revealed installer in Finder.';
      }
      if (Platform.isWindows) {
        await Process.run('explorer', ['/select,', path]);
        return 'Revealed installer in File Explorer.';
      }
      if (Platform.isLinux) {
        await Process.run('xdg-open', [file.parent.path]);
        return 'Opened updates folder.';
      }
    } catch (e) {
      return 'Saved at: $path ($e)';
    }
    return 'Saved at: $path';
  }

  static String formatFriendlyError(Object error) {
    final raw = error.toString();
    if (raw.contains('Connection closed while receiving data')) {
      return 'Connection dropped while downloading from GitHub CDN. Please check internet stability and retry.';
    }
    if (raw.contains('SocketException') || raw.contains('Failed host lookup')) {
      return 'Network unavailable. Please check your internet connection.';
    }
    return raw.split('uri =').first.trim();
  }

  /// Installs a locally downloaded update asset.
  ///
  /// - **Android**: Opens native APK installer without closing the app so the
  ///   downloaded APK remains available in `MagicBrowser/Updates/`.
  /// - **macOS / Windows / Linux**: Extracts into a staging directory, locates
  ///   the real `.app` / `.exe` / binary (even inside nested folders), replaces
  ///   the running bundle safely, clears macOS quarantine, logs to `update.log`,
  ///   and relaunches the newly installed version.
  Future<String> installAndRestart(String downloadedFilePath) async {
    final file = File(downloadedFilePath);
    if (!await file.exists()) {
      return 'Downloaded installer not found. Please download again.';
    }

    if (Platform.isAndroid) {
      if (downloadedFilePath.toLowerCase().endsWith('.aab')) {
        return 'Error: .aab bundles cannot be installed directly on Android. Please use the .apk release.';
      }
      try {
        final status =
            await _updaterChannel.invokeMethod<String>('installApk', {
          'path': downloadedFilePath,
        });
        if (status == 'PERMISSION_REQUIRED') {
          return 'Enable "Install unknown apps" for Magic Browser, then tap Install Update again.';
        }
        return 'Installer opened. Tap Install to upgrade (APK kept at $downloadedFilePath).';
      } on PlatformException catch (e) {
        return 'Could not launch APK installer: ${e.message}';
      } on MissingPluginException {
        return 'APK saved locally at $downloadedFilePath';
      }
    }

    final updatesDir = await getUpdatesDirectory();
    final logPath = '${updatesDir.path}/update.log';

    if (Platform.isWindows) {
      final exePath = Platform.resolvedExecutable;
      final appDir = File(exePath).parent.path;
      final stageDir = '${updatesDir.path}\\stage_win';
      final currentPid = pid;
      final scriptFile = File('${updatesDir.path}\\magic_browser_update.ps1');

      await scriptFile.writeAsString(
        '\$ErrorActionPreference = "Continue"\r\n'
        'Start-Transcript -Path "$logPath" -Force\r\n'
        'Wait-Process -Id $currentPid -ErrorAction SilentlyContinue\r\n'
        'Start-Sleep -Seconds 1\r\n'
        'if (Test-Path "$stageDir") { Remove-Item -Recurse -Force "$stageDir" }\r\n'
        'Expand-Archive -Path "$downloadedFilePath" -DestinationPath "$stageDir" -Force\r\n'
        '\$exeName = [System.IO.Path]::GetFileName("$exePath")\r\n'
        '\$foundExe = Get-ChildItem -Path "$stageDir" -Recurse -Filter \$exeName | Select-Object -First 1\r\n'
        'if (\$foundExe) {\r\n'
        '  \$srcDir = \$foundExe.Directory.FullName\r\n'
        '  Copy-Item -Path "\$srcDir\\*" -Destination "$appDir" -Recurse -Force\r\n'
        '}\r\n'
        'Stop-Transcript\r\n'
        'Start-Process -FilePath "$exePath"\r\n',
      );

      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-WindowStyle',
          'Hidden',
          '-File',
          scriptFile.path,
        ],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    }

    if (Platform.isMacOS) {
      final exePath = Platform.resolvedExecutable;
      final appBundle = File(exePath).parent.parent.parent.path;
      final stageDir = '${updatesDir.path}/stage_macos';
      final currentPid = pid;
      final scriptFile = File('${updatesDir.path}/magic_browser_update.sh');

      await scriptFile.writeAsString(
        '#!/bin/sh\n'
        'exec > "$logPath" 2>&1\n'
        'echo "=== Magic Browser macOS Update Started: \$(date) ==="\n'
        'while kill -0 $currentPid 2>/dev/null; do sleep 0.5; done\n'
        'sleep 1\n'
        'rm -rf "$stageDir"\n'
        'mkdir -p "$stageDir"\n'
        '# Use ditto instead of unzip to preserve macOS .app symlinks & permissions\n'
        'ditto -x -k "$downloadedFilePath" "$stageDir" || unzip -o "$downloadedFilePath" -d "$stageDir"\n'
        'NEW_APP=\$(find "$stageDir" -maxdepth 4 -name "*.app" -type d | head -n 1)\n'
        'if [ -z "\$NEW_APP" ]; then\n'
        '  echo "ERROR: No .app bundle found inside update archive."\n'
        '  open -R "$downloadedFilePath"\n'
        '  exit 1\n'
        'fi\n'
        'xattr -cr "\$NEW_APP" 2>/dev/null || true\n'
        'TARGET_APP="$appBundle"\n'
        '# If running from a read-only DMG or Gatekeeper AppTranslocation, install to /Applications\n'
        'case "\$TARGET_APP" in\n'
        '  *AppTranslocation*|/Volumes/*)\n'
        '    TARGET_APP="/Applications/Magic Browser.app"\n'
        '    echo "Redirecting target from translocated/volume path to \$TARGET_APP"\n'
        '    ;;\n'
        'esac\n'
        'PARENT_DIR=\$(dirname "\$TARGET_APP")\n'
        'if [ ! -w "\$PARENT_DIR" ]; then\n'
        '  echo "ERROR: No write permission to \$PARENT_DIR. Revealing downloaded archive."\n'
        '  open -R "$downloadedFilePath"\n'
        '  exit 1\n'
        'fi\n'
        'BACKUP_APP="\$TARGET_APP.bak"\n'
        'rm -rf "\$BACKUP_APP"\n'
        'if [ -d "\$TARGET_APP" ]; then\n'
        '  mv "\$TARGET_APP" "\$BACKUP_APP" || true\n'
        'fi\n'
        'if ditto "\$NEW_APP" "\$TARGET_APP"; then\n'
        '  xattr -cr "\$TARGET_APP" 2>/dev/null || true\n'
        '  # Preserve Developer ID signature if valid; otherwise apply clean ad-hoc signature\n'
        '  if ! codesign --verify --deep --strict "\$TARGET_APP" >/dev/null 2>&1; then\n'
        '    codesign --force --deep --sign - "\$TARGET_APP" 2>/dev/null || true\n'
        '  fi\n'
        '  rm -rf "\$BACKUP_APP"\n'
        '  echo "Update succeeded: \$TARGET_APP"\n'
        '  open -n "\$TARGET_APP"\n'
        'else\n'
        '  echo "ERROR: ditto copy failed, restoring previous bundle."\n'
        '  if [ -d "\$BACKUP_APP" ]; then\n'
        '    rm -rf "\$TARGET_APP"\n'
        '    mv "\$BACKUP_APP" "\$TARGET_APP"\n'
        '  fi\n'
        '  open -R "$downloadedFilePath"\n'
        '  exit 1\n'
        'fi\n',
      );
      await Process.run('chmod', ['+x', scriptFile.path]);
      await Process.start(
        '/bin/sh',
        [scriptFile.path],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    }

    if (Platform.isLinux) {
      final exePath = Platform.resolvedExecutable;
      final appDir = File(exePath).parent.path;
      final exeName = File(exePath).uri.pathSegments.last;
      final stageDir = '${updatesDir.path}/stage_linux';
      final currentPid = pid;
      final scriptFile = File('${updatesDir.path}/magic_browser_update.sh');

      await scriptFile.writeAsString(
        '#!/bin/sh\n'
        'exec > "$logPath" 2>&1\n'
        'while kill -0 $currentPid 2>/dev/null; do sleep 0.5; done\n'
        'rm -rf "$stageDir"\n'
        'mkdir -p "$stageDir"\n'
        'tar -xzf "$downloadedFilePath" -C "$stageDir"\n'
        'NEW_BIN=\$(find "$stageDir" -maxdepth 4 -name "$exeName" -type f | head -n 1)\n'
        'if [ -n "\$NEW_BIN" ]; then\n'
        '  SRC_DIR=\$(dirname "\$NEW_BIN")\n'
        '  cp -rf "\$SRC_DIR"/* "$appDir"/\n'
        '  chmod +x "$exePath" 2>/dev/null || true\n'
        'fi\n'
        'nohup "$exePath" >/dev/null 2>&1 &\n',
      );
      await Process.run('chmod', ['+x', scriptFile.path]);
      await Process.start(
        '/bin/sh',
        [scriptFile.path],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    }

    return 'Update downloaded to: $downloadedFilePath';
  }
}
