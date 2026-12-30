import 'dart:async';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../../app/app_providers.dart';
import '../gallery/gallery_screen.dart';
import '../settings/device_capabilities_screen.dart';
import '../teleprompter/teleprompter_overlay.dart';
import '../teleprompter/teleprompter_scripts_screen.dart';
import 'camera_grid_overlay.dart';
import 'dual_photo_studio_screen.dart';
import 'focus_reticle.dart';
import 'freeze_frame_studio_screen.dart';
import 'pro_manual_drawer.dart';
import 'sequential_studio_screen.dart';

enum _CaptureMode { photo, video }

class CameraStudioScreen extends ConsumerStatefulWidget {
  const CameraStudioScreen({super.key, this.client});

  final CameraEngineClient? client;

  @override
  ConsumerState<CameraStudioScreen> createState() => _CameraStudioScreenState();
}

class _CameraStudioScreenState extends ConsumerState<CameraStudioScreen>
    with WidgetsBindingObserver {
  static const String _previewViewType = 'com.creatorcamera/camera_preview';

  late final CameraEngineClient _client =
      widget.client ?? ref.read(cameraEngineClientProvider);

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

  // Phase B1 pro controls.
  CameraControlCapabilities? _controlCaps;
  double _zoom = 1.0;
  double _pinchBaseZoom = 1.0;
  int _exposureIndex = 0;
  bool _showExposureSlider = false;
  bool _showGrid = false;
  bool _volumeShutterEnabled = true;
  Offset? _focusPoint;

  // Feature 3: continuous logical recording across front/rear camera flips.
  final List<String> _flipSegments = [];
  int _logicalElapsedOffsetMs = 0;
  bool _isFlippingDuringRecord = false;

  // Milestone E pro manual controls, lenses, and thermal monitoring.
  List<CameraLensOption> _lenses = const [];
  ManualCameraControlCapabilities? _manualCaps;
  bool _showProDrawer = false;
  double? _manualFocusDiopters;
  String _awbMode = 'auto';
  int? _manualIso;
  int? _manualExposureTimeNs;
  bool _videoStabilization = false;
  int _thermalStatus = 0;
  Timer? _thermalTimer;
  bool _isRouteCurrent = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _client.setVolumeShutterListener(_handleVolumeShutter);
    _startThermalMonitor();
    unawaited(_bootstrap());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isRouteCurrent = ModalRoute.of(context)?.isCurrent ?? true;
  }

  bool get _isTabActive => ref.read(activeTabIndexProvider) == 1;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordingTimer?.cancel();
    _thermalTimer?.cancel();
    _client.setVolumeShutterListener(null);
    unawaited(_client.setVolumeShutterEnabled(false));
    unawaited(_client.stopPreview());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid || _permissionDenied) return;
    if (state == AppLifecycleState.paused) {
      _stopTimer();
      unawaited(_client.setVolumeShutterEnabled(false));
      unawaited(_client.stopPreview());
    } else if (state == AppLifecycleState.resumed &&
        _activeCamera != null &&
        _isTabActive) {
      unawaited(_restartPreview());
      unawaited(_syncVolumeShutter());
    }
  }

  Future<void> _syncVolumeShutter() async {
    final routeIsCurrent = mounted && _isTabActive && _isRouteCurrent;
    await _client.setVolumeShutterEnabled(
      _volumeShutterEnabled && routeIsCurrent,
    );
  }

  void _handleVolumeShutter(String direction) {
    if (!mounted || !_volumeShutterEnabled || !_isRouteCurrent) return;
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
      return;
    }
    unawaited(_onShutterPressed());
  }

  Future<void> _loadControlCaps() async {
    try {
      final caps = await _client.getCameraControlCapabilities();
      final lenses = await _client.getAvailableLenses();
      final manualCaps = await _client.getManualControlCapabilities();
      final thermal = await _client.getThermalStatus();
      if (!mounted) return;
      setState(() {
        _controlCaps = caps;
        _lenses = lenses;
        _manualCaps = manualCaps;
        _thermalStatus = thermal;
        _manualFocusDiopters = null;
        _manualIso = null;
        _manualExposureTimeNs = null;
        if (!manualCaps.availableWhiteBalanceModes.contains(_awbMode)) {
          _awbMode = 'auto';
        }
        if (!manualCaps.supportsVideoStabilization) {
          _videoStabilization = false;
        }
        _zoom = _zoom.clamp(caps.minZoom, caps.maxZoom);
        _exposureIndex = _exposureIndex.clamp(
          caps.minExposureIndex,
          caps.maxExposureIndex,
        );
      });
    } catch (_) {
      // Optional pro controls; keep camera functional even if unavailable.
    }
  }

  void _startThermalMonitor() {
    _thermalTimer?.cancel();
    _thermalTimer = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (!mounted || !Platform.isAndroid || !_isTabActive) return;
      try {
        final status = await _client.getThermalStatus();
        if (mounted && status != _thermalStatus) {
          setState(() => _thermalStatus = status);
        }
      } catch (_) {}
    });
  }

  Future<void> _selectLens(CameraLensOption lens) async {
    if (_isRecording) {
      _showSnack('Stop recording or use Flip button to switch cameras.');
      return;
    }
    if (_isBusy || lens.cameraId == _activeCamera?.cameraId) {
      return;
    }
    final cams = _capabilities?.cameras ?? const <CameraDeviceInfo>[];
    final target = cams.where((c) => c.cameraId == lens.cameraId).firstOrNull;
    if (target == null) return;
    setState(() => _isBusy = true);
    try {
      _flashEnabled = false;
      _zoom = 1.0;
      _exposureIndex = 0;
      _activeCamera = target;
      _selectedSize = _pickInitialSize(target);
      await _client.switchCamera(target.cameraId);
      await _loadControlCaps();
    } catch (e) {
      _showSnack('Lens switch failed: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleDualModeTap() async {
    final dualSupported =
        _capabilities?.concurrent.supportsTrueDualCamera ?? false;
    if (dualSupported) {
      final groups = _capabilities?.concurrent.concurrentGroups ?? const [];
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('True Concurrent Dual Camera Ready'),
          content: Text(
            'Firmware reports ${groups.length} concurrent camera group(s) with '
            'simultaneous front + back support. Hardware ConcurrentCameraController '
            'is ready; tap below to use Sequential Studio anytime.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                await _openSequentialMode();
              },
              child: const Text('Sequential Studio'),
            ),
          ],
        ),
      );
      return;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _capabilities?.concurrent.reason ??
              'Device firmware does not support concurrent front+back cameras.',
        ),
        action: SnackBarAction(
          label: 'Sequential Mode',
          onPressed: () => unawaited(_openSequentialMode()),
        ),
      ),
    );
  }

  Future<void> _openSequentialMode() async {
    await _client.setVolumeShutterEnabled(false);
    await _client.stopPreview();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SequentialStudioScreen(),
      ),
    );
    if (mounted) {
      await _restartPreview();
      await _syncVolumeShutter();
    }
  }

  Future<void> _setZoom(double zoom) async {
    final caps = _controlCaps;
    if (caps == null) return;
    final clamped = zoom.clamp(caps.minZoom, caps.maxZoom);
    if ((clamped - _zoom).abs() < 0.01) return;
    setState(() => _zoom = clamped);
    try {
      await _client.setZoom(clamped);
    } catch (_) {
      // Ignore transient preview closing errors.
    }
  }

  Future<void> _setExposureIndex(int index) async {
    final caps = _controlCaps;
    if (caps == null || !caps.supportsExposureControl) return;
    final clamped = index.clamp(caps.minExposureIndex, caps.maxExposureIndex);
    final wasManual = _manualIso != null || _manualExposureTimeNs != null;
    setState(() {
      _exposureIndex = clamped;
      _manualIso = null;
      _manualExposureTimeNs = null;
    });
    try {
      if (wasManual) {
        await _client.setManualExposure(null, null);
      }
      await _client.setExposureCompensation(clamped);
    } catch (_) {
      // Ignore transient preview closing errors.
    }
  }

  Future<void> _onPreviewTapUp(
    TapUpDetails details,
    BoxConstraints constraints,
  ) async {
    final caps = _controlCaps;
    if (caps != null &&
        !caps.supportsFocusMetering &&
        !caps.supportsExposureMetering) {
      return;
    }
    final nx = (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0);
    final ny =
        (details.localPosition.dy / constraints.maxHeight).clamp(0.0, 1.0);
    final wasManualFocus = _manualFocusDiopters != null;
    setState(() {
      _focusPoint = details.localPosition;
      _manualFocusDiopters = null;
    });
    try {
      if (wasManualFocus) {
        await _client.setFocusDistance(null);
      }
      await _client.focusAndMeter(nx, ny);
    } catch (_) {
      // Safe ignore if camera is switching.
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
      final prefs = ref.read(cameraPreferencesProvider);
      final preferredSize = defaultCamera.outputSizes.firstWhere(
        (s) => s.height == prefs.preferredHeight && s.width <= 1920,
        orElse: () => _pickInitialSize(defaultCamera),
      );

      _capabilities = caps;
      _activeCamera = defaultCamera;
      _selectedSize = preferredSize;
      _selectedFps = prefs.preferredFps;

      await _client.initializeCamera(
        CameraConfig(
          cameraId: defaultCamera.cameraId,
          width: preferredSize.width,
          height: preferredSize.height,
          fps: _selectedFps,
        ),
      );
      await _client.startPreview();
      if (!mounted) return;
      setState(() {
        _initializing = false;
      });
      unawaited(_loadControlCaps());
      unawaited(_syncVolumeShutter());
      unawaited(_refreshMediaCount());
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
    final wasRecording = _isRecording;
    setState(() {
      _isBusy = true;
      _isFlippingDuringRecord = wasRecording;
    });
    try {
      if (wasRecording) {
        // Save current segment while keeping one continuous logical timer.
        _stopTimer();
        final segPath = await _client.stopRecording();
        _flipSegments.add(segPath);
        _logicalElapsedOffsetMs += _elapsedMs;
      }
      _flashEnabled = false;
      _zoom = 1.0;
      _exposureIndex = 0;
      _activeCamera = nextCamera;
      _selectedSize = _pickInitialSize(nextCamera);
      await _client.switchCamera(nextCamera.cameraId);
      await _loadControlCaps();

      if (wasRecording) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await _client.startRecording();
        _elapsedMs = 0;
        _isRecording = true;
        _startTimer();
      }
      if (mounted) setState(() {});
    } catch (error) {
      if (wasRecording && _flipSegments.isNotEmpty) {
        _isRecording = false;
        _showSnack(
          'Flip failed after saving ${_flipSegments.length} segment(s): $error',
        );
      } else {
        _showSnack('Camera switch failed: $error');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _isFlippingDuringRecord = false;
        });
      }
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
      _flipSegments.clear();
      _logicalElapsedOffsetMs = 0;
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
    final segments = [..._flipSegments, path];
    _flipSegments.clear();
    _logicalElapsedOffsetMs = 0;
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _elapsedMs = 0;
      _isFlippingDuringRecord = false;
    });

    if (segments.length >= 2) {
      _showSnack('Joining ${segments.length} camera segments...');
      try {
        final merged = await _client.concatVideoSegments(segments);
        await _refreshMediaCount();
        _showSnack('Flip video saved: ${merged.split('/').last}');
      } catch (error) {
        await _refreshMediaCount();
        _showSnack(
          'Join failed (all ${segments.length} clips kept): $error',
        );
      }
    } else {
      await _refreshMediaCount();
      _showSnack('Video saved: ${path.split('/').last}');
    }
  }

  void _startTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(milliseconds: 500), (
      _,
    ) async {
      if (_isFlippingDuringRecord) return;
      try {
        final status = await _client.getRecordingStatus();
        if (!mounted || _isFlippingDuringRecord) return;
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
    await _client.setVolumeShutterEnabled(false);
    if (!mounted) return;
    final selected = await Navigator.of(context).push<TeleprompterScript>(
      MaterialPageRoute<TeleprompterScript>(
        builder: (_) => const TeleprompterScriptsScreen(),
      ),
    );
    await _syncVolumeShutter();
    if (selected != null && mounted) {
      setState(() => _activeScript = selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(activeTabIndexProvider, (previous, next) {
      if (!Platform.isAndroid || _permissionDenied) return;
      if (previous == 1 && next != 1) {
        _stopTimer();
        unawaited(_client.setVolumeShutterEnabled(false));
        unawaited(_client.stopPreview());
      } else if (previous != 1 && next == 1 && _activeCamera != null) {
        unawaited(_restartPreview());
        unawaited(_syncVolumeShutter());
      }
    });

    final caps = _controlCaps;
    final showZoomPills = caps != null && caps.maxZoom >= 2.0;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (defaultTargetPlatform == TargetPlatform.android &&
              !_permissionDenied &&
              _errorMessage == null)
            LayoutBuilder(
              builder: (context, constraints) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => unawaited(_onPreviewTapUp(d, constraints)),
                onScaleStart: (_) => _pinchBaseZoom = _zoom,
                onScaleUpdate: (details) {
                  if (details.pointerCount >= 2 && caps != null) {
                    unawaited(_setZoom(_pinchBaseZoom * details.scale));
                  }
                },
                child: const AndroidView(viewType: _previewViewType),
              ),
            )
          else
            _buildFallbackSurface(),
          if (_showGrid && !_permissionDenied && _errorMessage == null)
            const CameraGridOverlay(),
          if (_focusPoint != null)
            FocusReticle(
              position: _focusPoint!,
              onFinished: () {
                if (mounted) setState(() => _focusPoint = null);
              },
            ),
          if (_showExposureSlider &&
              caps != null &&
              caps.supportsExposureControl)
            Positioned(
              right: 12,
              top: MediaQuery.of(context).size.height * 0.28,
              child: _ExposureControlBar(
                min: caps.minExposureIndex,
                max: caps.maxExposureIndex,
                value: _exposureIndex,
                step: caps.exposureStep,
                onChanged: (v) => unawaited(_setExposureIndex(v)),
                onReset: () => unawaited(_setExposureIndex(0)),
              ),
            ),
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
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ThermalWarningBanner(thermalStatus: _thermalStatus),
                          if (_showProDrawer && _manualCaps != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: ProManualControlsDrawer(
                                caps: _manualCaps!,
                                manualFocusDiopters: _manualFocusDiopters,
                                awbMode: _awbMode,
                                manualIso: _manualIso,
                                manualExposureTimeNs: _manualExposureTimeNs,
                                stabilizationEnabled: _videoStabilization,
                                onFocusChanged: (diopters) {
                                  setState(
                                    () => _manualFocusDiopters = diopters,
                                  );
                                  unawaited(_client.setFocusDistance(diopters));
                                },
                                onAwbChanged: (mode) {
                                  setState(() => _awbMode = mode);
                                  unawaited(_client.setWhiteBalanceMode(mode));
                                },
                                onManualExposureChanged: (iso, expNs) {
                                  setState(() {
                                    _manualIso = iso;
                                    _manualExposureTimeNs = expNs;
                                  });
                                  unawaited(
                                    _client.setManualExposure(iso, expNs),
                                  );
                                },
                                onStabilizationChanged: (enabled) {
                                  setState(
                                    () => _videoStabilization = enabled,
                                  );
                                  unawaited(
                                    _client.setVideoStabilizationEnabled(
                                      enabled,
                                    ),
                                  );
                                },
                                onResetAll: () {
                                  setState(() {
                                    _manualFocusDiopters = null;
                                    _awbMode = 'auto';
                                    _manualIso = null;
                                    _manualExposureTimeNs = null;
                                  });
                                  unawaited(_client.setFocusDistance(null));
                                  unawaited(_client.setWhiteBalanceMode('auto'));
                                  unawaited(
                                    _client.setManualExposure(null, null),
                                  );
                                },
                              ),
                            ),
                          if (_lenses.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: LensSelectorBar(
                                lenses: _lenses,
                                activeCameraId: _activeCamera?.cameraId,
                                supportsConcurrentDual:
                                    _capabilities
                                        ?.concurrent
                                        .supportsTrueDualCamera ??
                                    false,
                                showPro: _showProDrawer,
                                onTogglePro: () => setState(
                                  () => _showProDrawer = !_showProDrawer,
                                ),
                                onSelectLens: (lens) =>
                                    unawaited(_selectLens(lens)),
                                onDualTap: () =>
                                    unawaited(_handleDualModeTap()),
                              ),
                            ),
                          if (showZoomPills)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _ZoomPills(
                                zoom: _zoom,
                                maxZoom: caps.maxZoom,
                                onSelect: (z) => unawaited(_setZoom(z)),
                              ),
                            ),
                          if (_isRecording)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _RecordingPill(
                                label: _isFlippingDuringRecord
                                    ? 'Flipping...'
                                    : _formatDuration(
                                        _logicalElapsedOffsetMs + _elapsedMs,
                                      ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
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
                await _client.setVolumeShutterEnabled(false);
                await _client.stopPreview();
                if (!mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SequentialStudioScreen(),
                  ),
                );
                if (mounted) {
                  await _restartPreview();
                  await _syncVolumeShutter();
                }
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
                await _client.setVolumeShutterEnabled(false);
                await _client.stopPreview();
                if (!mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const FreezeFrameStudioScreen(),
                  ),
                );
                if (mounted) {
                  await _restartPreview();
                  await _syncVolumeShutter();
                }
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
            TextButton(
              style: compactBtnStyle,
              onPressed: () async {
                await _client.setVolumeShutterEnabled(false);
                await _client.stopPreview();
                if (!mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DualPhotoStudioScreen(),
                  ),
                );
                if (mounted) {
                  await _restartPreview();
                  await _syncVolumeShutter();
                }
              },
              child: const Text(
                'PIC',
                style: TextStyle(
                  color: Colors.greenAccent,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Rule-of-thirds grid',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.grid_3x3,
                size: 20,
                color: _showGrid ? Colors.amber : Colors.white,
              ),
              onPressed: () => setState(() => _showGrid = !_showGrid),
            ),
            IconButton(
              tooltip: 'Exposure (EV)',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.exposure,
                size: 20,
                color: (_showExposureSlider || _exposureIndex != 0)
                    ? Colors.amber
                    : Colors.white,
              ),
              onPressed: () => setState(
                () => _showExposureSlider = !_showExposureSlider,
              ),
            ),
            TextButton(
              style: compactBtnStyle,
              onPressed: () => setState(() => _showProDrawer = !_showProDrawer),
              child: Text(
                'PRO',
                style: TextStyle(
                  color: _showProDrawer ||
                          _manualFocusDiopters != null ||
                          _manualIso != null ||
                          _awbMode != 'auto'
                      ? Colors.amber
                      : Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Volume-button shutter',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _volumeShutterEnabled ? Icons.volume_up : Icons.volume_off,
                size: 20,
                color: _volumeShutterEnabled ? Colors.amber : Colors.white54,
              ),
              onPressed: () {
                setState(
                  () => _volumeShutterEnabled = !_volumeShutterEnabled,
                );
                unawaited(_syncVolumeShutter());
              },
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
                await _client.setVolumeShutterEnabled(false);
                if (!mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DeviceCapabilitiesScreen(),
                  ),
                );
                await _syncVolumeShutter();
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
                  await _client.setVolumeShutterEnabled(false);
                  if (!mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const GalleryScreen(),
                    ),
                  );
                  await _refreshMediaCount();
                  await _syncVolumeShutter();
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

class _ZoomPills extends StatelessWidget {
  const _ZoomPills({
    required this.zoom,
    required this.maxZoom,
    required this.onSelect,
  });

  final double zoom;
  final double maxZoom;
  final ValueChanged<double> onSelect;

  @override
  Widget build(BuildContext context) {
    final isTwoX = zoom >= 1.8;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _pill('1×', !isTwoX, () => onSelect(1.0)),
          if (maxZoom >= 2.0) ...[
            const SizedBox(width: 6),
            _pill('2×', isTwoX, () => onSelect(2.0)),
          ],
          const SizedBox(width: 8),
          Text(
            '${zoom.toStringAsFixed(1)}×',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFB300) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class _ExposureControlBar extends StatelessWidget {
  const _ExposureControlBar({
    required this.min,
    required this.max,
    required this.value,
    required this.step,
    required this.onChanged,
    required this.onReset,
  });

  final int min;
  final int max;
  final int value;
  final double step;
  final ValueChanged<int> onChanged;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final ev = value * step;
    final evLabel = '${ev >= 0 ? '+' : ''}${ev.toStringAsFixed(1)}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: onReset,
            child: Text(
              evLabel,
              style: const TextStyle(
                color: Color(0xFFFFB300),
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          SizedBox(
            height: 150,
            child: RotatedBox(
              quarterTurns: 3,
              child: Slider(
                value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
                min: min.toDouble(),
                max: max.toDouble(),
                divisions: (max - min).clamp(1, 60),
                onChanged: (v) => onChanged(v.round()),
              ),
            ),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: 'Reset EV',
            icon: const Icon(Icons.replay, color: Colors.white70, size: 15),
            onPressed: onReset,
          ),
        ],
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
