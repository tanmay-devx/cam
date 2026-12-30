import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import 'export_screen.dart';
import 'pro_editor_panels.dart';

/// Freeze-frame photo background + draggable/resizable live reaction video editor.
class FreezeFrameEditorScreen extends StatefulWidget {
  const FreezeFrameEditorScreen({
    super.key,
    required this.backgroundPhotoPath,
    required this.reactionVideoPath,
    this.existingProject,
    this.onRetakeReaction,
    this.onReplaceBackground,
  });

  final String backgroundPhotoPath;
  final String reactionVideoPath;
  final MediaProject? existingProject;
  final VoidCallback? onRetakeReaction;
  final VoidCallback? onReplaceBackground;

  @override
  State<FreezeFrameEditorScreen> createState() =>
      _FreezeFrameEditorScreenState();
}

class _FreezeFrameEditorScreenState extends State<FreezeFrameEditorScreen> {
  final CameraEngineClient _client = CameraEngineClient();
  MethodChannel? _reactionChannel;
  Timer? _pollTimer;
  Timer? _persistDebounce;

  late final String _projectId;
  late PipOverlaySettings _overlay;
  late String _filterPreset;
  late List<TextOverlayItem> _textOverlays;
  bool _isPlaying = true;
  bool _muteAudio = false;
  int _positionMs = 0;
  int _durationMs = 0;
  int _outputWidth = 720;
  int _outputHeight = 1280;

  @override
  void initState() {
    super.initState();
    _projectId =
        widget.existingProject?.id ??
        'frz_${DateTime.now().millisecondsSinceEpoch}';
    _overlay =
        widget.existingProject?.pipOverlay ??
        const PipOverlaySettings(
          normalizedX: 0.62,
          normalizedY: 0.08,
          scale: 0.32,
          shape: OverlayShape.circle,
        );
    _filterPreset = widget.existingProject?.adjustments.filterPreset ?? 'none';
    _textOverlays = List<TextOverlayItem>.from(
      widget.existingProject?.textOverlays ?? const [],
    );
    _muteAudio = _overlay.audioSource == AudioSourceMix.primaryOnly;
    unawaited(_loadMetaAndSave());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _persistDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadMetaAndSave() async {
    try {
      final meta = await _client.getVideoMetadata(widget.reactionVideoPath);
      if (mounted) {
        setState(() {
          _durationMs = meta.durationMs;
          if (meta.width > 0 && meta.height > 0) {
            _outputWidth = meta.width.clamp(360, 1080);
            _outputHeight = meta.height.clamp(640, 1920);
          }
        });
      }
      await _persistProject();
    } catch (_) {
      // Non-fatal metadata fetch.
    }
  }

  Future<void> _persistProject() async {
    final now = DateTime.now().toUtc();
    final project = MediaProject(
      id: _projectId,
      title: 'Freeze-frame Reaction',
      createdAt: widget.existingProject?.createdAt ?? now,
      updatedAt: now,
      aspectRatio: ProjectAspectRatio.vertical9x16,
      captureMode: CaptureMode.freezeOverlay,
      pipOverlay: _overlay.copyWith(
        audioSource: _muteAudio
            ? AudioSourceMix.primaryOnly
            : AudioSourceMix.secondaryOnly,
      ),
      adjustments: VideoAdjustments(filterPreset: _filterPreset),
      textOverlays: _textOverlays,
      captions: widget.existingProject?.captions ?? const [],
      exportSettings: ExportSettings(
        width: _outputWidth,
        height: _outputHeight,
        fps: 30,
        videoBitrateBps: 8_000_000,
      ),
      tracks: [
        MediaTrack(
          id: 'bg_photo',
          role: TrackRole.freezeFrame,
          clips: [
            MediaClip(
              id: 'clip_bg',
              sourceUri: widget.backgroundPhotoPath,
              cameraFacing: CameraFacing.back,
              startMs: 0,
              endMs: _durationMs,
              timelineOffsetMs: 0,
              durationMs: _durationMs,
            ),
          ],
        ),
        MediaTrack(
          id: 'reaction',
          role: TrackRole.secondaryVideo,
          clips: [
            MediaClip(
              id: 'clip_reaction',
              sourceUri: widget.reactionVideoPath,
              cameraFacing: CameraFacing.front,
              startMs: 0,
              endMs: _durationMs,
              timelineOffsetMs: 0,
              durationMs: _durationMs,
              isMuted: _muteAudio,
            ),
          ],
        ),
      ],
    );
    try {
      await _client.saveProjectJson(_projectId, jsonEncode(project.toJson()));
    } catch (_) {
      // Non-fatal offline save.
    }
  }

  void _onReactionCreated(int viewId) {
    _reactionChannel = MethodChannel('com.creatorcamera/video_player_$viewId');
    unawaited(_reactionChannel?.invokeMethod<void>('setMuted', _muteAudio));
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 350), (_) async {
      final ch = _reactionChannel;
      if (ch == null || !mounted || !_isPlaying) return;
      try {
        final state = await ch.invokeMapMethod<String, Object?>('getState');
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
    final ch = _reactionChannel;
    if (ch == null) return;
    await ch.invokeMethod<void>(_isPlaying ? 'pause' : 'play');
    if (mounted) setState(() => _isPlaying = !_isPlaying);
  }

  Future<void> _seekTo(double ms) async {
    await _reactionChannel?.invokeMethod<void>('seekTo', ms.toInt());
    if (mounted) setState(() => _positionMs = ms.toInt());
  }

  Future<void> _toggleAudio() async {
    final next = !_muteAudio;
    await _reactionChannel?.invokeMethod<void>('setMuted', next);
    setState(() => _muteAudio = next);
    unawaited(_persistProject());
  }

  void _updateOverlay(PipOverlaySettings next) {
    setState(() => _overlay = next);
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_persistProject());
    });
  }

  Future<void> _addTextOverlay() async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Text / Title'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(hintText: 'e.g. Reaction time!'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (text == null || text.isEmpty || !mounted) return;
    setState(() {
      _textOverlays.add(
        TextOverlayItem(
          id: 'frz_txt_${DateTime.now().millisecondsSinceEpoch}',
          text: text,
          normalizedX: 0.5,
          normalizedY: 0.22,
        ),
      );
    });
    unawaited(_persistProject());
  }

  Future<void> _openExport() async {
    await _persistProject();
    await _reactionChannel?.invokeMethod<void>('pause');
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExportScreen(
          freezeRequest: FreezeFrameExportRequest(
            backgroundPhotoPath: widget.backgroundPhotoPath,
            reactionVideoPath: widget.reactionVideoPath,
            normalizedX: _overlay.normalizedX,
            normalizedY: _overlay.normalizedY,
            scale: _overlay.scale,
            isCircle: _overlay.shape == OverlayShape.circle,
            muteReactionAudio: _muteAudio,
            outputWidth: _outputWidth,
            outputHeight: _outputHeight,
            filterPreset: _filterPreset,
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
                .toList(growable: false),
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
    final maxCornerX = (1.0 - _overlay.scale).clamp(0.0, 0.95);

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Freeze-frame Editor'),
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
                    Builder(
                      builder: (_) {
                        final content = Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.file(
                              File(widget.backgroundPhotoPath),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const ColoredBox(
                                color: Color(0xFF1B1B20),
                                child: Center(
                                  child: Text(
                                    'Background photo missing.',
                                    style: TextStyle(color: Colors.white70),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: left,
                              top: top,
                              width: pipW,
                              height: pipH,
                              child: GestureDetector(
                                onPanUpdate: (details) {
                                  final nx =
                                      ((left + details.delta.dx) /
                                              math.max(1.0, canvasW))
                                          .clamp(
                                            0.0,
                                            (1.0 - _overlay.scale)
                                                .clamp(0.0, 1.0),
                                          );
                                  final ny =
                                      ((top + details.delta.dy) /
                                              math.max(1.0, canvasH))
                                          .clamp(
                                            0.0,
                                            ((canvasH - pipH) /
                                                    math.max(1.0, canvasH))
                                                .clamp(0.0, 1.0),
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
                                    border: Border.all(
                                      color: Colors.amber,
                                      width: 2,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child:
                                      defaultTargetPlatform ==
                                          TargetPlatform.android
                                      ? AndroidView(
                                          viewType:
                                              'com.creatorcamera/video_player',
                                          creationParams: <String, Object?>{
                                            'path': widget.reactionVideoPath,
                                            'muted': _muteAudio,
                                            'looping': true,
                                            'autoPlay': true,
                                          },
                                          creationParamsCodec:
                                              const StandardMessageCodec(),
                                          onPlatformViewCreated:
                                              _onReactionCreated,
                                        )
                                      : const ColoredBox(color: Colors.white12),
                                ),
                              ),
                            ),
                          ],
                        );
                        if (_filterPreset == 'none') return content;
                        return ColorFiltered(
                          colorFilter: ColorFilter.matrix(
                            buildVideoColorMatrix(
                              VideoAdjustments(filterPreset: _filterPreset),
                            ),
                          ),
                          child: content,
                        );
                      },
                    ),
                    for (var i = 0; i < _textOverlays.length; i++)
                      if ((_textOverlays[i].startMs <= 0 &&
                              _textOverlays[i].endMs <= 0) ||
                          (_positionMs >= _textOverlays[i].startMs &&
                              (_textOverlays[i].endMs <= 0 ||
                                  _positionMs <= _textOverlays[i].endMs)))
                        Positioned(
                          left: (_textOverlays[i].normalizedX * canvasW).clamp(
                            16.0,
                            math.max(16.0, canvasW - 16.0),
                          ),
                          top: (_textOverlays[i].normalizedY * canvasH).clamp(
                            16.0,
                            math.max(16.0, canvasH - 16.0),
                          ),
                          child: FractionalTranslation(
                            translation: const Offset(-0.5, -0.5),
                            child: GestureDetector(
                              onLongPress: () {
                                setState(() => _textOverlays.removeAt(i));
                                unawaited(_persistProject());
                              },
                              onPanUpdate: (d) {
                                final nx =
                                    (_textOverlays[i].normalizedX +
                                            d.delta.dx / math.max(1.0, canvasW))
                                        .clamp(0.08, 0.92);
                                final ny =
                                    (_textOverlays[i].normalizedY +
                                            d.delta.dy / math.max(1.0, canvasH))
                                        .clamp(0.08, 0.92);
                                setState(() {
                                  _textOverlays[i] = _textOverlays[i].copyWith(
                                    normalizedX: nx,
                                    normalizedY: ny,
                                  );
                                });
                              },
                              onPanEnd: (_) => unawaited(_persistProject()),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Color(
                                    _textOverlays[i].backgroundColorValue,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _textOverlays[i].text,
                                  style: TextStyle(
                                    color: Color(_textOverlays[i].colorValue),
                                    fontSize: _textOverlays[i].fontSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                  ],
                );
              },
            ),
          ),
          Container(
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
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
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
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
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
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ActionChip(
                          label: const Text('TL'),
                          onPressed: () => _updateOverlay(
                            _overlay.copyWith(
                              normalizedX: 0.03,
                              normalizedY: 0.03,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          label: const Text('TR'),
                          onPressed: () => _updateOverlay(
                            _overlay.copyWith(
                              normalizedX: maxCornerX - 0.03,
                              normalizedY: 0.03,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          label: const Text('BL'),
                          onPressed: () => _updateOverlay(
                            _overlay.copyWith(
                              normalizedX: 0.03,
                              normalizedY: 0.60,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          label: const Text('BR'),
                          onPressed: () => _updateOverlay(
                            _overlay.copyWith(
                              normalizedX: maxCornerX - 0.03,
                              normalizedY: 0.60,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ChoiceChip(
                          label: Text(_muteAudio ? 'Muted' : 'Mic On'),
                          selected: !_muteAudio,
                          onSelected: (_) => _toggleAudio(),
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          avatar: const Icon(Icons.title, size: 15),
                          label: const Text('Add Text'),
                          onPressed: _addTextOverlay,
                        ),
                        const SizedBox(width: 6),
                        for (final preset in const [
                          ('none', 'Natural'),
                          ('warm', 'Warm'),
                          ('cool', 'Cool'),
                          ('vivid', 'Vivid'),
                          ('mono', 'B&W'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(preset.$2),
                              selected: _filterPreset == preset.$1,
                              onSelected: (_) {
                                setState(() => _filterPreset = preset.$1);
                                unawaited(_persistProject());
                              },
                            ),
                          ),
                        if (widget.onRetakeReaction != null) ...[
                          const SizedBox(width: 6),
                          ActionChip(
                            label: const Text('Retake Reaction'),
                            onPressed: widget.onRetakeReaction,
                          ),
                        ],
                        if (widget.onReplaceBackground != null) ...[
                          const SizedBox(width: 6),
                          ActionChip(
                            label: const Text('Replace Photo'),
                            onPressed: widget.onReplaceBackground,
                          ),
                        ],
                      ],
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
