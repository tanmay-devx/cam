import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import 'export_screen.dart';
import 'pro_editor_panels.dart';

enum _EditorToolTab { layout, trim, text, color, audio }

/// Pro dual-video editor supporting PiP & Split-Screen, undo/redo, clip trimming,
/// draggable text overlays, color adjustments/presets, multi-track audio mixing,
/// and capability-gated H.264/HEVC MP4 export via Media3 Transformer.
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
  MethodChannel? _musicChannel;
  Timer? _syncTimer;
  Timer? _persistDebounce;
  int _lastAutoSeekMs = 0;

  late final String _projectId;
  late String _primaryPath;
  late String _secondaryPath;
  late PipOverlaySettings _overlay;
  late bool _isSplitScreen;
  late VideoAdjustments _adjustments;
  late List<TextOverlayItem> _textOverlays;
  late AudioTrackSettings _audioSettings;
  late ExportSettings _exportSettings;
  late EditorHistory<MediaProject> _history;

  int _primaryTrimStartMs = 0;
  int _primaryTrimEndMs = 0;
  int _secondaryTrimStartMs = 0;
  int _secondaryTrimEndMs = 0;

  _EditorToolTab _activeTab = _EditorToolTab.layout;

  bool _isPlaying = true;
  int _positionMs = 0;
  int _primaryDurationMs = 10000;
  int _secondaryDurationMs = 10000;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingProject;
    _projectId =
        existing?.id ?? 'proj_${DateTime.now().millisecondsSinceEpoch}';
    _primaryPath = widget.primaryVideoPath;
    _secondaryPath = widget.secondaryVideoPath;
    _overlay = existing?.pipOverlay ?? const PipOverlaySettings();
    _isSplitScreen = existing?.title.contains('Split') ?? false;
    _adjustments = existing?.adjustments ?? const VideoAdjustments();
    _textOverlays = List<TextOverlayItem>.from(existing?.textOverlays ?? const []);
    _audioSettings = existing?.audioSettings ?? _initialAudioFromOverlay(_overlay);
    _exportSettings =
        existing?.exportSettings ??
        const ExportSettings(
          width: 720,
          height: 1280,
          fps: 30,
          videoBitrateBps: 8000000,
        );

    final primaryClip = existing?.tracks
        .where((t) => t.role == TrackRole.primaryVideo)
        .expand((t) => t.clips)
        .firstOrNull;
    final secondaryClip = existing?.tracks
        .where((t) => t.role == TrackRole.secondaryVideo)
        .expand((t) => t.clips)
        .firstOrNull;

    _primaryTrimStartMs = primaryClip?.startMs ?? 0;
    _primaryTrimEndMs = primaryClip?.endMs ?? 0;
    _secondaryTrimStartMs = secondaryClip?.startMs ?? 0;
    _secondaryTrimEndMs = secondaryClip?.endMs ?? 0;
    if ((primaryClip?.durationMs ?? 0) > 0) {
      _primaryDurationMs = primaryClip!.durationMs;
    }
    if ((secondaryClip?.durationMs ?? 0) > 0) {
      _secondaryDurationMs = secondaryClip!.durationMs;
    }

    _history = EditorHistory<MediaProject>(_buildProjectSnapshot());
    unawaited(_loadMetadata());
    _startSyncTimer();
  }

  AudioTrackSettings _initialAudioFromOverlay(PipOverlaySettings overlay) {
    return switch (overlay.audioSource) {
      AudioSourceMix.primaryOnly => const AudioTrackSettings(
          primaryVolume: 1.0,
          secondaryVolume: 0.0,
        ),
      AudioSourceMix.secondaryOnly => const AudioTrackSettings(
          primaryVolume: 0.0,
          secondaryVolume: 1.0,
        ),
      AudioSourceMix.both => const AudioTrackSettings(
          primaryVolume: 1.0,
          secondaryVolume: 1.0,
        ),
    };
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _persistDebounce?.cancel();
    unawaited(_primaryChannel?.invokeMethod<void>('pause'));
    unawaited(_secondaryChannel?.invokeMethod<void>('pause'));
    unawaited(_musicChannel?.invokeMethod<void>('pause'));
    super.dispose();
  }

  Future<void> _loadMetadata() async {
    try {
      final pMeta = await _client.getVideoMetadata(_primaryPath);
      final sMeta = await _client.getVideoMetadata(_secondaryPath);
      if (!mounted) return;
      setState(() {
        if (pMeta.durationMs > 0) {
          _primaryDurationMs = pMeta.durationMs;
          if (_primaryTrimEndMs <= _primaryTrimStartMs ||
              _primaryTrimEndMs > pMeta.durationMs) {
            _primaryTrimEndMs = pMeta.durationMs;
          }
        }
        if (sMeta.durationMs > 0) {
          _secondaryDurationMs = sMeta.durationMs;
          if (_secondaryTrimEndMs <= _secondaryTrimStartMs ||
              _secondaryTrimEndMs > sMeta.durationMs) {
            _secondaryTrimEndMs = sMeta.durationMs;
          }
        }
      });
      if (!_history.canUndo && !_history.canRedo) {
        _history = EditorHistory<MediaProject>(_buildProjectSnapshot());
      }
      await _persistProject();
    } catch (_) {
      // Safe fallback; PlatformViews handle missing/transient metadata.
    }
  }

  MediaProject _buildProjectSnapshot() {
    final now = DateTime.now();
    return MediaProject(
      id: _projectId,
      title: _isSplitScreen ? 'Dual Clip (Split)' : 'Sequential PiP',
      createdAt: widget.existingProject?.createdAt ?? now,
      updatedAt: now,
      aspectRatio: ProjectAspectRatio.vertical9x16,
      captureMode: CaptureMode.sequential,
      tracks: [
        MediaTrack(
          id: 'track_primary',
          role: TrackRole.primaryVideo,
          clips: [
            MediaClip(
              id: 'clip_primary',
              sourceUri: _primaryPath,
              cameraFacing: CameraFacing.back,
              startMs: _primaryTrimStartMs,
              endMs: _primaryTrimEndMs,
              timelineOffsetMs: 0,
              durationMs: _primaryDurationMs,
              isMuted: _audioSettings.primaryVolume <= 0.01,
            ),
          ],
        ),
        MediaTrack(
          id: 'track_secondary',
          role: TrackRole.secondaryVideo,
          clips: [
            MediaClip(
              id: 'clip_secondary',
              sourceUri: _secondaryPath,
              cameraFacing: CameraFacing.front,
              startMs: _secondaryTrimStartMs,
              endMs: _secondaryTrimEndMs,
              timelineOffsetMs: 0,
              durationMs: _secondaryDurationMs,
              isMuted: _audioSettings.secondaryVolume <= 0.01,
            ),
          ],
        ),
      ],
      pipOverlay: _overlay,
      textOverlays: _textOverlays,
      adjustments: _adjustments,
      audioSettings: _audioSettings,
      exportSettings: _exportSettings,
    );
  }

  void _commitHistorySnapshot() {
    _history.push(_buildProjectSnapshot());
    _schedulePersist();
  }

  void _applyProjectSnapshot(MediaProject snapshot) {
    final pClip = snapshot.tracks
        .where((t) => t.role == TrackRole.primaryVideo)
        .expand((t) => t.clips)
        .firstOrNull;
    final sClip = snapshot.tracks
        .where((t) => t.role == TrackRole.secondaryVideo)
        .expand((t) => t.clips)
        .firstOrNull;

    setState(() {
      if (pClip != null) {
        _primaryPath = pClip.sourceUri;
        _primaryTrimStartMs = pClip.startMs;
        _primaryTrimEndMs = pClip.endMs;
      }
      if (sClip != null) {
        _secondaryPath = sClip.sourceUri;
        _secondaryTrimStartMs = sClip.startMs;
        _secondaryTrimEndMs = sClip.endMs;
      }
      _overlay = snapshot.pipOverlay ?? const PipOverlaySettings();
      _isSplitScreen = snapshot.title.contains('Split');
      _adjustments = snapshot.adjustments;
      _textOverlays = List<TextOverlayItem>.from(snapshot.textOverlays);
      _audioSettings = snapshot.audioSettings;
      _exportSettings = snapshot.exportSettings;
    });
    unawaited(_syncPreviewAudio());
    _schedulePersist();
  }

  void _undo() {
    final prev = _history.undo();
    if (prev != null) _applyProjectSnapshot(prev);
  }

  void _redo() {
    final next = _history.redo();
    if (next != null) _applyProjectSnapshot(next);
  }

  Future<void> _persistProject() async {
    final project = _buildProjectSnapshot();
    try {
      await _client.saveProjectJson(_projectId, jsonEncode(project.toJson()));
    } catch (_) {
      // Offline persistence errors do not block preview.
    }
  }

  void _schedulePersist() {
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_persistProject());
    });
  }

  void _onPrimaryCreated(int viewId) {
    _primaryChannel = MethodChannel('com.creatorcamera/video_player_$viewId');
    unawaited(_syncPreviewAudio());
  }

  void _onSecondaryCreated(int viewId) {
    _secondaryChannel = MethodChannel('com.creatorcamera/video_player_$viewId');
    unawaited(_syncPreviewAudio());
  }

  void _onMusicCreated(int viewId) {
    _musicChannel = MethodChannel('com.creatorcamera/video_player_$viewId');
    unawaited(_syncPreviewAudio());
  }

  Future<void> _syncPreviewAudio() async {
    await _primaryChannel?.invokeMethod<void>(
      'setVolume',
      _audioSettings.primaryVolume.clamp(0.0, 1.0),
    );
    await _secondaryChannel?.invokeMethod<void>(
      'setVolume',
      _audioSettings.secondaryVolume.clamp(0.0, 1.0),
    );
    await _musicChannel?.invokeMethod<void>(
      'setVolume',
      _audioSettings.musicVolume.clamp(0.0, 1.0),
    );
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(milliseconds: 250), (_) async {
      if (!mounted || _primaryChannel == null) return;
      try {
        final state = await _primaryChannel!.invokeMapMethod<String, Object?>(
          'getState',
        );
        if (!mounted || state == null) return;
        final pos = (state['positionMs'] as num?)?.toInt() ?? 0;
        final dur = (state['durationMs'] as num?)?.toInt() ?? _primaryDurationMs;
        final trimEnd = _primaryTrimEndMs > _primaryTrimStartMs
            ? _primaryTrimEndMs
            : dur;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (_isPlaying &&
            trimEnd > 0 &&
            (pos >= trimEnd || pos < _primaryTrimStartMs - 250) &&
            nowMs - _lastAutoSeekMs > 500) {
          _lastAutoSeekMs = nowMs;
          await _seekTo(_primaryTrimStartMs);
          return;
        }
        setState(() {
          _positionMs = pos;
          if (dur > 0) _primaryDurationMs = dur;
          _isPlaying = (state['isPlaying'] as bool?) ?? _isPlaying;
        });
      } catch (_) {}
    });
  }

  Future<void> _togglePlayPause() async {
    final nextPlay = !_isPlaying;
    setState(() => _isPlaying = nextPlay);
    final cmd = nextPlay ? 'play' : 'pause';
    await _primaryChannel?.invokeMethod<void>(cmd);
    await _secondaryChannel?.invokeMethod<void>(cmd);
    await _musicChannel?.invokeMethod<void>(cmd);
  }

  Future<void> _seekTo(int ms) async {
    setState(() => _positionMs = ms);
    await _primaryChannel?.invokeMethod<void>('seekTo', ms);
    final secTarget = (_secondaryTrimStartMs + (ms - _primaryTrimStartMs))
        .clamp(0, _secondaryDurationMs);
    await _secondaryChannel?.invokeMethod<void>('seekTo', secTarget);
    await _musicChannel?.invokeMethod<void>('seekTo', ms);
  }

  void _updateOverlay(PipOverlaySettings next, {bool commit = true}) {
    setState(() => _overlay = next);
    if (commit) {
      _commitHistorySnapshot();
    } else {
      _schedulePersist();
    }
  }

  void _swapClips() {
    setState(() {
      final tmpPath = _primaryPath;
      _primaryPath = _secondaryPath;
      _secondaryPath = tmpPath;

      final tmpDur = _primaryDurationMs;
      _primaryDurationMs = _secondaryDurationMs;
      _secondaryDurationMs = tmpDur;

      final tmpStart = _primaryTrimStartMs;
      _primaryTrimStartMs = _secondaryTrimStartMs;
      _secondaryTrimStartMs = tmpStart;

      final tmpEnd = _primaryTrimEndMs;
      _primaryTrimEndMs = _secondaryTrimEndMs;
      _secondaryTrimEndMs = tmpEnd;
    });
    _commitHistorySnapshot();
  }

  Future<void> _pickMusic() async {
    try {
      final uri = await _client.pickAudioFile();
      if (!mounted || uri == null || uri.isEmpty) return;
      setState(() {
        _audioSettings = _audioSettings.copyWith(musicUri: uri);
      });
      _commitHistorySnapshot();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not pick audio: $e')),
      );
    }
  }

  Future<void> _openTextDialog({TextOverlayItem? editing}) async {
    final result = await showDialog<TextOverlayItem>(
      context: context,
      builder: (_) => _TextOverlayEditorDialog(editing: editing),
    );

    if (result == null || !mounted) return;
    setState(() {
      if (result.text.isEmpty && editing != null) {
        _textOverlays.removeWhere((e) => e.id == editing.id);
      } else if (editing != null) {
        final idx = _textOverlays.indexWhere((e) => e.id == editing.id);
        if (idx >= 0) {
          _textOverlays[idx] = result;
        }
      } else {
        _textOverlays.add(result);
      }
    });
    _commitHistorySnapshot();
  }

  Future<void> _openExport() async {
    await _primaryChannel?.invokeMethod<void>('pause');
    await _secondaryChannel?.invokeMethod<void>('pause');
    await _musicChannel?.invokeMethod<void>('pause');
    if (mounted) setState(() => _isPlaying = false);
    await _persistProject();

    var caps = const ExportCapabilityReport(
      supportsHevc: false,
      supports4k: false,
      supports60Fps: false,
    );
    try {
      caps = await _client.getExportCapabilities();
    } catch (_) {}

    if (!mounted) return;
    final config = await showModalBottomSheet<ProExportConfig>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ProExportOptionsSheet(
        capabilities: caps,
        initialSettings: _exportSettings,
      ),
    );
    if (config == null || !mounted) return;

    _exportSettings = ExportSettings(
      width: config.width,
      height: config.height,
      fps: config.fps,
      videoBitrateBps: config.bitrateBps,
      codec: config.useHevc ? VideoCodec.hevc : VideoCodec.h264,
    );
    await _persistProject();
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExportScreen(
          proRequest: ProVideoExportRequest(
            primaryPath: _primaryPath,
            secondaryPath: _secondaryPath,
            isSplitScreen: _isSplitScreen,
            isCircle: _overlay.shape == OverlayShape.circle,
            normalizedX: _overlay.normalizedX,
            normalizedY: _overlay.normalizedY,
            scale: _overlay.scale,
            primaryTrimStartMs: _primaryTrimStartMs,
            primaryTrimEndMs: _primaryTrimEndMs,
            secondaryTrimStartMs: _secondaryTrimStartMs,
            secondaryTrimEndMs: _secondaryTrimEndMs,
            brightness: _adjustments.brightness,
            contrast: _adjustments.contrast,
            saturation: _adjustments.saturation,
            filterPreset: _adjustments.filterPreset,
            primaryVolume: _audioSettings.primaryVolume,
            secondaryVolume: _audioSettings.secondaryVolume,
            musicPath: _audioSettings.musicUri,
            musicVolume: _audioSettings.musicVolume,
            textOverlays: _textOverlays
                .map(
                  (t) => TextOverlaySpec(
                    text: t.text,
                    normalizedX: t.normalizedX,
                    normalizedY: t.normalizedY,
                    fontSize: t.fontSize,
                    colorValue: t.colorValue,
                    backgroundColorValue: t.backgroundColorValue,
                    startMs: t.startMs,
                    endMs: t.endMs,
                  ),
                )
                .toList(),
            outputWidth: config.width,
            outputHeight: config.height,
            fps: config.fps,
            videoBitrateBps: config.bitrateBps,
            useHevc: config.useHevc,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isCircle = _overlay.shape == OverlayShape.circle;

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Editor', style: TextStyle(fontSize: 17)),
        actions: [
          IconButton(
            tooltip: 'Undo',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            onPressed: _history.canUndo ? _undo : null,
            icon: const Icon(Icons.undo, size: 20),
          ),
          IconButton(
            tooltip: 'Redo',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            onPressed: _history.canRedo ? _redo : null,
            icon: const Icon(Icons.redo, size: 20),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8, left: 4),
            child: FilledButton.icon(
              onPressed: _openExport,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.amber,
                foregroundColor: Colors.black,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(Icons.download, size: 17),
              label: const Text('Export', style: TextStyle(fontSize: 13)),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final canvasW = constraints.maxWidth;
                final canvasH = constraints.maxHeight;
                final pipW = canvasW * _overlay.scale;
                final pipH = isCircle ? pipW : pipW * (16 / 9);
                final left = (_overlay.normalizedX * canvasW).clamp(
                  0.0,
                  (canvasW - pipW).clamp(0.0, canvasW),
                );
                final top = (_overlay.normalizedY * canvasH).clamp(
                  0.0,
                  (canvasH - pipH).clamp(0.0, canvasH),
                );

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Builder(
                      builder: (_) {
                        final videoContent = _isSplitScreen
                            ? Column(
                                children: [
                                  Expanded(
                                    child: AndroidView(
                                      key: ValueKey('top_$_primaryPath'),
                                      viewType: 'com.creatorcamera/video_player',
                                      creationParams: {
                                        'path': _primaryPath,
                                        'muted':
                                            _audioSettings.primaryVolume <= 0.01,
                                        'looping': true,
                                        'autoPlay': true,
                                      },
                                      creationParamsCodec:
                                          const StandardMessageCodec(),
                                      onPlatformViewCreated: _onPrimaryCreated,
                                    ),
                                  ),
                                  Container(height: 2, color: Colors.black),
                                  Expanded(
                                    child: AndroidView(
                                      key: ValueKey('bot_$_secondaryPath'),
                                      viewType: 'com.creatorcamera/video_player',
                                      creationParams: {
                                        'path': _secondaryPath,
                                        'muted':
                                            _audioSettings.secondaryVolume <=
                                            0.01,
                                        'looping': true,
                                        'autoPlay': true,
                                      },
                                      creationParamsCodec:
                                          const StandardMessageCodec(),
                                      onPlatformViewCreated: _onSecondaryCreated,
                                    ),
                                  ),
                                ],
                              )
                            : Stack(
                                fit: StackFit.expand,
                                children: [
                                  AndroidView(
                                    key: ValueKey('bg_$_primaryPath'),
                                    viewType: 'com.creatorcamera/video_player',
                                    creationParams: {
                                      'path': _primaryPath,
                                      'muted':
                                          _audioSettings.primaryVolume <= 0.01,
                                      'looping': true,
                                      'autoPlay': true,
                                    },
                                    creationParamsCodec:
                                        const StandardMessageCodec(),
                                    onPlatformViewCreated: _onPrimaryCreated,
                                  ),
                                  Positioned(
                                    left: left,
                                    top: top,
                                    width: pipW,
                                    height: pipH,
                                    child: GestureDetector(
                                      onPanUpdate: (details) {
                                        final nextX =
                                            ((left + details.delta.dx) /
                                                    math.max(1.0, canvasW))
                                                .clamp(
                                                  0.0,
                                                  (1.0 - _overlay.scale)
                                                      .clamp(0.0, 1.0),
                                                );
                                        final nextY =
                                            ((top + details.delta.dy) /
                                                    math.max(1.0, canvasH))
                                                .clamp(0.0, 0.85);
                                        setState(() {
                                          _overlay = _overlay.copyWith(
                                            normalizedX: nextX,
                                            normalizedY: nextY,
                                          );
                                        });
                                      },
                                      onPanEnd: (_) => _commitHistorySnapshot(),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          shape: isCircle
                                              ? BoxShape.circle
                                              : BoxShape.rectangle,
                                          borderRadius: isCircle
                                              ? null
                                              : BorderRadius.circular(14),
                                          border: Border.all(
                                            color: Colors.amber,
                                            width: 2,
                                          ),
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: AndroidView(
                                          key: ValueKey('fg_$_secondaryPath'),
                                          viewType:
                                              'com.creatorcamera/video_player',
                                          creationParams: {
                                            'path': _secondaryPath,
                                            'muted':
                                                _audioSettings
                                                    .secondaryVolume <=
                                                0.01,
                                            'looping': true,
                                            'autoPlay': true,
                                          },
                                          creationParamsCodec:
                                              const StandardMessageCodec(),
                                          onPlatformViewCreated:
                                              _onSecondaryCreated,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );

                        final isNeutralColor =
                            _adjustments.filterPreset == 'none' &&
                            _adjustments.brightness.abs() < 0.01 &&
                            _adjustments.contrast.abs() < 0.01 &&
                            (_adjustments.saturation - 1.0).abs() < 0.01;
                        if (isNeutralColor) return videoContent;
                        return ColorFiltered(
                          colorFilter: ColorFilter.matrix(
                            buildVideoColorMatrix(_adjustments),
                          ),
                          child: videoContent,
                        );
                      },
                    ),
                    // Interactive Draggable Text Overlays (respects timed caption windows)
                    for (var i = 0; i < _textOverlays.length; i++)
                      if ((_textOverlays[i].startMs <= 0 &&
                              _textOverlays[i].endMs <= 0) ||
                          (_positionMs >= _textOverlays[i].startMs &&
                              (_textOverlays[i].endMs <= 0 ||
                                  _positionMs <= _textOverlays[i].endMs)))
                        _DraggableTextPreview(
                        item: _textOverlays[i],
                        canvasWidth: canvasW,
                        canvasHeight: canvasH,
                        onMove: (nx, ny) {
                          setState(() {
                            _textOverlays[i] = _textOverlays[i].copyWith(
                              normalizedX: nx,
                              normalizedY: ny,
                            );
                          });
                        },
                        onMoveEnd: _commitHistorySnapshot,
                        onTap: () => unawaited(
                          _openTextDialog(editing: _textOverlays[i]),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          _buildBottomDock(),
        ],
      ),
    );
  }

  Widget _buildBottomDock() {
    final safeTotalDur = math.max(1000, _primaryDurationMs);
    final trimStart = _primaryTrimStartMs.clamp(0, safeTotalDur - 1);
    final trimEnd = _primaryTrimEndMs > trimStart
        ? _primaryTrimEndMs.clamp(trimStart + 1, safeTotalDur)
        : safeTotalDur;
    final maxDockH = MediaQuery.of(context).size.height * 0.42;

    return Container(
      color: const Color(0xFF141414),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxDockH),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
            Row(
              children: [
                IconButton.filled(
                  onPressed: _togglePlayPause,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow),
                ),
                const SizedBox(width: 8),
                Text(
                  formatCompactMs(_positionMs),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                Expanded(
                  child: Slider(
                    value: _positionMs.toDouble().clamp(
                      0,
                      _primaryDurationMs.toDouble().clamp(1, 3600000),
                    ),
                    min: 0,
                    max: _primaryDurationMs.toDouble().clamp(1, 3600000),
                    activeColor: Colors.amber,
                    onChanged: (v) => unawaited(_seekTo(v.round())),
                  ),
                ),
                Text(
                  formatCompactMs(trimEnd),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _TabChip(
                    icon: Icons.picture_in_picture_alt,
                    label: 'Layout',
                    selected: _activeTab == _EditorToolTab.layout,
                    onTap: () => setState(() => _activeTab = _EditorToolTab.layout),
                  ),
                  _TabChip(
                    icon: Icons.content_cut,
                    label: 'Trim',
                    selected: _activeTab == _EditorToolTab.trim,
                    onTap: () => setState(() => _activeTab = _EditorToolTab.trim),
                  ),
                  _TabChip(
                    icon: Icons.title,
                    label: 'Text',
                    selected: _activeTab == _EditorToolTab.text,
                    onTap: () => setState(() => _activeTab = _EditorToolTab.text),
                  ),
                  _TabChip(
                    icon: Icons.tune,
                    label: 'Color',
                    selected: _activeTab == _EditorToolTab.color,
                    onTap: () => setState(() => _activeTab = _EditorToolTab.color),
                  ),
                  _TabChip(
                    icon: Icons.graphic_eq,
                    label: 'Audio',
                    selected: _activeTab == _EditorToolTab.audio,
                    onTap: () => setState(() => _activeTab = _EditorToolTab.audio),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            switch (_activeTab) {
              _EditorToolTab.layout => _buildLayoutPanel(),
              _EditorToolTab.trim => ProTrimPanel(
                  primaryDurationMs: _primaryDurationMs,
                  primaryStartMs: _primaryTrimStartMs,
                  primaryEndMs: _primaryTrimEndMs,
                  secondaryDurationMs: _secondaryDurationMs,
                  secondaryStartMs: _secondaryTrimStartMs,
                  secondaryEndMs: _secondaryTrimEndMs,
                  onPrimaryChanged: (s, e) {
                    setState(() {
                      _primaryTrimStartMs = s;
                      _primaryTrimEndMs = e;
                    });
                    _schedulePersist();
                  },
                  onSecondaryChanged: (s, e) {
                    setState(() {
                      _secondaryTrimStartMs = s;
                      _secondaryTrimEndMs = e;
                    });
                    _schedulePersist();
                  },
                  onChangeEnd: _commitHistorySnapshot,
                  onReset: () {
                    setState(() {
                      _primaryTrimStartMs = 0;
                      _primaryTrimEndMs = _primaryDurationMs;
                      _secondaryTrimStartMs = 0;
                      _secondaryTrimEndMs = _secondaryDurationMs;
                    });
                    _commitHistorySnapshot();
                  },
                ),
              _EditorToolTab.text => ProTextPanel(
                  overlays: _textOverlays,
                  onAdd: () => unawaited(_openTextDialog()),
                  onEdit: (item) => unawaited(_openTextDialog(editing: item)),
                  onDelete: (id) {
                    setState(() => _textOverlays.removeWhere((e) => e.id == id));
                    _commitHistorySnapshot();
                  },
                ),
              _EditorToolTab.color => ProColorPanel(
                  adjustments: _adjustments,
                  onChanged: (next) {
                    setState(() => _adjustments = next);
                    _schedulePersist();
                  },
                  onPresetOrSliderEnd: _commitHistorySnapshot,
                  onReset: () {
                    setState(() => _adjustments = const VideoAdjustments());
                    _commitHistorySnapshot();
                  },
                ),
              _EditorToolTab.audio => ProAudioPanel(
                  settings: _audioSettings,
                  onChanged: (next) {
                    setState(() => _audioSettings = next);
                    unawaited(_syncPreviewAudio());
                    _schedulePersist();
                  },
                  onChangeEnd: _commitHistorySnapshot,
                  onPickMusic: () => unawaited(_pickMusic()),
                  onClearMusic: () {
                    setState(
                      () => _audioSettings = _audioSettings.copyWith(clearMusic: true),
                    );
                    _musicChannel = null;
                    _commitHistorySnapshot();
                  },
                ),
            },
            if (_audioSettings.musicUri != null &&
                _audioSettings.musicUri!.isNotEmpty)
              SizedBox(
                width: 1,
                height: 1,
                child: Opacity(
                  opacity: 0.01,
                  child: AndroidView(
                    key: ValueKey('music_${_audioSettings.musicUri}'),
                    viewType: 'com.creatorcamera/video_player',
                    creationParams: {
                      'path': _audioSettings.musicUri,
                      'audioOnly': true,
                      'muted': false,
                      'looping': true,
                      'autoPlay': _isPlaying,
                    },
                    creationParamsCodec: const StandardMessageCodec(),
                    onPlatformViewCreated: _onMusicCreated,
                  ),
                ),
              ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLayoutPanel() {
    final maxCornerX = (1.0 - _overlay.scale).clamp(0.0, 0.95);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('PiP'),
                    icon: Icon(Icons.picture_in_picture, size: 16),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Split'),
                    icon: Icon(Icons.splitscreen, size: 16),
                  ),
                ],
                selected: {_isSplitScreen},
                onSelectionChanged: (set) {
                  setState(() => _isSplitScreen = set.first);
                  _commitHistorySnapshot();
                },
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Swap top/overlay clip',
                onPressed: _swapClips,
                icon: const Icon(Icons.swap_vert, size: 20),
              ),
              if (!_isSplitScreen) ...[
                const SizedBox(width: 8),
                SegmentedButton<OverlayShape>(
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
        if (!_isSplitScreen) ...[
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
                  activeColor: Colors.amber,
                  onChanged: (value) => _updateOverlay(
                    _overlay.copyWith(scale: value),
                    commit: false,
                  ),
                  onChangeEnd: (_) => _commitHistorySnapshot(),
                ),
              ),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                const Text(
                  'Corner: ',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
                for (final corner in [
                  ('Top-Left', 0.04, 0.04),
                  ('Top-Right', maxCornerX, 0.04),
                  ('Bot-Left', 0.04, 0.65),
                  ('Bot-Right', maxCornerX, 0.65),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      label: Text(
                        corner.$1,
                        style: const TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _updateOverlay(
                        _overlay.copyWith(
                          normalizedX: corner.$2,
                          normalizedY: corner.$3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        avatar: Icon(
          icon,
          size: 16,
          color: selected ? Colors.black : Colors.white70,
        ),
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _DraggableTextPreview extends StatelessWidget {
  const _DraggableTextPreview({
    required this.item,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.onMove,
    required this.onMoveEnd,
    required this.onTap,
  });

  final TextOverlayItem item;
  final double canvasWidth;
  final double canvasHeight;
  final void Function(double nx, double ny) onMove;
  final VoidCallback onMoveEnd;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final safeMaxX = math.max(16.0, canvasWidth - 16.0);
    final safeMaxY = math.max(16.0, canvasHeight - 16.0);
    final x = (item.normalizedX * canvasWidth).clamp(16.0, safeMaxX);
    final y = (item.normalizedY * canvasHeight).clamp(16.0, safeMaxY);

    return Positioned(
      left: x,
      top: y,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: GestureDetector(
          onTap: onTap,
          onPanUpdate: (d) {
            final nx = ((x + d.delta.dx) / math.max(1.0, canvasWidth)).clamp(
              0.08,
              0.92,
            );
            final ny = ((y + d.delta.dy) / math.max(1.0, canvasHeight)).clamp(
              0.08,
              0.92,
            );
            onMove(nx, ny);
          },
          onPanEnd: (_) => onMoveEnd(),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Color(item.backgroundColorValue),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
            ),
            child: Text(
              item.text,
              style: TextStyle(
                color: Color(item.colorValue),
                fontSize: item.fontSize,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TextOverlayEditorDialog extends StatefulWidget {
  const _TextOverlayEditorDialog({this.editing});

  final TextOverlayItem? editing;

  @override
  State<_TextOverlayEditorDialog> createState() =>
      _TextOverlayEditorDialogState();
}

class _TextOverlayEditorDialogState extends State<_TextOverlayEditorDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.editing?.text ?? '',
  );
  late double _fontSize = widget.editing?.fontSize ?? 24.0;
  late int _colorVal = widget.editing?.colorValue ?? 0xFFFFFFFF;
  late int _bgColorVal = widget.editing?.backgroundColorValue ?? 0x99000000;
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    return AlertDialog(
      title: Text(editing == null ? 'Add Text Overlay' : 'Edit Text'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: 80,
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
              decoration: InputDecoration(
                labelText: 'Overlay Text',
                hintText: 'e.g. Behind the scenes',
                errorText: _errorText,
              ),
            ),
            Row(
              children: [
                const Text('Size', style: TextStyle(fontSize: 13)),
                Expanded(
                  child: Slider(
                    value: _fontSize.clamp(16.0, 42.0),
                    min: 16,
                    max: 42,
                    onChanged: (v) => setState(() => _fontSize = v),
                  ),
                ),
                Text('${_fontSize.round()}'),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final c in const [
                  0xFFFFFFFF,
                  0xFFFFD54F,
                  0xFF4DD0E1,
                  0xFFFF5252,
                  0xFF111111,
                ])
                  GestureDetector(
                    onTap: () => setState(() => _colorVal = c),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _colorVal == c ? Colors.amber : Colors.white24,
                          width: _colorVal == c ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Pill Bg'),
                  selected: _bgColorVal != 0x00000000,
                  onSelected: (_) => setState(() => _bgColorVal = 0x99000000),
                ),
                ChoiceChip(
                  label: const Text('No Bg'),
                  selected: _bgColorVal == 0x00000000,
                  onSelected: (_) => setState(() => _bgColorVal = 0x00000000),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        if (editing != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop(
              editing.copyWith(text: ''),
            ),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            child: const Text('Delete'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final txt = _controller.text.trim();
            if (txt.isEmpty) {
              setState(() => _errorText = 'Enter overlay text first');
              return;
            }
            Navigator.of(context).pop(
              TextOverlayItem(
                id: editing?.id ??
                    'txt_${DateTime.now().millisecondsSinceEpoch}',
                text: txt,
                normalizedX: editing?.normalizedX ?? 0.5,
                normalizedY: editing?.normalizedY ?? 0.22,
                fontSize: _fontSize,
                colorValue: _colorVal,
                backgroundColorValue: _bgColorVal,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
