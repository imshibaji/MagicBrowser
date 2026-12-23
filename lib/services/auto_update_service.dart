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

  const UpdateInfo({
    required this.latestVersion,
    required this.tagName,
    required this.releaseNotes,
    required this.releasePageUrl,
    this.assetName,
    this.assetDownloadUrl,
  });
}

class AutoUpdateService {
  static const MethodChannel _updaterChannel =
      MethodChannel('com.shibaji.magic/updater');

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(minutes: 5),
      headers: const {'Accept': 'application/vnd.github+json'},
    ),
  );

  /// Compares semantic versions like `1.0.9` vs `1.0.8`.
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
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _pickAssetForCurrentPlatform(
    List<Map<String, dynamic>> assets,
  ) {
    for (final asset in assets) {
      final name = (asset['name']?.toString() ?? '').toLowerCase();
      if (Platform.isAndroid && name.endsWith('.apk')) return asset;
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

  Future<String?> downloadUpdateAsset(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final downloadUrl = info.assetDownloadUrl;
    final name = info.assetName;
    if (downloadUrl == null || name == null) return null;

    final dir = await getTemporaryDirectory();
    final targetPath = '${dir.path}/$name';

    await _dio.download(
      downloadUrl,
      targetPath,
      onReceiveProgress: (received, total) {
        if (total > 0 && onProgress != null) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      },
    );
    return targetPath;
  }

  /// Installs the downloaded update asset for the current OS and restarts the app.
  ///
  /// - **Android**: Launches native APK installer intent via `FileProvider`.
  ///   (Android OS displays a one-tap confirmation prompt for security.)
  /// - **Windows**: Runs a detached PowerShell script to extract, replace & relaunch.
  /// - **macOS / Linux**: Runs a detached shell script to extract, replace & relaunch.
  Future<String> installAndRestart(String downloadedFilePath) async {
    if (Platform.isAndroid) {
      try {
        await _updaterChannel.invokeMethod('installApk', {
          'path': downloadedFilePath,
        });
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
