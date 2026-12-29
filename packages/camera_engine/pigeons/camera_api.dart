import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/generated/camera_api.g.dart',
    dartPackageName: 'camera_engine',
    kotlinOut:
        '../../apps/creator_camera_app/android/app/src/main/kotlin/com/creatorcamera/creator_camera_app/camera/CameraApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.creatorcamera.creator_camera_app.camera',
    ),
    swiftOut: '../../apps/creator_camera_app/ios/Runner/CameraApi.g.swift',
  ),
)
enum WireCameraBackend {
  camera2,
  cameraX,
  avFoundation,
}

enum WireCameraLensFacing {
  front,
  back,
  external,
  unknown,
}

enum WireHardwareLevel {
  legacy,
  limited,
  full,
  level3,
  external,
  unknown,
}

enum WireMediaType {
  photo,
  video,
}

class WireOutputSize {
  WireOutputSize({
    required this.width,
    required this.height,
  });

  int width;
  int height;
}

class WireFpsRange {
  WireFpsRange({
    required this.minFps,
    required this.maxFps,
  });

  int minFps;
  int maxFps;
}

class WireCameraDeviceInfo {
  WireCameraDeviceInfo({
    required this.cameraId,
    required this.lensFacing,
    required this.sensorOrientation,
    required this.hardwareLevel,
    required this.hasFlash,
    required this.outputSizes,
    required this.fpsRanges,
    required this.capabilities,
  });

  String cameraId;
  WireCameraLensFacing lensFacing;
  int sensorOrientation;
  WireHardwareLevel hardwareLevel;
  bool hasFlash;
  List<WireOutputSize> outputSizes;
  List<WireFpsRange> fpsRanges;
  List<String> capabilities;
}

class WireConcurrentCameraGroup {
  WireConcurrentCameraGroup({
    required this.cameraIds,
    required this.includesFrontAndBack,
  });

  List<String> cameraIds;
  bool includesFrontAndBack;
}

class WireConcurrentCameraCapabilities {
  WireConcurrentCameraCapabilities({
    required this.isSupported,
    required this.supportsTrueDualCamera,
    required this.concurrentGroups,
    this.reason,
  });

  bool isSupported;
  bool supportsTrueDualCamera;
  List<WireConcurrentCameraGroup> concurrentGroups;
  String? reason;
}

class WireDeviceCameraCapabilities {
  WireDeviceCameraCapabilities({
    required this.backend,
    required this.hasFrontCamera,
    required this.hasBackCamera,
    required this.hasExternalCamera,
    required this.cameras,
    required this.concurrent,
    required this.supportsLiveCameraFlip,
    required this.apiLevel,
    required this.deviceModel,
  });

  WireCameraBackend backend;
  bool hasFrontCamera;
  bool hasBackCamera;
  bool hasExternalCamera;
  List<WireCameraDeviceInfo> cameras;
  WireConcurrentCameraCapabilities concurrent;
  bool supportsLiveCameraFlip;
  int apiLevel;
  String deviceModel;
}

class WireCameraConfig {
  WireCameraConfig({
    required this.cameraId,
    required this.width,
    required this.height,
    required this.fps,
  });

  String cameraId;
  int width;
  int height;
  int fps;
}

class WirePermissionStatus {
  WirePermissionStatus({
    required this.cameraGranted,
    required this.microphoneGranted,
  });

  bool cameraGranted;
  bool microphoneGranted;
}

class WireRecordingStatus {
  WireRecordingStatus({
    required this.isRecording,
    required this.elapsedMs,
    this.outputPath,
  });

  bool isRecording;
  int elapsedMs;
  String? outputPath;
}

class WireCapturedMediaItem {
  WireCapturedMediaItem({
    required this.path,
    required this.type,
    required this.timestampMs,
    required this.sizeBytes,
  });

  String path;
  WireMediaType type;
  int timestampMs;
  int sizeBytes;
}

class WireVideoMetadata {
  WireVideoMetadata({
    required this.width,
    required this.height,
    required this.durationMs,
    required this.hasAudio,
    this.thumbnailPath,
  });

  int width;
  int height;
  int durationMs;
  bool hasAudio;
  String? thumbnailPath;
}

enum WireAudioMixMode {
  primaryOnly,
  secondaryOnly,
  both,
}

class WirePipExportRequest {
  WirePipExportRequest({
    required this.primaryPath,
    required this.secondaryPath,
    required this.normalizedX,
    required this.normalizedY,
    required this.scale,
    required this.isCircle,
    required this.isSplitScreen,
    required this.audioMix,
    required this.outputWidth,
    required this.outputHeight,
  });

  String primaryPath;
  String secondaryPath;
  double normalizedX;
  double normalizedY;
  double scale;
  bool isCircle;
  bool isSplitScreen;
  WireAudioMixMode audioMix;
  int outputWidth;
  int outputHeight;
}

class WireExportStatus {
  WireExportStatus({
    required this.isExporting,
    required this.progress,
    this.outputPath,
    this.error,
  });

  bool isExporting;
  double progress;
  String? outputPath;
  String? error;
}

class WireFreezeFrameExportRequest {
  WireFreezeFrameExportRequest({
    required this.backgroundPhotoPath,
    required this.reactionVideoPath,
    required this.normalizedX,
    required this.normalizedY,
    required this.scale,
    required this.isCircle,
    required this.muteReactionAudio,
    required this.outputWidth,
    required this.outputHeight,
  });

  String backgroundPhotoPath;
  String reactionVideoPath;
  double normalizedX;
  double normalizedY;
  double scale;
  bool isCircle;
  bool muteReactionAudio;
  int outputWidth;
  int outputHeight;
}

class WireCameraControlCapabilities {
  WireCameraControlCapabilities({
    required this.minZoom,
    required this.maxZoom,
    required this.usesZoomRatio,
    required this.minExposureIndex,
    required this.maxExposureIndex,
    required this.exposureStep,
    required this.supportsFocusMetering,
    required this.supportsExposureMetering,
  });

  double minZoom;
  double maxZoom;
  bool usesZoomRatio;
  int minExposureIndex;
  int maxExposureIndex;
  double exposureStep;
  bool supportsFocusMetering;
  bool supportsExposureMetering;
}

class WireDualPhotoExportRequest {
  WireDualPhotoExportRequest({
    required this.rearPhotoPath,
    required this.frontPhotoPath,
    required this.isSplitScreen,
    required this.isCircle,
    required this.normalizedX,
    required this.normalizedY,
    required this.scale,
    required this.outputWidth,
    required this.outputHeight,
  });

  String rearPhotoPath;
  String frontPhotoPath;
  bool isSplitScreen;
  bool isCircle;
  double normalizedX;
  double normalizedY;
  double scale;
  int outputWidth;
  int outputHeight;
}

@HostApi()
abstract class CameraEngineHostApi {
  /// Queries real hardware camera capabilities. Never returns fake support.
  WireDeviceCameraCapabilities getCameraCapabilities();

  /// Queries real concurrent camera support via CameraManager / AVFoundation.
  WireConcurrentCameraCapabilities getConcurrentCameraCapabilities();

  /// Clears any cached discovery report and re-queries the hardware.
  WireDeviceCameraCapabilities refreshCapabilities();

  /// Requests CAMERA and RECORD_AUDIO runtime permissions.
  @async
  WirePermissionStatus requestPermissions();

  /// Initializes the camera configuration and opens the selected camera.
  @async
  void initializeCamera(WireCameraConfig config);

  /// Starts or resumes the live preview capture session.
  @async
  void startPreview();

  /// Stops the preview capture session and releases camera hardware.
  void stopPreview();

  /// Switches to another physical camera ID while preserving lifecycle safety.
  @async
  void switchCamera(String cameraId);

  /// Captures a real JPEG photo via ImageReader and returns its saved path.
  @async
  String capturePhoto();

  /// Starts real MP4 video recording with microphone audio. Returns output path.
  @async
  String startRecording();

  /// Stops active video recording and returns the finalized MP4 path.
  @async
  String stopRecording();

  /// Toggles torch/flash for preview & video/photo capture.
  void setFlashEnabled(bool enabled);

  /// Returns current recording state and elapsed duration.
  WireRecordingStatus getRecordingStatus();

  /// Lists captured photos and videos stored in app media storage.
  List<WireCapturedMediaItem> listCapturedMedia();

  /// Reads real video metadata and generates a JPEG thumbnail.
  @async
  WireVideoMetadata getVideoMetadata(String path);

  /// Safely deletes a media file and any cached thumbnail.
  bool deleteMedia(String path);

  /// Opens the native Android share sheet for a photo or video.
  void shareMedia(String path);

  /// Starts Media3 Transformer PiP composition and MP4 export.
  @async
  String exportPipVideo(WirePipExportRequest request);

  /// Returns current export progress and output/error state.
  WireExportStatus getExportStatus();

  /// Cancels an active Media3 export job if running.
  void cancelExport();

  /// Persists a MediaProject JSON document offline.
  void saveProjectJson(String projectId, String json);

  /// Loads all saved MediaProject JSON documents from offline storage.
  List<String> loadAllProjectsJson();

  /// Deletes a saved MediaProject JSON document without touching shared media.
  bool deleteProjectJson(String projectId);

  /// Exports a freeze-frame JPEG background with a live reaction video overlay.
  @async
  String exportFreezeFrameVideo(WireFreezeFrameExportRequest request);

  /// Persists a Teleprompter script JSON document offline.
  void saveScriptJson(String scriptId, String json);

  /// Loads all saved Teleprompter script JSON documents.
  List<String> loadAllScriptsJson();

  /// Deletes a saved Teleprompter script JSON document.
  bool deleteScriptJson(String scriptId);

  /// Returns real zoom, exposure, and AF/AE metering ranges for the active camera.
  WireCameraControlCapabilities getCameraControlCapabilities();

  /// Applies zoom clamped to the active camera's supported range.
  void setZoom(double zoom);

  /// Applies AE exposure compensation index clamped to supported range.
  void setExposureCompensation(int index);

  /// Triggers tap-to-focus & AE metering at normalized preview coordinates (0..1).
  void focusAndMeter(double normalizedX, double normalizedY);

  /// Returns current MediaRecorder max amplitude while recording (0 otherwise).
  int getRecordingAmplitude();

  /// Enables/disables hardware volume-key shutter interception for the active camera screen.
  void setVolumeShutterEnabled(bool enabled);

  /// Composes rear + front JPEG photos into a PiP or Split-Screen JPEG and publishes to MediaStore.
  @async
  String exportDualPhoto(WireDualPhotoExportRequest request);

  /// Opens Android system picker to choose an existing video without copying it.
  @async
  String? pickVideoFile();

  /// Concatenates multiple recorded camera-flip segments into a single MP4 via Media3.
  @async
  String concatVideoSegments(List<String> segmentPaths);
}

@FlutterApi()
abstract class CameraHardwareEventsApi {
  /// Invoked when hardware volume up/down is pressed while shutter mode is enabled.
  void onVolumeShutterPressed(String direction);
}
