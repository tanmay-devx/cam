import 'dart:async';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../gallery/gallery_screen.dart';
import '../settings/device_capabilities_screen.dart';
import '../teleprompter/teleprompter_overlay.dart';
import '../teleprompter/teleprompter_scripts_screen.dart';
import 'freeze_frame_studio_screen.dart';
import 'sequential_studio_screen.dart';

enum _CaptureMode { photo, video }

class CameraStudioScreen extends StatefulWidget {
  const CameraStudioScreen({super.key, this._client});

  final CameraEngineClient? _client;

  @override
  State<CameraStudioScreen> createState() => _CameraStudioScreenState();
}

class _CameraStudioScreenState extends State<CameraStudioScreen>
    with WidgetsBindingObserver {
  static const String _previewViewType = 'com.creatorcamera/camera_preview';

  late final CameraEngineClient _client =
      widget._client ?? CameraEngineClient();

  DeviceCameraCapabilities? _capabilities;
  CameraDeviceInfo? _activeCamera;
  CameraOutputSize _selectedSize = const CameraOutputSize(
    width: 1920,
    height: 1080,
  );
  int _selectedFps = 30;
  _CaptureMode _mode = _CaptureMode.photo;

  bool _initializing = true;
  bool _permissionDenied = false;
  bool _flashEnabled = false;
  bool _isBusy = false;
  bool _isRecording = false;
  int _elapsedMs = 0;
  int _mediaCount = 0;
  String? _lastMediaPath;
  String? _errorMessage;
  Timer? _recordingTimer;
  TeleprompterScript? _activeScript;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordingTimer?.cancel();
    unawaited(_client.stopPreview());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid || _permissionDenied) return;
    if (state == AppLifecycleState.paused) {
      _stopTimer();
      unawaited(_client.stopPreview());
    } else if (state == AppLifecycleState.resumed && _activeCamera != null) {
      unawaited(_restartPreview());
    }
  }

  Future<void> _bootstrap() async {
    if (!mounted) return;
    setState(() {
      _initializing = true;
      _errorMessage = null;
      _permissionDenied = false;
    });

    if (!Platform.isAndroid) {
      setState(() {
        _initializing = false;
        _errorMessage = 'Live Camera2 preview is available on Android devices.';
      });
      return;
    }

    try {
      final permissions = await _client.requestPermissions();
      if (!permissions.cameraGranted) {
        setState(() {
          _initializing = false;
          _permissionDenied = true;
          _errorMessage = 'Camera permission is required to open the camera.';
        });
        return;
      }

      final caps = await _client.getCameraCapabilities();
      final defaultCamera = caps.cameras.firstWhere(
        (c) => c.lensFacing == CameraLensFacing.back,
        orElse: () => caps.cameras.first,
      );
      final defaultSize = _pickInitialSize(defaultCamera);

      _capabilities = caps;
      _activeCamera = defaultCamera;
      _selectedSize = defaultSize;
      _selectedFps = 30;

      await _client.initializeCamera(
        CameraConfig(
          cameraId: defaultCamera.cameraId,
          width: defaultSize.width,
          height: defaultSize.height,
          fps: _selectedFps,
        ),
      );
      await _client.startPreview();
      await _refreshMediaCount();

      if (!mounted) return;
      setState(() {
        _initializing = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _errorMessage = '$error';
      });
    }
  }

  Future<void> _restartPreview() async {
    final camera = _activeCamera;
    if (camera == null) return;
    try {
      await _client.initializeCamera(
        CameraConfig(
          cameraId: camera.cameraId,
          width: _selectedSize.width,
          height: _selectedSize.height,
          fps: _selectedFps,
        ),
      );
      await _client.startPreview();
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = '$error');
    }
  }

  Future<void> _refreshMediaCount() async {
    try {
      final items = await _client.listCapturedMedia();
      if (!mounted) return;
      setState(() {
        _mediaCount = items.length;
        _lastMediaPath = items.isNotEmpty ? items.first.path : null;
      });
    } catch (_) {
      // Non-fatal UI badge refresh.
    }
  }

  CameraOutputSize _pickInitialSize(CameraDeviceInfo camera) {
    final fullHd = camera.outputSizes.where(
      (s) => s.width == 1920 && s.height == 1080,
    );
    if (fullHd.isNotEmpty) return fullHd.first;
    final hd = camera.outputSizes.where(
      (s) => s.width <= 1920 && s.height <= 1080,
    );
    if (hd.isNotEmpty) return hd.first;
    return camera.outputSizes.isNotEmpty
        ? camera.outputSizes.first
        : const CameraOutputSize(width: 1280, height: 720);
  }

  Future<void> _switchCamera() async {
    final caps = _capabilities;
    final current = _activeCamera;
    if (caps == null || current == null || _isBusy) return;

    final nextFacing = current.lensFacing == CameraLensFacing.back
        ? CameraLensFacing.front
        : CameraLensFacing.back;
    final matches = caps.cameras.where((c) => c.lensFacing == nextFacing);
    if (matches.isEmpty) {
      _showSnack('No $nextFacing camera found on this device.');
      return;
    }

    final nextCamera = matches.first;
    setState(() => _isBusy = true);
    try {
      if (_isRecording) {
        await _stopRecordingInternal();
      }
      _flashEnabled = false;
      _activeCamera = nextCamera;
      _selectedSize = _pickInitialSize(nextCamera);
      await _client.switchCamera(nextCamera.cameraId);
      if (mounted) setState(() {});
    } catch (error) {
      _showSnack('Camera switch failed: $error');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _toggleFlash() async {
    final camera = _activeCamera;
    if (camera == null || !camera.hasFlash) {
      _showSnack('Flash is not available on this camera.');
      return;
    }
    final next = !_flashEnabled;
    try {
      await _client.setFlashEnabled(next);
      if (mounted) setState(() => _flashEnabled = next);
    } catch (error) {
      _showSnack('Flash toggle failed: $error');
    }
  }

  Future<void> _onShutterPressed() async {
    if (_isBusy) return;
    if (_mode == _CaptureMode.photo) {
      await _capturePhoto();
    } else if (_isRecording) {
      await _stopRecording();
    } else {
      await _startRecording();
    }
  }

  Future<void> _capturePhoto() async {
    setState(() => _isBusy = true);
    try {
      final path = await _client.capturePhoto();
      await _refreshMediaCount();
      _showSnack('Photo saved: ${path.split('/').last}');
    } catch (error) {
      _showSnack('Photo capture failed: $error');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _startRecording() async {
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
      _showSnack('Recording failed to start: $error');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _stopRecording() async {
    setState(() => _isBusy = true);
    try {
      await _stopRecordingInternal();
    } catch (error) {
      _showSnack('Recording stop failed: $error');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _stopRecordingInternal() async {
    _stopTimer();
    final path = await _client.stopRecording();
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _elapsedMs = 0;
    });
    await _refreshMediaCount();
    _showSnack('Video saved: ${path.split('/').last}');
  }

  void _startTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(milliseconds: 500), (
      _,
    ) async {
      try {
        final status = await _client.getRecordingStatus();
        if (!mounted) return;
        setState(() {
          _isRecording = status.isRecording;
          _elapsedMs = status.elapsedMs;
        });
      } catch (_) {
        // Ignore transient poll errors.
      }
    });
  }

  void _stopTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = null;
  }

  String _formatDuration(int ms) {
    final totalSeconds = ms ~/ 1000;
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _cycleResolution() {
    final camera = _activeCamera;
    if (camera == null || camera.outputSizes.isEmpty || _isRecording) return;
    final presets = camera.outputSizes
        .where((s) => s.width <= 1920 && s.height <= 1080)
        .take(3)
        .toList();
    if (presets.isEmpty) return;
    final idx = presets.indexWhere(
      (s) => s.width == _selectedSize.width && s.height == _selectedSize.height,
    );
    final next = presets[(idx + 1) % presets.length];
    setState(() => _selectedSize = next);
    unawaited(_restartPreview());
  }

  void _cycleFps() {
    if (_isRecording) return;
    const options = [24, 30];
    final idx = options.indexOf(_selectedFps);
    final next = options[(idx + 1) % options.length];
    setState(() => _selectedFps = next);
    unawaited(_restartPreview());
  }

  Future<void> _openTeleprompter() async {
    final selected = await Navigator.of(context).push<TeleprompterScript>(
      MaterialPageRoute<TeleprompterScript>(
        builder: (_) => const TeleprompterScriptsScreen(),
      ),
    );
    if (selected != null && mounted) {
      setState(() => _activeScript = selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (defaultTargetPlatform == TargetPlatform.android &&
              !_permissionDenied &&
              _errorMessage == null)
            const AndroidView(viewType: _previewViewType)
          else
            _buildFallbackSurface(),
          SafeArea(
            child: Column(
              children: [
                if (_activeScript != null) ...[
                  TeleprompterOverlay(
                    script: _activeScript!,
                    isRecording: _isRecording,
                    onClose: () => setState(() => _activeScript = null),
                    onEditScripts: () => unawaited(_openTeleprompter()),
                    onScriptUpdated: (updated) => _activeScript = updated,
                    onCountdownComplete: () {
                      if (!_isRecording) {
                        setState(() => _mode = _CaptureMode.video);
                        unawaited(_startRecording());
                      }
                    },
                  ),
                  const SizedBox(height: 6),
                ],
                _buildTopBar(),
                const Spacer(),
                if (_isRecording)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _RecordingPill(label: _formatDuration(_elapsedMs)),
                  ),
                _buildBottomControls(),
              ],
            ),
          ),
          if (_initializing)
            const ColoredBox(
              color: Colors.black54,
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }

  Widget _buildFallbackSurface() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _permissionDenied ? Icons.no_photography : Icons.videocam_off,
              color: Colors.white54,
              size: 56,
            ),
            const SizedBox(height: 12),
            Text(
              _errorMessage ?? 'Camera preview unavailable.',
              style: const TextStyle(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _bootstrap,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final resLabel = '${_selectedSize.height}p';
    final flashSupported = _activeCamera?.hasFlash ?? false;
    const compactBtnStyle = ButtonStyle(
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      ),
      minimumSize: WidgetStatePropertyAll(Size.zero),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(24),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Toggle flash',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _flashEnabled ? Icons.flash_on : Icons.flash_off,
                size: 20,
                color: flashSupported
                    ? (_flashEnabled ? Colors.amber : Colors.white)
                    : Colors.white30,
              ),
              onPressed: _toggleFlash,
            ),
            TextButton(
              style: compactBtnStyle,
              onPressed: _cycleResolution,
              child: Text(
                resLabel,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              style: compactBtnStyle,
              onPressed: _cycleFps,
              child: Text(
                '${_selectedFps}fps',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              style: compactBtnStyle,
              onPressed: () async {
                await _client.stopPreview();
                if (!mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SequentialStudioScreen(),
                  ),
                );
                if (mounted) await _restartPreview();
              },
              child: const Text(
                'SEQ',
                style: TextStyle(
                  color: Colors.amber,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            TextButton(
              style: compactBtnStyle,
              onPressed: () async {
                await _client.stopPreview();
                if (!mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const FreezeFrameStudioScreen(),
                  ),
                );
                if (mounted) await _restartPreview();
              },
              child: const Text(
                'FRZ',
                style: TextStyle(
                  color: Colors.lightBlueAccent,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Teleprompter',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.subtitles,
                size: 20,
                color: _activeScript != null ? Colors.amber : Colors.white,
              ),
              onPressed: _openTeleprompter,
            ),
            IconButton(
              tooltip: 'Device Capabilities',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.tune, size: 20, color: Colors.white),
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DeviceCapabilitiesScreen(),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomControls() {
    final isVideo = _mode == _CaptureMode.video;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.85)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _ModeChip(
                label: 'PHOTO',
                selected: _mode == _CaptureMode.photo,
                onTap: _isRecording
                    ? null
                    : () => setState(() => _mode = _CaptureMode.photo),
              ),
              const SizedBox(width: 24),
              _ModeChip(
                label: 'VIDEO',
                selected: _mode == _CaptureMode.video,
                onTap: _isRecording
                    ? null
                    : () => setState(() => _mode = _CaptureMode.video),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _GalleryShortcut(
                count: _mediaCount,
                lastPath: _lastMediaPath,
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const GalleryScreen(),
                    ),
                  );
                  await _refreshMediaCount();
                },
              ),
              _ShutterButton(
                isVideo: isVideo,
                isRecording: _isRecording,
                isBusy: _isBusy,
                onTap: _onShutterPressed,
              ),
              CircleAvatar(
                radius: 26,
                backgroundColor: Colors.white12,
                child: IconButton(
                  tooltip: 'Switch camera',
                  icon: const Icon(
                    Icons.cameraswitch,
                    color: Colors.white,
                    size: 26,
                  ),
                  onPressed: _isBusy ? null : _switchCamera,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.amber : Colors.white60,
          fontSize: 13,
          letterSpacing: 1.2,
          fontWeight: selected ? FontWeight.bold : FontWeight.w500,
        ),
      ),
    );
  }
}

class _ShutterButton extends StatelessWidget {
  const _ShutterButton({
    required this.isVideo,
    required this.isRecording,
    required this.isBusy,
    required this.onTap,
  });

  final bool isVideo;
  final bool isRecording;
  final bool isBusy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final innerColor = isVideo ? Colors.redAccent : Colors.white;
    return GestureDetector(
      onTap: isBusy ? null : onTap,
      child: Container(
        width: 78,
        height: 78,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
        ),
        padding: const EdgeInsets.all(5),
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: isRecording ? 30 : 60,
            height: isRecording ? 30 : 60,
            decoration: BoxDecoration(
              color: isBusy ? Colors.white38 : innerColor,
              borderRadius: BorderRadius.circular(isRecording ? 8 : 30),
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryShortcut extends StatelessWidget {
  const _GalleryShortcut({
    required this.count,
    required this.lastPath,
    required this.onTap,
  });

  final int count;
  final String? lastPath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final showPhoto =
        lastPath != null && lastPath!.toLowerCase().endsWith('.jpg');
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: Colors.white12,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white30),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (showPhoto)
              Image.file(File(lastPath!), fit: BoxFit.cover, cacheWidth: 160)
            else
              const Icon(Icons.photo_library, color: Colors.white70),
            if (count > 0)
              Positioned(
                right: 2,
                top: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecordingPill extends StatelessWidget {
  const _RecordingPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.fiber_manual_record, color: Colors.white, size: 12),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
