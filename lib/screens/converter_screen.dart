import 'package:flutter/material.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import '../services/video_converter_service.dart';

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

  @override
  void initState() {
    super.initState();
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

  Future<void> _selectFile(String path) async {
    setState(() {
      _selectedPath = path;
      _isInspecting = true;
      _details = null;
      _lastOutputPath = null;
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

    if (!mounted) return;
    setState(() {
      _isConverting = false;
      if (result.success) {
        _progress = 1.0;
        _statusDetail = 'Converted to ${_selectedPreset.id}!';
        _lastOutputPath = result.outputPath;
      } else if (result.cancelled) {
        _statusDetail = 'Conversion cancelled';
      } else {
        _statusDetail = 'Failed: ${result.errorMessage}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Resolution Converter (144p–4K)'),
      ),
      body: AnimatedBuilder(
        animation: widget.downloadManager,
        builder: (context, _) {
          final completed = widget.downloadManager.completedTasks;

          return ListView(
            padding: const EdgeInsets.all(16),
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
                  return ChoiceChip(
                    label: Text(preset.label),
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
                      label: Text('Convert to ${_selectedPreset.id}'),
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
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Save Converted Video to Gallery'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
