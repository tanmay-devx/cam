import 'dart:async';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../editor/dual_video_editor_screen.dart';

enum _SequentialStep { recordPrimary, recordSecondary, review }

/// Sequential dual-camera workflow for devices without concurrent front+rear support.
class SequentialStudioScreen extends StatefulWidget {
  const SequentialStudioScreen({super.key});

  @override
  State<SequentialStudioScreen> createState() => _SequentialStudioScreenState();
}

class _SequentialStudioScreenState extends State<SequentialStudioScreen>
    with WidgetsBindingObserver {
  static const String _previewViewType = 'com.creatorcamera/camera_preview';
  final CameraEngineClient _client = CameraEngineClient();

  DeviceCameraCapabilities? _caps;
  _SequentialStep _step = _SequentialStep.recordPrimary;

  String? _primaryPath;
  String? _secondaryPath;
  bool _isBusy = false;
  bool _isRecording = false;
  int _elapsedMs = 0;
  String? _error;
  Timer? _timer;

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
    unawaited(_client.stopPreview());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid) return;
    if (state == AppLifecycleState.paused) {
      _stopTimer();
      unawaited(_client.stopPreview());
    } else if (state == AppLifecycleState.resumed &&
        _step != _SequentialStep.review) {
      unawaited(_openCameraForStep(_step));
    }
  }

  Future<void> _initWorkflow() async {
    if (!Platform.isAndroid) {
      setState(() => _error = 'Sequential camera requires Android hardware.');
      return;
    }
    try {
      final perms = await _client.requestPermissions();
      if (!perms.cameraGranted) {
        setState(() => _error = 'Camera permission is required.');
        return;
      }
      _caps = await _client.getCameraCapabilities();
      await _openCameraForStep(_SequentialStep.recordPrimary);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _openCameraForStep(_SequentialStep step) async {
    final caps = _caps;
    if (caps == null) return;
    final desiredFacing = step == _SequentialStep.recordPrimary
        ? CameraLensFacing.back
        : CameraLensFacing.front;

    final camera = caps.cameras.firstWhere(
      (c) => c.lensFacing == desiredFacing,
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

  Future<void> _toggleRecord() async {
    if (_isBusy) return;
    if (_isRecording) {
      await _stopAndAdvance();
    } else {
      setState(() => _isBusy = true);
      try {
        await _client.startRecording();
        setState(() {
          _isRecording = true;
          _elapsedMs = 0;
        });
        _startTimer();
      } catch (error) {
        if (mounted) setState(() => _error = 'Record start failed: $error');
      } finally {
        if (mounted) setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _stopAndAdvance() async {
    _stopTimer();
    setState(() => _isBusy = true);
    try {
      final path = await _client.stopRecording();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _elapsedMs = 0;
      });
      await _client.stopPreview();

      if (_step == _SequentialStep.recordPrimary) {
        _primaryPath = path;
        if (_secondaryPath == null) {
          await _openCameraForStep(_SequentialStep.recordSecondary);
        } else {
          setState(() => _step = _SequentialStep.review);
        }
      } else {
        _secondaryPath = path;
        setState(() => _step = _SequentialStep.review);
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Record stop failed: $error');
    } finally {
      if (mounted) setState(() => _isBusy = false);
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
    if (_step == _SequentialStep.review) {
      return _buildReviewScreen();
    }

    final isRear = _step == _SequentialStep.recordPrimary;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (defaultTargetPlatform == TargetPlatform.android && _error == null)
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
                      const SizedBox(width: 8),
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
                            isRear ? '1/2 Rear Clip' : '2/2 Front Clip',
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
                    ],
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
                  child: GestureDetector(
                    onTap: _isBusy ? null : _toggleRecord,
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
                            color: _isBusy ? Colors.white38 : Colors.redAccent,
                            borderRadius: BorderRadius.circular(
                              _isRecording ? 8 : 30,
                            ),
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
    );
  }

  Widget _buildReviewScreen() {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Review Sequential Clips'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              color: const Color(0xFF1B1B20),
              child: ListTile(
                leading: const Icon(Icons.videocam, color: Colors.amber),
                title: const Text('Primary Clip (Rear)'),
                subtitle: Text(
                  _primaryPath?.split('/').last ?? 'Missing',
                  style: const TextStyle(color: Colors.white70),
                ),
                trailing: TextButton(
                  onPressed: () =>
                      _openCameraForStep(_SequentialStep.recordPrimary),
                  child: const Text('Retake'),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: const Color(0xFF1B1B20),
              child: ListTile(
                leading: const Icon(Icons.camera_front, color: Colors.amber),
                title: const Text('Secondary Clip (Front)'),
                subtitle: Text(
                  _secondaryPath?.split('/').last ?? 'Missing',
                  style: const TextStyle(color: Colors.white70),
                ),
                trailing: TextButton(
                  onPressed: () =>
                      _openCameraForStep(_SequentialStep.recordSecondary),
                  child: const Text('Retake'),
                ),
              ),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: (_primaryPath != null && _secondaryPath != null)
                  ? () {
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => DualVideoEditorScreen(
                            primaryVideoPath: _primaryPath!,
                            secondaryVideoPath: _secondaryPath!,
                          ),
                        ),
                      );
                    }
                  : null,
              icon: const Icon(Icons.picture_in_picture_alt),
              label: const Text('Open Dual Video Editor'),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
