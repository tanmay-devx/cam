import 'dart:async';

import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';

import '../gallery/video_player_screen.dart';

/// Displays real-time Media3 Transformer MP4 export progress and actions
/// for both Sequential PiP and Freeze-frame + Live Reaction compositions.
class ExportScreen extends StatefulWidget {
  const ExportScreen({
    super.key,
    this.request,
    this.freezeRequest,
    this.proRequest,
  }) : assert(request != null || freezeRequest != null || proRequest != null);

  final PipExportRequest? request;
  final FreezeFrameExportRequest? freezeRequest;
  final ProVideoExportRequest? proRequest;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  final CameraEngineClient _client = CameraEngineClient();
  Timer? _pollTimer;

  bool _isExporting = true;
  double _progress = 0;
  String? _outputPath;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_startExport());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _startExport() async {
    setState(() {
      _isExporting = true;
      _progress = 0;
      _error = null;
      _outputPath = null;
    });

    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      try {
        final status = await _client.getExportStatus();
        if (!mounted) return;
        setState(() {
          _progress = status.progress;
          if (!status.isExporting && status.error != null) {
            _error = status.error;
          }
        });
      } catch (_) {
        // Safe poll ignore.
      }
    });

    try {
      final path = widget.freezeRequest != null
          ? await _client.exportFreezeFrameVideo(widget.freezeRequest!)
          : (widget.proRequest != null
                ? await _client.exportProVideo(widget.proRequest!)
                : await _client.exportPipVideo(widget.request!));
      _pollTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _progress = 1.0;
        _outputPath = path;
      });
    } catch (error) {
      _pollTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _error = '$error';
      });
    }
  }

  Future<void> _cancel() async {
    _pollTimer?.cancel();
    await _client.cancelExport();
    if (mounted) {
      setState(() {
        _isExporting = false;
        _error = 'Export cancelled.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pct = (_progress * 100).clamp(0, 100).toStringAsFixed(0);
    final label = widget.freezeRequest != null
        ? 'Exporting Freeze-frame video...'
        : (widget.proRequest != null
              ? (widget.proRequest!.isSplitScreen
                    ? 'Exporting Pro Split-Screen...'
                    : 'Exporting Pro PiP video...')
              : (widget.request!.isSplitScreen
                    ? 'Exporting Split-Screen video...'
                    : 'Exporting PiP video...'));

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Export MP4'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isExporting) ...[
                const Icon(Icons.movie_creation, size: 56, color: Colors.amber),
                const SizedBox(height: 16),
                Text(
                  '$label $pct%',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: _cancel,
                  icon: const Icon(Icons.close),
                  label: const Text('Cancel Export'),
                ),
              ] else if (_error != null) ...[
                const Icon(
                  Icons.error_outline,
                  size: 56,
                  color: Colors.redAccent,
                ),
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _startExport,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry Export'),
                ),
              ] else if (_outputPath != null) ...[
                const Icon(Icons.check_circle, size: 64, color: Colors.green),
                const SizedBox(height: 12),
                const Text(
                  'Export Complete!',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Saved to Gallery → Movies/CreatorCamera/\n${_outputPath!.split('/').last}',
                  style: const TextStyle(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => VideoPlayerScreen(
                          path: _outputPath!,
                          title: 'Exported Video',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Play Exported MP4'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _client.shareMedia(_outputPath!),
                  icon: const Icon(Icons.share),
                  label: const Text('Share'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
