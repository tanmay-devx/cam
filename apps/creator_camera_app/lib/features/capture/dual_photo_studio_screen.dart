import 'dart:async';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../editor/dual_photo_editor_screen.dart';

enum _DualPhotoStep { captureRear, captureFront, edit }

/// BeReal-style Sequential Photo Capture workflow:
/// 1. Capture rear photo.
/// 2. Safely close rear Camera2 session.
/// 3. Capture front selfie.
/// 4. Open [DualPhotoEditorScreen] with PiP/Split-Screen export & independent retakes.
class DualPhotoStudioScreen extends StatefulWidget {
  const DualPhotoStudioScreen({super.key});

  @override
  State<DualPhotoStudioScreen> createState() => _DualPhotoStudioScreenState();
}

class _DualPhotoStudioScreenState extends State<DualPhotoStudioScreen>
    with WidgetsBindingObserver {
  static const String _previewViewType = 'com.creatorcamera/camera_preview';
  final CameraEngineClient _client = CameraEngineClient();

  DeviceCameraCapabilities? _caps;
  _DualPhotoStep _step = _DualPhotoStep.captureRear;
  String? _rearPath;
  String? _frontPath;
  bool _isBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initWorkflow());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_client.stopPreview());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid || _step == _DualPhotoStep.edit) return;
    if (state == AppLifecycleState.paused) {
      unawaited(_client.stopPreview());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_openCameraForStep(_step));
    }
  }

  Future<void> _initWorkflow() async {
    if (!Platform.isAndroid) {
      setState(() => _error = 'Dual photo capture requires Android hardware.');
      return;
    }
    try {
      final perms = await _client.requestPermissions();
      if (!perms.cameraGranted) {
        setState(() => _error = 'Camera permission is required.');
        return;
      }
      _caps = await _client.getCameraCapabilities();
      await _openCameraForStep(_DualPhotoStep.captureRear);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _openCameraForStep(_DualPhotoStep step) async {
    final caps = _caps;
    if (caps == null) return;
    final facing = step == _DualPhotoStep.captureRear
        ? CameraLensFacing.back
        : CameraLensFacing.front;
    final camera = caps.cameras.firstWhere(
      (c) => c.lensFacing == facing,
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

  Future<void> _capture() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final path = await _client.capturePhoto();
      await _client.stopPreview();
      if (!mounted) return;
      if (_step == _DualPhotoStep.captureRear) {
        _rearPath = path;
        if (_frontPath == null) {
          await _openCameraForStep(_DualPhotoStep.captureFront);
        } else {
          setState(() => _step = _DualPhotoStep.edit);
        }
      } else {
        _frontPath = path;
        setState(() => _step = _DualPhotoStep.edit);
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Photo capture failed: $error');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_step == _DualPhotoStep.edit &&
        _rearPath != null &&
        _frontPath != null) {
      return DualPhotoEditorScreen(
        rearPhotoPath: _rearPath!,
        frontPhotoPath: _frontPath!,
        onRetakeRear: () =>
            unawaited(_openCameraForStep(_DualPhotoStep.captureRear)),
        onRetakeFront: () =>
            unawaited(_openCameraForStep(_DualPhotoStep.captureFront)),
      );
    }

    final isRear = _step == _DualPhotoStep.captureRear;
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
                      const SizedBox(width: 6),
                      Container(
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
                          isRear ? '1/2 Rear Photo' : '2/2 Front Selfie',
                          style: const TextStyle(
                            color: Colors.amber,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 32),
                  child: GestureDetector(
                    onTap: _isBusy ? null : _capture,
                    child: Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                      ),
                      padding: const EdgeInsets.all(6),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: _isBusy ? Colors.white38 : Colors.white,
                          shape: BoxShape.circle,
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
}
