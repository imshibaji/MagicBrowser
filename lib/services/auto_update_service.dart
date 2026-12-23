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

  /// Compares semantic versions like `1.0.26` vs `1.0.25`.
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

  /// Downloads the release asset with up to 3 automatic retries, clean error
  /// formatting (never leaking giant signed CDN JWT URLs), and size check.
  Future<String?> downloadUpdateAsset(
    UpdateInfo info, {
    void Function(double progress, String statusText)? onProgress,
  }) async {
    final downloadUrl = info.assetDownloadUrl;
    final name = info.assetName;
    if (downloadUrl == null || name == null) return null;

    final dir = await getTemporaryDirectory();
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

  /// Installs the downloaded update asset for the current OS and restarts the app.
  Future<String> installAndRestart(String downloadedFilePath) async {
    if (Platform.isAndroid) {
      if (downloadedFilePath.toLowerCase().endsWith('.aab')) {
        return 'Error: .aab bundles cannot be installed directly on Android. Please upload an .apk asset in GitHub Releases.';
      }
      try {
        final status =
            await _updaterChannel.invokeMethod<String>('installApk', {
          'path': downloadedFilePath,
        });
        if (status == 'PERMISSION_REQUIRED') {
          return 'Please enable "Install unknown apps" for Magic Browser, then tap Update again.';
        }
        return 'Android installer opened. Tap Install to finish updating.';
      } on PlatformException catch (e) {
        return 'Could not launch APK installer: ${e.message}';
      } on MissingPluginException {
        return 'APK saved at $downloadedFilePath';
      }
    }

    if (Platform.isWindows) {
      final exePath = Platform.resolvedExecutable;
      final appDir = File(exePath).parent.path;
      final currentPid = pid;
      final scriptDir = await getTemporaryDirectory();
      final scriptFile = File('${scriptDir.path}/magic_browser_update.ps1');

      await scriptFile.writeAsString(
        'Wait-Process -Id $currentPid -ErrorAction SilentlyContinue\r\n'
        'Start-Sleep -Seconds 1\r\n'
        'Expand-Archive -Path "$downloadedFilePath" -DestinationPath "$appDir" -Force\r\n'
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
      final installParent = File(appBundle).parent.path;
      final currentPid = pid;
      final scriptDir = await getTemporaryDirectory();
      final scriptFile = File('${scriptDir.path}/magic_browser_update.sh');

      await scriptFile.writeAsString(
        '#!/bin/sh\n'
        'while kill -0 $currentPid 2>/dev/null; do sleep 0.5; done\n'
        'unzip -o "$downloadedFilePath" -d "$installParent"\n'
        'open -n "$appBundle"\n',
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
      final currentPid = pid;
      final scriptDir = await getTemporaryDirectory();
      final scriptFile = File('${scriptDir.path}/magic_browser_update.sh');

      await scriptFile.writeAsString(
        '#!/bin/sh\n'
        'while kill -0 $currentPid 2>/dev/null; do sleep 0.5; done\n'
        'tar -xzf "$downloadedFilePath" -C "$appDir"\n'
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
