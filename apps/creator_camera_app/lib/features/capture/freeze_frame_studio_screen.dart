import 'dart:async';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../editor/freeze_frame_editor_screen.dart';

enum _FreezeStep { captureBackground, recordReaction, edit }

/// Freeze-frame + live reaction workflow:
/// 1. Capture background photo (rear by default; switchable).
/// 2. Close photo camera session cleanly.
/// 3. Show captured photo as background while recording live reaction video.
/// 4. Open [FreezeFrameEditorScreen] to position, resize, preview, and export MP4.
class FreezeFrameStudioScreen extends StatefulWidget {
  const FreezeFrameStudioScreen({super.key});

  @override
  State<FreezeFrameStudioScreen> createState() =>
      _FreezeFrameStudioScreenState();
}

class _FreezeFrameStudioScreenState extends State<FreezeFrameStudioScreen>
    with WidgetsBindingObserver {
  static const String _previewViewType = 'com.creatorcamera/camera_preview';
  final CameraEngineClient _client = CameraEngineClient();

  DeviceCameraCapabilities? _caps;
  _FreezeStep _step = _FreezeStep.captureBackground;
  bool _rearPhotoFirst = true;

  String? _backgroundPhotoPath;
  String? _reactionVideoPath;
  bool _isBusy = false;
  bool _isRecording = false;
  int _elapsedMs = 0;
  int _countdown = 0;
  String? _error;
  Timer? _timer;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initWorkflow());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _countdownTimer?.cancel();
    unawaited(_client.stopPreview());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid || _step == _FreezeStep.edit) return;
    if (state == AppLifecycleState.paused) {
      _stopTimer();
      unawaited(_client.stopPreview());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_openCameraForStep(_step));
    }
  }

  Future<void> _initWorkflow() async {
    if (!Platform.isAndroid) {
      setState(() => _error = 'Freeze-frame mode requires Android hardware.');
      return;
    }
    try {
      final perms = await _client.requestPermissions();
      if (!perms.cameraGranted) {
        setState(() => _error = 'Camera permission is required.');
        return;
      }
      _caps = await _client.getCameraCapabilities();
      await _openCameraForStep(_FreezeStep.captureBackground);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _openCameraForStep(_FreezeStep step) async {
    final caps = _caps;
    if (caps == null) return;
    final wantBack = step == _FreezeStep.captureBackground
        ? _rearPhotoFirst
        : !_rearPhotoFirst;
    final targetFacing = wantBack
        ? CameraLensFacing.back
        : CameraLensFacing.front;

    final camera = caps.cameras.firstWhere(
      (c) => c.lensFacing == targetFacing,
      orElse: () => caps.cameras.first,
    );
    final size = camera.outputSizes.firstWhere(
      (s) => s.width == 1920 && s.height == 1080,
      orElse: () => camera.outputSizes.firstWhere(
        (s) => s.width <= 1920 && s.height <= 1080,
        orElse: () => const CameraOutputSize(width: 1280, height: 720),
      ),
    );

    setState(() {
      _isBusy = true;
      _error = null;
      _step = step;
    });
    try {
      await _client.stopPreview();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await _client.initializeCamera(
        CameraConfig(
          cameraId: camera.cameraId,
          width: size.width,
          height: size.height,
          fps: 30,
        ),
      );
      await _client.startPreview();
    } catch (error) {
      if (mounted) setState(() => _error = 'Camera init failed: $error');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _captureBackground() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final path = await _client.capturePhoto();
      if (!mounted) return;
      _backgroundPhotoPath = path;
      await _client.stopPreview();
      if (_reactionVideoPath != null) {
        setState(() => _step = _FreezeStep.edit);
      } else {
        await _openCameraForStep(_FreezeStep.recordReaction);
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Photo capture failed: $error');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _pickExistingBackgroundPhoto() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final picked = await _client.pickImageFile();
      if (!mounted || picked == null || picked.isEmpty) return;
      _backgroundPhotoPath = picked;
      await _client.stopPreview();
      if (_reactionVideoPath != null) {
        setState(() => _step = _FreezeStep.edit);
      } else {
        await _openCameraForStep(_FreezeStep.recordReaction);
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Image import failed: $error');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _startReactionWithCountdown() {
    if (_isBusy || _isRecording || _countdown > 0) return;
    setState(() => _countdown = 3);
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_countdown <= 1) {
        timer.cancel();
        setState(() => _countdown = 0);
        unawaited(_toggleRecordReaction());
      } else {
        setState(() => _countdown -= 1);
      }
    });
  }

  Future<void> _toggleRecordReaction() async {
    if (_isBusy) return;
    if (_isRecording) {
      _stopTimer();
      setState(() => _isBusy = true);
      try {
        final path = await _client.stopRecording();
        await _client.stopPreview();
        if (!mounted) return;
        setState(() {
          _isRecording = false;
          _elapsedMs = 0;
          _reactionVideoPath = path;
          _step = _FreezeStep.edit;
        });
      } catch (error) {
        if (mounted) setState(() => _error = 'Reaction stop failed: $error');
      } finally {
        if (mounted) setState(() => _isBusy = false);
      }
    } else {
      setState(() => _isBusy = true);
      try {
        await _client.startRecording();
        if (!mounted) return;
        setState(() {
          _isRecording = true;
          _elapsedMs = 0;
        });
        _startTimer();
      } catch (error) {
        if (mounted) setState(() => _error = 'Reaction start failed: $error');
      } finally {
        if (mounted) setState(() => _isBusy = false);
      }
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      try {
        final status = await _client.getRecordingStatus();
        if (!mounted) return;
        setState(() => _elapsedMs = status.elapsedMs);
      } catch (_) {
        // Ignore transient poll errors.
      }
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  String _formatDuration(int ms) {
    final s = ms ~/ 1000;
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toString().padLeft(2, '0');
    return '$m:$rem';
  }

  @override
  Widget build(BuildContext context) {
    if (_step == _FreezeStep.edit &&
        _backgroundPhotoPath != null &&
        _reactionVideoPath != null) {
      return FreezeFrameEditorScreen(
        backgroundPhotoPath: _backgroundPhotoPath!,
        reactionVideoPath: _reactionVideoPath!,
        onRetakeReaction: () =>
            unawaited(_openCameraForStep(_FreezeStep.recordReaction)),
        onReplaceBackground: () =>
            unawaited(_openCameraForStep(_FreezeStep.captureBackground)),
      );
    }

    final isPhotoStep = _step == _FreezeStep.captureBackground;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (isPhotoStep) ...[
            if (defaultTargetPlatform == TargetPlatform.android &&
                _error == null)
              const AndroidView(viewType: _previewViewType)
            else
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error ?? 'Preview unavailable',
                        style: const TextStyle(color: Colors.white70),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () => unawaited(_openCameraForStep(_step)),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
          ] else ...[
            if (_backgroundPhotoPath != null &&
                File(_backgroundPhotoPath!).existsSync())
              Image.file(File(_backgroundPhotoPath!), fit: BoxFit.cover),
            if (defaultTargetPlatform == TargetPlatform.android &&
                _error == null)
              Positioned(
                right: 16,
                top: 96,
                width: 132,
                height: 176,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.amber, width: 2),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const AndroidView(viewType: _previewViewType),
                  ),
                ),
              ),
          ],
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Colors.amber.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                            isPhotoStep
                                ? '1/2 Background Photo'
                                : '2/2 Record Reaction',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.amber,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (isPhotoStep)
                        IconButton(
                          tooltip: 'Swap photo/reaction camera order',
                          icon: const Icon(
                            Icons.cameraswitch,
                            color: Colors.white,
                          ),
                          onPressed: _isBusy
                              ? null
                              : () {
                                  _rearPhotoFirst = !_rearPhotoFirst;
                                  unawaited(_openCameraForStep(_step));
                                },
                        ),
                      if (!isPhotoStep && _reactionVideoPath != null)
                        TextButton(
                          onPressed: () async {
                            await _client.stopPreview();
                            if (mounted) setState(() => _step = _FreezeStep.edit);
                          },
                          child: const Text(
                            'Keep Clip',
                            style: TextStyle(color: Colors.amber),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_countdown > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: CircleAvatar(
                      radius: 28,
                      backgroundColor: Colors.redAccent,
                      child: Text(
                        '$_countdown',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                if (_isRecording)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.red,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _formatDuration(_elapsedMs),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 32),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (isPhotoStep)
                        Padding(
                          padding: const EdgeInsets.only(right: 20),
                          child: IconButton.filledTonal(
                            tooltip: 'Pick photo from gallery',
                            onPressed: _isBusy ? null : _pickExistingBackgroundPhoto,
                            icon: const Icon(Icons.photo_library),
                          ),
                        )
                      else if (!_isRecording)
                        Padding(
                          padding: const EdgeInsets.only(right: 20),
                          child: IconButton.filledTonal(
                            tooltip: '3s Countdown & Record',
                            onPressed: _isBusy ? null : _startReactionWithCountdown,
                            icon: const Icon(Icons.timer_3),
                          ),
                        ),
                      GestureDetector(
                        onTap: _isBusy
                            ? null
                            : (isPhotoStep
                                  ? _captureBackground
                                  : _toggleRecordReaction),
                        child: Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 4),
                          ),
                          padding: const EdgeInsets.all(6),
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: _isRecording ? 30 : 60,
                              height: _isRecording ? 30 : 60,
                              decoration: BoxDecoration(
                                color: _isBusy
                                    ? Colors.white38
                                    : (isPhotoStep
                                          ? Colors.white
                                          : Colors.redAccent),
                                borderRadius: BorderRadius.circular(
                                  _isRecording ? 8 : 30,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
