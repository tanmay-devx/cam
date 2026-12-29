import 'dart:async';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Full-screen native hardware video player inside Flutter.
class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({
    super.key,
    required this.path,
    this.title = 'Video Player',
  });

  final String path;
  final String title;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  final CameraEngineClient _client = CameraEngineClient();
  MethodChannel? _playerChannel;
  Timer? _pollTimer;

  bool _fileExists = true;
  bool _isPlaying = true;
  int _positionMs = 0;
  int _durationMs = 0;

  @override
  void initState() {
    super.initState();
    _fileExists = File(widget.path).existsSync();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    _playerChannel = MethodChannel('com.creatorcamera/video_player_$viewId');
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      final channel = _playerChannel;
      if (channel == null || !mounted) return;
      try {
        final state = await channel.invokeMapMethod<String, Object?>(
          'getState',
        );
        if (state == null || !mounted) return;
        setState(() {
          _positionMs = (state['positionMs'] as num?)?.toInt() ?? 0;
          _durationMs = (state['durationMs'] as num?)?.toInt() ?? 0;
          _isPlaying = state['isPlaying'] as bool? ?? false;
        });
      } catch (_) {
        // View may be disposing.
      }
    });
  }

  Future<void> _togglePlayPause() async {
    final channel = _playerChannel;
    if (channel == null) return;
    if (_isPlaying) {
      await channel.invokeMethod<void>('pause');
    } else {
      await channel.invokeMethod<void>('play');
    }
    if (mounted) setState(() => _isPlaying = !_isPlaying);
  }

  Future<void> _seekTo(double valueMs) async {
    final channel = _playerChannel;
    if (channel == null) return;
    await channel.invokeMethod<void>('seekTo', valueMs.toInt());
    if (mounted) setState(() => _positionMs = valueMs.toInt());
  }

  Future<void> _share() async {
    try {
      await _client.shareMedia(widget.path);
    } catch (error) {
      _showSnack('Share failed: $error');
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1B1B20),
        title: const Text('Delete video?'),
        content: const Text('This removes the MP4 file from device storage.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _client.deleteMedia(widget.path);
    if (mounted) Navigator.of(context).pop(true);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatMs(int ms) {
    final total = (ms / 1000).floor();
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        actions: [
          if (_fileExists) ...[
            IconButton(
              tooltip: 'Share',
              icon: const Icon(Icons.share),
              onPressed: _share,
            ),
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
          ],
        ],
      ),
      body: !_fileExists
          ? const Center(
              child: Text(
                'Video file is missing or was deleted.',
                style: TextStyle(color: Colors.white70),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: Center(
                    child: defaultTargetPlatform == TargetPlatform.android
                        ? AndroidView(
                            viewType: 'com.creatorcamera/video_player',
                            creationParams: <String, Object?>{
                              'path': widget.path,
                              'muted': false,
                              'looping': true,
                              'autoPlay': true,
                            },
                            creationParamsCodec: const StandardMessageCodec(),
                            onPlatformViewCreated: _onPlatformViewCreated,
                          )
                        : const Text(
                            'Video playback requires Android hardware.',
                            style: TextStyle(color: Colors.white70),
                          ),
                  ),
                ),
                Container(
                  color: const Color(0xFF141418),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Text(
                              _formatMs(_positionMs),
                              style: const TextStyle(color: Colors.white70),
                            ),
                            Expanded(
                              child: Slider(
                                value: _durationMs > 0
                                    ? _positionMs
                                          .clamp(0, _durationMs)
                                          .toDouble()
                                    : 0,
                                max: _durationMs > 0
                                    ? _durationMs.toDouble()
                                    : 1,
                                onChanged: _durationMs > 0 ? _seekTo : null,
                              ),
                            ),
                            Text(
                              _formatMs(_durationMs),
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                        IconButton.filled(
                          onPressed: _togglePlayPause,
                          iconSize: 32,
                          icon: Icon(
                            _isPlaying ? Icons.pause : Icons.play_arrow,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
