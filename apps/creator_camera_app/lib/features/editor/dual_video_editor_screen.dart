import 'dart:async';
import 'dart:convert';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import 'export_screen.dart';

/// Real picture-in-picture dual-video editor backed by [MediaProject].
class DualVideoEditorScreen extends StatefulWidget {
  const DualVideoEditorScreen({
    super.key,
    required this.primaryVideoPath,
    required this.secondaryVideoPath,
    this.existingProject,
  });

  final String primaryVideoPath;
  final String secondaryVideoPath;
  final MediaProject? existingProject;

  @override
  State<DualVideoEditorScreen> createState() => _DualVideoEditorScreenState();
}

class _DualVideoEditorScreenState extends State<DualVideoEditorScreen> {
  final CameraEngineClient _client = CameraEngineClient();

  MethodChannel? _primaryChannel;
  MethodChannel? _secondaryChannel;
  Timer? _syncTimer;
  Timer? _persistDebounce;

  late final String _projectId;
  late String _primaryPath;
  late String _secondaryPath;
  late PipOverlaySettings _overlay;
  bool _isSplitScreen = false;
  bool _isPlaying = true;
  int _positionMs = 0;
  int _durationMs = 0;
  int _outputWidth = 720;
  int _outputHeight = 1280;

  @override
  void initState() {
    super.initState();
    _projectId =
        widget.existingProject?.id ??
        'seq_${DateTime.now().millisecondsSinceEpoch}';
    _primaryPath = widget.primaryVideoPath;
    _secondaryPath = widget.secondaryVideoPath;
    _overlay = widget.existingProject?.pipOverlay ?? const PipOverlaySettings();
    _isSplitScreen =
        widget.existingProject?.title.contains('Split') ?? false;
    unawaited(_loadMetadataAndSave());
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _persistDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadMetadataAndSave() async {
    try {
      final primaryMeta = await _client.getVideoMetadata(_primaryPath);
      if (mounted) {
        setState(() {
          _durationMs = primaryMeta.durationMs;
          if (primaryMeta.width > 0 && primaryMeta.height > 0) {
            _outputWidth = primaryMeta.width.clamp(360, 1080);
            _outputHeight = primaryMeta.height.clamp(640, 1920);
          }
        });
      }
      await _persistProject();
    } catch (_) {
      // Non-fatal metadata load.
    }
  }

  Future<void> _persistProject() async {
    final now = DateTime.now().toUtc();
    final project = MediaProject(
      id: _projectId,
      title: _isSplitScreen ? 'Dual Clip (Split)' : 'Sequential PiP',
      createdAt: widget.existingProject?.createdAt ?? now,
      updatedAt: now,
      aspectRatio: ProjectAspectRatio.vertical9x16,
      captureMode: CaptureMode.sequential,
      pipOverlay: _overlay,
      exportSettings: ExportSettings(
        width: _outputWidth,
        height: _outputHeight,
        fps: 30,
        videoBitrateBps: 8_000_000,
      ),
      tracks: [
        MediaTrack(
          id: 'primary',
          role: TrackRole.primaryVideo,
          clips: [
            MediaClip(
              id: 'clip_primary',
              sourceUri: _primaryPath,
              cameraFacing: CameraFacing.back,
              startMs: 0,
              endMs: _durationMs,
              timelineOffsetMs: 0,
              durationMs: _durationMs,
              isMuted: _overlay.audioSource == AudioSourceMix.secondaryOnly,
            ),
          ],
        ),
        MediaTrack(
          id: 'secondary',
          role: TrackRole.secondaryVideo,
          clips: [
            MediaClip(
              id: 'clip_secondary',
              sourceUri: _secondaryPath,
              cameraFacing: CameraFacing.front,
              startMs: 0,
              endMs: _durationMs,
              timelineOffsetMs: 0,
              durationMs: _durationMs,
              isMuted: _overlay.audioSource == AudioSourceMix.primaryOnly,
            ),
          ],
        ),
      ],
    );
    try {
      await _client.saveProjectJson(_projectId, jsonEncode(project.toJson()));
    } catch (_) {
      // Non-fatal local persistence.
    }
  }

  void _onPrimaryCreated(int viewId) {
    _primaryChannel = MethodChannel('com.creatorcamera/video_player_$viewId');
    _applyAudioMix();
    _startSyncTimer();
  }

  void _onSecondaryCreated(int viewId) {
    _secondaryChannel = MethodChannel('com.creatorcamera/video_player_$viewId');
    _applyAudioMix();
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(milliseconds: 350), (_) async {
      final primary = _primaryChannel;
      if (primary == null || !mounted || !_isPlaying) return;
      try {
        final state = await primary.invokeMapMethod<String, Object?>(
          'getState',
        );
        if (state == null || !mounted) return;
        setState(() {
          _positionMs = (state['positionMs'] as num?)?.toInt() ?? 0;
          final d = (state['durationMs'] as num?)?.toInt() ?? 0;
          if (d > 0) _durationMs = d;
          _isPlaying = state['isPlaying'] as bool? ?? false;
        });
      } catch (_) {
        // Ignore transient poll errors.
      }
    });
  }

  Future<void> _togglePlayPause() async {
    final cmd = _isPlaying ? 'pause' : 'play';
    await Future.wait([
      if (_primaryChannel != null) _primaryChannel!.invokeMethod<void>(cmd),
      if (_secondaryChannel != null) _secondaryChannel!.invokeMethod<void>(cmd),
    ]);
    if (mounted) setState(() => _isPlaying = !_isPlaying);
  }

  Future<void> _seekTo(double ms) async {
    final target = ms.toInt();
    await Future.wait([
      if (_primaryChannel != null)
        _primaryChannel!.invokeMethod<void>('seekTo', target),
      if (_secondaryChannel != null)
        _secondaryChannel!.invokeMethod<void>('seekTo', target),
    ]);
    if (mounted) setState(() => _positionMs = target);
  }

  Future<void> _applyAudioMix() async {
    final mutePrimary = _overlay.audioSource == AudioSourceMix.secondaryOnly;
    final muteSecondary = _overlay.audioSource == AudioSourceMix.primaryOnly;
    await Future.wait([
      if (_primaryChannel != null)
        _primaryChannel!.invokeMethod<void>('setMuted', mutePrimary),
      if (_secondaryChannel != null)
        _secondaryChannel!.invokeMethod<void>('setMuted', muteSecondary),
    ]);
  }

  void _updateOverlay(PipOverlaySettings next) {
    final audioChanged = next.audioSource != _overlay.audioSource;
    setState(() => _overlay = next);
    if (audioChanged) {
      unawaited(_applyAudioMix());
    }
    _schedulePersist();
  }

  void _schedulePersist() {
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_persistProject());
    });
  }

  void _setCorner(double x, double y) {
    _updateOverlay(_overlay.copyWith(normalizedX: x, normalizedY: y));
  }

  void _swapClips() {
    setState(() {
      final tmp = _primaryPath;
      _primaryPath = _secondaryPath;
      _secondaryPath = tmp;
    });
    _schedulePersist();
  }

  Future<void> _openExport() async {
    await _persistProject();
    if (!mounted) return;
    await Future.wait([
      if (_primaryChannel != null) _primaryChannel!.invokeMethod<void>('pause'),
      if (_secondaryChannel != null)
        _secondaryChannel!.invokeMethod<void>('pause'),
    ]);
    if (!mounted) return;

    final audioMix = switch (_overlay.audioSource) {
      AudioSourceMix.primaryOnly => AudioMixMode.primaryOnly,
      AudioSourceMix.secondaryOnly => AudioMixMode.secondaryOnly,
      AudioSourceMix.both => AudioMixMode.both,
    };

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExportScreen(
          request: PipExportRequest(
            primaryPath: _primaryPath,
            secondaryPath: _secondaryPath,
            normalizedX: _overlay.normalizedX,
            normalizedY: _overlay.normalizedY,
            scale: _overlay.scale,
            isCircle: _overlay.shape == OverlayShape.circle,
            isSplitScreen: _isSplitScreen,
            audioMix: audioMix,
            outputWidth: _outputWidth,
            outputHeight: _outputHeight,
          ),
        ),
      ),
    );
  }

  String _formatMs(int ms) {
    final total = (ms / 1000).floor();
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isCircle = _overlay.shape == OverlayShape.circle;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Dual Video Editor'),
        actions: [
          FilledButton.icon(
            onPressed: _openExport,
            icon: const Icon(Icons.file_download, size: 18),
            label: const Text('Export'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (_isSplitScreen) {
                  return Column(
                    children: [
                      Expanded(
                        child: defaultTargetPlatform == TargetPlatform.android
                            ? AndroidView(
                                key: ValueKey('top_$_primaryPath'),
                                viewType: 'com.creatorcamera/video_player',
                                creationParams: <String, Object?>{
                                  'path': _primaryPath,
                                  'muted':
                                      _overlay.audioSource ==
                                      AudioSourceMix.secondaryOnly,
                                  'looping': true,
                                  'autoPlay': true,
                                },
                                creationParamsCodec:
                                    const StandardMessageCodec(),
                                onPlatformViewCreated: _onPrimaryCreated,
                              )
                            : const ColoredBox(color: Colors.white12),
                      ),
                      const ColoredBox(
                        color: Colors.white,
                        child: SizedBox(height: 2, width: double.infinity),
                      ),
                      Expanded(
                        child: defaultTargetPlatform == TargetPlatform.android
                            ? AndroidView(
                                key: ValueKey('bot_$_secondaryPath'),
                                viewType: 'com.creatorcamera/video_player',
                                creationParams: <String, Object?>{
                                  'path': _secondaryPath,
                                  'muted':
                                      _overlay.audioSource ==
                                      AudioSourceMix.primaryOnly,
                                  'looping': true,
                                  'autoPlay': true,
                                },
                                creationParamsCodec:
                                    const StandardMessageCodec(),
                                onPlatformViewCreated: _onSecondaryCreated,
                              )
                            : const ColoredBox(color: Colors.white12),
                      ),
                    ],
                  );
                }

                final canvasW = constraints.maxWidth;
                final canvasH = constraints.maxHeight;
                final pipW = canvasW * _overlay.scale;
                final pipH = isCircle ? pipW : pipW * (4 / 3);
                final left = (_overlay.normalizedX * canvasW).clamp(
                  0.0,
                  canvasW - pipW,
                );
                final top = (_overlay.normalizedY * canvasH).clamp(
                  0.0,
                  canvasH - pipH,
                );

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (defaultTargetPlatform == TargetPlatform.android)
                      AndroidView(
                        key: ValueKey('bg_$_primaryPath'),
                        viewType: 'com.creatorcamera/video_player',
                        creationParams: <String, Object?>{
                          'path': _primaryPath,
                          'muted':
                              _overlay.audioSource ==
                              AudioSourceMix.secondaryOnly,
                          'looping': true,
                          'autoPlay': true,
                        },
                        creationParamsCodec: const StandardMessageCodec(),
                        onPlatformViewCreated: _onPrimaryCreated,
                      )
                    else
                      const Center(
                        child: Text(
                          'Primary video preview requires Android.',
                          style: TextStyle(color: Colors.white54),
                        ),
                      ),
                    Positioned(
                      left: left,
                      top: top,
                      width: pipW,
                      height: pipH,
                      child: GestureDetector(
                        onPanUpdate: (details) {
                          final nx = ((left + details.delta.dx) / canvasW)
                              .clamp(0.0, 1.0 - _overlay.scale);
                          final ny = ((top + details.delta.dy) / canvasH).clamp(
                            0.0,
                            (canvasH - pipH) / canvasH,
                          );
                          setState(() {
                            _overlay = _overlay.copyWith(
                              normalizedX: nx,
                              normalizedY: ny,
                            );
                          });
                        },
                        onPanEnd: (_) => unawaited(_persistProject()),
                        child: Container(
                          decoration: BoxDecoration(
                            shape: isCircle
                                ? BoxShape.circle
                                : BoxShape.rectangle,
                            borderRadius: isCircle
                                ? null
                                : BorderRadius.circular(14),
                            border: Border.all(color: Colors.amber, width: 2),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: defaultTargetPlatform == TargetPlatform.android
                              ? AndroidView(
                                  key: ValueKey('fg_$_secondaryPath'),
                                  viewType: 'com.creatorcamera/video_player',
                                  creationParams: <String, Object?>{
                                    'path': _secondaryPath,
                                    'muted':
                                        _overlay.audioSource ==
                                        AudioSourceMix.primaryOnly,
                                    'looping': true,
                                    'autoPlay': true,
                                  },
                                  creationParamsCodec:
                                      const StandardMessageCodec(),
                                  onPlatformViewCreated: _onSecondaryCreated,
                                )
                              : const ColoredBox(color: Colors.white12),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          _buildControls(),
        ],
      ),
    );
  }

  Widget _buildControls() {
    final maxCornerX = (1.0 - _overlay.scale).clamp(0.0, 0.95);
    return Container(
      color: const Color(0xFF141418),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: _togglePlayPause,
                  icon: Icon(
                    _isPlaying ? Icons.pause_circle : Icons.play_circle,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
                Text(
                  _formatMs(_positionMs),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                Expanded(
                  child: Slider(
                    value: _durationMs > 0
                        ? _positionMs.clamp(0, _durationMs).toDouble()
                        : 0,
                    max: _durationMs > 0 ? _durationMs.toDouble() : 1,
                    onChanged: _durationMs > 0 ? _seekTo : null,
                  ),
                ),
                Text(
                  _formatMs(_durationMs),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: false,
                        label: Text('PiP'),
                        icon: Icon(Icons.picture_in_picture_alt, size: 15),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text('Split'),
                        icon: Icon(Icons.splitscreen, size: 15),
                      ),
                    ],
                    selected: {_isSplitScreen},
                    onSelectionChanged: (set) {
                      setState(() => _isSplitScreen = set.first);
                      _schedulePersist();
                    },
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Swap clips',
                    icon: const Icon(Icons.swap_vert, color: Colors.amber),
                    onPressed: _swapClips,
                  ),
                  if (!_isSplitScreen) ...[
                    const SizedBox(width: 6),
                    SegmentedButton<OverlayShape>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: OverlayShape.rectangle,
                          icon: Icon(Icons.crop_portrait, size: 16),
                        ),
                        ButtonSegment(
                          value: OverlayShape.circle,
                          icon: Icon(Icons.circle_outlined, size: 16),
                        ),
                      ],
                      selected: {_overlay.shape},
                      onSelectionChanged: (set) =>
                          _updateOverlay(_overlay.copyWith(shape: set.first)),
                    ),
                  ],
                ],
              ),
            ),
            if (!_isSplitScreen)
              Row(
                children: [
                  const Text(
                    'Size',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  Expanded(
                    child: Slider(
                      value: _overlay.scale.clamp(0.18, 0.55),
                      min: 0.18,
                      max: 0.55,
                      onChanged: (value) =>
                          _updateOverlay(_overlay.copyWith(scale: value)),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ActionChip(
                    label: const Text('TL'),
                    onPressed: () => _setCorner(0.03, 0.03),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('TR'),
                    onPressed: () => _setCorner(maxCornerX - 0.03, 0.03),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('BL'),
                    onPressed: () => _setCorner(0.03, 0.60),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('BR'),
                    onPressed: () => _setCorner(maxCornerX - 0.03, 0.60),
                  ),
                  const SizedBox(width: 12),
                  ChoiceChip(
                    label: const Text('Both'),
                    selected: _overlay.audioSource == AudioSourceMix.both,
                    onSelected: (_) => _updateOverlay(
                      _overlay.copyWith(audioSource: AudioSourceMix.both),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('Rear'),
                    selected:
                        _overlay.audioSource == AudioSourceMix.primaryOnly,
                    onSelected: (_) => _updateOverlay(
                      _overlay.copyWith(
                        audioSource: AudioSourceMix.primaryOnly,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('Front'),
                    selected:
                        _overlay.audioSource == AudioSourceMix.secondaryOnly,
                    onSelected: (_) => _updateOverlay(
                      _overlay.copyWith(
                        audioSource: AudioSourceMix.secondaryOnly,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
