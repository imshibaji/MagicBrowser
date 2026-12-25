import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import '../services/video_converter_service.dart';
import 'local_video_player_screen.dart';

class _ConvertedEntry {
  final String path;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;

  const _ConvertedEntry({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
  });
}

class ConverterScreen extends StatefulWidget {
  final DownloadManager downloadManager;
  final String? preselectedPath;

  const ConverterScreen({
    super.key,
    required this.downloadManager,
    this.preselectedPath,
  });

  @override
  State<ConverterScreen> createState() => _ConverterScreenState();
}

class _ConverterScreenState extends State<ConverterScreen> {
  final VideoConverterService _converter = VideoConverterService();

  String? _selectedPath;
  LocalMediaDetails? _details;
  ResolutionPreset _selectedPreset = ResolutionPreset.all[4]; // 720p default
  double _crfValue = 23;

  bool _isInspecting = false;
  bool _isConverting = false;
  double _progress = 0;
  String _statusDetail = '';
  String? _lastOutputPath;
  LocalMediaDetails? _lastOutputDetails;
  List<_ConvertedEntry> _convertedFiles = [];

  @override
  void initState() {
    super.initState();
    _refreshConvertedFiles();
    if (widget.preselectedPath != null) {
      _selectFile(widget.preselectedPath!);
    }
  }

  @override
  void didUpdateWidget(covariant ConverterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.preselectedPath != null &&
        widget.preselectedPath != oldWidget.preselectedPath) {
      _selectFile(widget.preselectedPath!);
    }
  }

  Future<void> _refreshConvertedFiles() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/MagicBrowser/Downloads');
      if (!await dir.exists()) {
        if (mounted) setState(() => _convertedFiles = []);
        return;
      }
      final resPattern = RegExp(
        r'_(144p|240p|360p|480p|720p|1080p|1440p|2160p)\.mp4$',
        caseSensitive: false,
      );
      final found = <_ConvertedEntry>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (resPattern.hasMatch(name) || entity.path == _lastOutputPath) {
          try {
            final stat = await entity.stat();
            found.add(
              _ConvertedEntry(
                path: entity.path,
                name: name,
                sizeBytes: stat.size,
                modifiedAt: stat.modified,
              ),
            );
          } catch (_) {}
        }
      }
      found.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
      if (!mounted) return;
      setState(() => _convertedFiles = found);
    } catch (_) {}
  }

  Future<void> _selectFile(String path) async {
    setState(() {
      _selectedPath = path;
      _isInspecting = true;
      _details = null;
      _lastOutputPath = null;
      _lastOutputDetails = null;
    });
    final info = await _converter.inspectVideo(path);
    if (!mounted) return;
    setState(() {
      _details = info;
      _isInspecting = false;
    });
  }

  Future<void> _startConversion() async {
    if (_selectedPath == null || _details == null || _isConverting) return;

    setState(() {
      _isConverting = true;
      _progress = 0;
      _statusDetail = 'Starting FFmpeg...';
      _lastOutputPath = null;
      _lastOutputDetails = null;
    });

    final result = await _converter.convertResolution(
      inputPath: _selectedPath!,
      preset: _selectedPreset,
      totalDurationSeconds: _details!.durationSeconds,
      crfOverride: _crfValue.round(),
      onProgress: (p, detail) {
        if (!mounted) return;
        setState(() {
          _progress = p;
          _statusDetail = detail;
        });
      },
    );

    LocalMediaDetails? outDetails;
    if (result.success && result.outputPath != null) {
      outDetails = await _converter.inspectVideo(result.outputPath!);
      // Delete original source file from browser storage so only the converted file remains
      final srcPath = _selectedPath;
      if (srcPath != null &&
          srcPath != result.outputPath &&
          srcPath.contains('MagicBrowser')) {
        try {
          final srcFile = File(srcPath);
          if (await srcFile.exists()) {
            await srcFile.delete();
          }
          widget.downloadManager.replaceSourceWithConverted(
            oldPath: srcPath,
            newPath: result.outputPath!,
            newSizeBytes: outDetails?.fileSizeBytes,
          );
          _selectedPath = result.outputPath;
        } catch (_) {}
      }
    }

    if (!mounted) return;
    setState(() {
      _isConverting = false;
      if (result.success && result.outputPath != null) {
        _progress = 1.0;
        _statusDetail = 'Converted to ${_selectedPreset.id}!';
        _lastOutputPath = result.outputPath;
        _lastOutputDetails = outDetails;
      } else if (result.cancelled) {
        _statusDetail = 'Conversion cancelled';
      } else {
        _statusDetail = 'Failed: ${result.errorMessage}';
      }
    });

    await _refreshConvertedFiles();
  }

  DownloadTaskItem _taskForFile(String path, String title, {int sizeBytes = 0}) {
    final existing = widget.downloadManager.tasks
        .where((t) => t.outputPath == path)
        .toList();
    if (existing.isNotEmpty) return existing.first;
    return DownloadTaskItem(
      id: 'converted_${path.hashCode}',
      video: DetectedVideo(
        url: 'file://$path',
        title: title,
        pageUrl: '',
        streamType: StreamType.direct,
        mimeType: 'video/mp4',
      ),
      customName: title,
      outputPath: path,
      status: TaskStatus.completed,
      progress: 1.0,
      statusMessage: 'Converted',
      bytesDownloaded: sizeBytes,
      totalBytes: sizeBytes,
    );
  }

  void _playLocal(String path, String title, {int sizeBytes = 0}) {
    final task = _taskForFile(path, title, sizeBytes: sizeBytes);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LocalVideoPlayerScreen(
          task: task,
          downloadManager: widget.downloadManager,
          onConvertRequested: () {
            if (mounted) Navigator.of(context).pop();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final estLabel = _selectedPreset.estimateSizeLabel(_details?.durationSeconds);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Resolution Converter (144p–4K)'),
        actions: [
          IconButton(
            tooltip: 'Refresh converted videos',
            onPressed: _refreshConvertedFiles,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: AnimatedBuilder(
          animation: widget.downloadManager,
          builder: (context, _) {
            final completed = widget.downloadManager.completedTasks;

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                Text(
                  '1. Select Downloaded Video',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                if (completed.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Download a video first from the Browser tab to convert its resolution.',
                      ),
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: completed.any((t) => t.outputPath == _selectedPath)
                        ? _selectedPath
                        : null,
                    hint: const Text('Choose a local video'),
                    items: completed
                        .map(
                          (t) => DropdownMenuItem(
                            value: t.outputPath,
                            child: Text(
                              t.video.title,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) _selectFile(val);
                    },
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                if (_isInspecting) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                if (_details != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _details!.fileName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Source: ${_details!.width}x${_details!.height} • '
                            '${_details!.videoCodec.toUpperCase()} / ${_details!.audioCodec.toUpperCase()} • '
                            '${_details!.sizeMb} MB • ${_details!.bitrateKbps} kbps',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Text(
                  '2. Choose Target Resolution',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ResolutionPreset.all.map((preset) {
                    final selected = preset.id == _selectedPreset.id;
                    final chipEst =
                        preset.estimateSizeLabel(_details?.durationSeconds);
                    return ChoiceChip(
                      label: Text(chipEst.isNotEmpty ? '${preset.id} ($chipEst)' : preset.id),
                      selected: selected,
                      onSelected: _isConverting
                          ? null
                          : (_) {
                              setState(() {
                                _selectedPreset = preset;
                                _crfValue = preset.defaultCrf.toDouble();
                              });
                            },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 20),
                Text(
                  '3. Quality (CRF ${_crfValue.round()} — lower = higher quality)',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                Slider(
                  min: 18,
                  max: 32,
                  divisions: 14,
                  value: _crfValue,
                  label: 'CRF ${_crfValue.round()}',
                  onChanged: _isConverting
                      ? null
                      : (val) => setState(() => _crfValue = val),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: (_details == null || _isConverting)
                            ? null
                            : _startConversion,
                        icon: const Icon(Icons.transform),
                        label: Text(
                          estLabel.isNotEmpty
                              ? 'Convert to ${_selectedPreset.id} ($estLabel)'
                              : 'Convert to ${_selectedPreset.id}',
                        ),
                      ),
                    ),
                    if (_isConverting) ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _converter.cancelActiveConversion,
                        child: const Text('Cancel'),
                      ),
                    ],
                  ],
                ),
                if (_statusDetail.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  if (_isConverting)
                    LinearProgressIndicator(value: _progress > 0 ? _progress : null),
                  const SizedBox(height: 8),
                  Text(_statusDetail, style: const TextStyle(fontSize: 13)),
                ],
                if (_lastOutputPath != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: Colors.green.withValues(alpha: 0.12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: Colors.green.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.check_circle,
                                color: Colors.green,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _lastOutputDetails?.fileName ??
                                      File(_lastOutputPath!).uri.pathSegments.last,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _lastOutputDetails != null
                                ? '${_lastOutputDetails!.width}x${_lastOutputDetails!.height} • ${_lastOutputDetails!.sizeMb} MB • Saved in MagicBrowser/Downloads'
                                : 'Saved in MagicBrowser/Downloads',
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: () => _playLocal(
                                  _lastOutputPath!,
                                  File(_lastOutputPath!).uri.pathSegments.last,
                                ),
                                icon: const Icon(Icons.play_arrow, size: 18),
                                label: const Text('Play'),
                              ),
                              FilledButton.tonalIcon(
                                onPressed: () async {
                                  final err = await _converter
                                      .saveConvertedToGallery(_lastOutputPath!);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        err ?? 'Converted video saved to Gallery!',
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.photo_library, size: 18),
                                label: const Text('Gallery'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final name = File(_lastOutputPath!)
                                      .uri
                                      .pathSegments
                                      .last;
                                  final task = _taskForFile(
                                    _lastOutputPath!,
                                    name,
                                    sizeBytes:
                                        _lastOutputDetails?.fileSizeBytes ?? 0,
                                  );
                                  final msg = await widget.downloadManager
                                      .shareOrReveal(task);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(msg ?? 'Opened file location'),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.folder_open, size: 18),
                                label: const Text('Open / Share'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Text(
                  '4. Converted Videos (${_convertedFiles.length})',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                if (_convertedFiles.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'No converted videos yet. Converted files will appear here automatically.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  )
                else
                  ..._convertedFiles.map(
                    (entry) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(
                          Icons.movie_outlined,
                          color: Colors.deepOrange,
                        ),
                        title: Text(
                          entry.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          formatBytesCompact(entry.sizeBytes),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            IconButton(
                              tooltip: 'Play',
                              icon: const Icon(Icons.play_arrow_rounded),
                              onPressed: () => _playLocal(entry.path, entry.name, sizeBytes: entry.sizeBytes),
                            ),
                            IconButton(
                              tooltip: 'Open / Share',
                              icon: const Icon(Icons.share_outlined, size: 19),
                              onPressed: () async {
                                final task = _taskForFile(
                                  entry.path,
                                  entry.name,
                                  sizeBytes: entry.sizeBytes,
                                );
                                final msg = await widget.downloadManager
                                    .shareOrReveal(task);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(msg ?? 'Opened file location'),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        onTap: () => _playLocal(entry.path, entry.name, sizeBytes: entry.sizeBytes),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
