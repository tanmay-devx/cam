import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

/// Combined rear + front JPEG editor supporting PiP (circle/rect, draggable,
/// resizable, corner presets) and Split-Screen layouts.
class DualPhotoEditorScreen extends StatefulWidget {
  const DualPhotoEditorScreen({
    super.key,
    required this.rearPhotoPath,
    required this.frontPhotoPath,
    this.existingProject,
    this.onRetakeRear,
    this.onRetakeFront,
  });

  final String rearPhotoPath;
  final String frontPhotoPath;
  final MediaProject? existingProject;
  final VoidCallback? onRetakeRear;
  final VoidCallback? onRetakeFront;

  @override
  State<DualPhotoEditorScreen> createState() => _DualPhotoEditorScreenState();
}

class _DualPhotoEditorScreenState extends State<DualPhotoEditorScreen> {
  final CameraEngineClient _client = CameraEngineClient();
  Timer? _persistDebounce;

  late final String _projectId;
  late PipOverlaySettings _overlay;
  bool _isSplitScreen = false;
  bool _isSaving = false;
  String? _lastExportPath;

  @override
  void initState() {
    super.initState();
    _projectId = widget.existingProject?.id ??
        'dphoto_${DateTime.now().millisecondsSinceEpoch}';
    _overlay = widget.existingProject?.pipOverlay ??
        const PipOverlaySettings(
          normalizedX: 0.05,
          normalizedY: 0.05,
          scale: 0.32,
          shape: OverlayShape.rectangle,
        );
    _isSplitScreen =
        widget.existingProject?.title.contains('Split') ?? false;
    unawaited(_persistProject());
  }

  @override
  void dispose() {
    _persistDebounce?.cancel();
    super.dispose();
  }

  Future<void> _persistProject() async {
    final now = DateTime.now().toUtc();
    final project = MediaProject(
      id: _projectId,
      title: _isSplitScreen ? 'Dual Photo (Split)' : 'Dual Photo',
      createdAt: widget.existingProject?.createdAt ?? now,
      updatedAt: now,
      aspectRatio: ProjectAspectRatio.portrait4x5,
      captureMode: CaptureMode.freezeOverlay,
      pipOverlay: _overlay,
      exportSettings: const ExportSettings(
        width: 1080,
        height: 1440,
        fps: 30,
        videoBitrateBps: 0,
      ),
      tracks: [
        MediaTrack(
          id: 'rear_photo',
          role: TrackRole.freezeFrame,
          clips: [
            MediaClip(
              id: 'clip_rear',
              sourceUri: widget.rearPhotoPath,
              cameraFacing: CameraFacing.back,
              startMs: 0,
              endMs: 0,
              timelineOffsetMs: 0,
              durationMs: 0,
            ),
          ],
        ),
        MediaTrack(
          id: 'front_photo',
          role: TrackRole.overlay,
          clips: [
            MediaClip(
              id: 'clip_front',
              sourceUri: widget.frontPhotoPath,
              cameraFacing: CameraFacing.front,
              startMs: 0,
              endMs: 0,
              timelineOffsetMs: 0,
              durationMs: 0,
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

  void _schedulePersist() {
    _persistDebounce?.cancel();
    _persistDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_persistProject());
    });
  }

  void _updateOverlay(PipOverlaySettings next) {
    setState(() => _overlay = next);
    _schedulePersist();
  }

  Future<void> _saveCombinedPhoto() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await _persistProject();
      final path = await _client.exportDualPhoto(
        DualPhotoExportRequest(
          rearPhotoPath: widget.rearPhotoPath,
          frontPhotoPath: widget.frontPhotoPath,
          isSplitScreen: _isSplitScreen,
          isCircle: _overlay.shape == OverlayShape.circle,
          normalizedX: _overlay.normalizedX,
          normalizedY: _overlay.normalizedY,
          scale: _overlay.scale,
          outputWidth: 1080,
          outputHeight: 1440,
        ),
      );
      if (!mounted) return;
      setState(() => _lastExportPath = path);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Saved to Pictures/CreatorCamera/${path.split('/').last}',
            ),
          ),
        );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Export failed: $error')));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _shareExport() async {
    var path = _lastExportPath;
    if (path == null) {
      await _saveCombinedPhoto();
      path = _lastExportPath;
    }
    if (path == null) return;
    try {
      await _client.shareMedia(path);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Share failed: $error')));
    }
  }

  Widget _missingBox(String label) => ColoredBox(
        color: const Color(0xFF1B1B20),
        child: Center(
          child: Text(label, style: const TextStyle(color: Colors.white70)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isCircle = _overlay.shape == OverlayShape.circle;
    final maxCornerX = (1.0 - _overlay.scale).clamp(0.0, 0.95);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Dual Photo Editor'),
        actions: [
          IconButton(
            tooltip: 'Share combined photo',
            icon: const Icon(Icons.share),
            onPressed: _isSaving ? null : _shareExport,
          ),
          FilledButton.icon(
            onPressed: _isSaving ? null : _saveCombinedPhoto,
            icon: const Icon(Icons.save_alt, size: 18),
            label: Text(_isSaving ? 'Saving...' : 'Save'),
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
                        child: Image.file(
                          File(widget.rearPhotoPath),
                          width: double.infinity,
                          fit: BoxFit.cover,
                          cacheWidth: 1080,
                          errorBuilder: (_, _, _) =>
                              _missingBox('Rear photo missing.'),
                        ),
                      ),
                      const ColoredBox(
                        color: Colors.white,
                        child: SizedBox(height: 2, width: double.infinity),
                      ),
                      Expanded(
                        child: Image.file(
                          File(widget.frontPhotoPath),
                          width: double.infinity,
                          fit: BoxFit.cover,
                          cacheWidth: 1080,
                          errorBuilder: (_, _, _) =>
                              _missingBox('Front photo missing.'),
                        ),
                      ),
                    ],
                  );
                }

                final canvasW = constraints.maxWidth;
                final canvasH = constraints.maxHeight;
                final pipW = canvasW * _overlay.scale;
                final pipH = isCircle ? pipW : pipW * (4 / 3);
                final left = (_overlay.normalizedX * canvasW)
                    .clamp(0.0, canvasW - pipW);
                final top = (_overlay.normalizedY * canvasH)
                    .clamp(0.0, canvasH - pipH);

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.file(
                      File(widget.rearPhotoPath),
                      fit: BoxFit.cover,
                      cacheWidth: 1080,
                      errorBuilder: (_, _, _) =>
                          _missingBox('Rear photo missing.'),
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
                          final ny = ((top + details.delta.dy) / canvasH)
                              .clamp(0.0, (canvasH - pipH) / canvasH);
                          setState(() {
                            _overlay = _overlay.copyWith(
                              normalizedX: nx,
                              normalizedY: ny,
                            );
                          });
                        },
                        onPanEnd: (_) => _schedulePersist(),
                        child: Container(
                          decoration: BoxDecoration(
                            shape: isCircle
                                ? BoxShape.circle
                                : BoxShape.rectangle,
                            borderRadius: isCircle
                                ? null
                                : BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFFFB300),
                              width: 2.5,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.file(
                            File(widget.frontPhotoPath),
                            fit: BoxFit.cover,
                            cacheWidth: 720,
                            errorBuilder: (_, _, _) =>
                                _missingBox('Front missing'),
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
            color: const Color(0xFF16161C),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: false,
                            label: Text('PiP'),
                            icon: Icon(Icons.picture_in_picture_alt, size: 16),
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
                          _schedulePersist();
                        },
                      ),
                      const Spacer(),
                      if (!_isSplitScreen)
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
                          onSelectionChanged: (set) => _updateOverlay(
                            _overlay.copyWith(shape: set.first),
                          ),
                        ),
                    ],
                  ),
                  if (!_isSplitScreen)
                    Row(
                      children: [
                        const Text('Size', style: TextStyle(fontSize: 12)),
                        Expanded(
                          child: Slider(
                            value: _overlay.scale.clamp(0.18, 0.55),
                            min: 0.18,
                            max: 0.55,
                            onChanged: (v) =>
                                _updateOverlay(_overlay.copyWith(scale: v)),
                          ),
                        ),
                      ],
                    ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        if (!_isSplitScreen) ...[
                          ActionChip(
                            label: const Text('TL'),
                            onPressed: () => _updateOverlay(
                              _overlay.copyWith(
                                normalizedX: 0.04,
                                normalizedY: 0.04,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ActionChip(
                            label: const Text('TR'),
                            onPressed: () => _updateOverlay(
                              _overlay.copyWith(
                                normalizedX: maxCornerX - 0.04,
                                normalizedY: 0.04,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ActionChip(
                            label: const Text('BL'),
                            onPressed: () => _updateOverlay(
                              _overlay.copyWith(
                                normalizedX: 0.04,
                                normalizedY: 0.62,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ActionChip(
                            label: const Text('BR'),
                            onPressed: () => _updateOverlay(
                              _overlay.copyWith(
                                normalizedX: maxCornerX - 0.04,
                                normalizedY: 0.62,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        if (widget.onRetakeRear != null) ...[
                          ActionChip(
                            label: const Text('Retake Rear'),
                            onPressed: widget.onRetakeRear,
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (widget.onRetakeFront != null)
                          ActionChip(
                            label: const Text('Retake Front'),
                            onPressed: widget.onRetakeFront,
                          ),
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
