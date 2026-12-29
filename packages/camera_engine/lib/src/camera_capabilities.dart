/// Native camera backend reported by the platform layer.
enum CameraBackend {
  camera2,
  cameraX,
  avFoundation,
}

/// Physical lens facing direction reported by Camera2 / AVFoundation.
enum CameraLensFacing {
  front,
  back,
  external,
  unknown,
}

/// Android Camera2 hardware support level.
enum CameraHardwareLevel {
  legacy,
  limited,
  full,
  level3,
  external,
  unknown,
}

/// Supported pixel dimensions for a camera output stream.
final class CameraOutputSize {
  const CameraOutputSize({
    required this.width,
    required this.height,
  });

  final int width;
  final int height;

  String get label => '${width}x$height';

  factory CameraOutputSize.fromMap(Map<Object?, Object?> map) =>
      CameraOutputSize(
        width: (map['width'] as num?)?.toInt() ?? 0,
        height: (map['height'] as num?)?.toInt() ?? 0,
      );
}

/// Supported AE target FPS range for a camera device.
final class CameraFpsRange {
  const CameraFpsRange({
    required this.minFps,
    required this.maxFps,
  });

  final int minFps;
  final int maxFps;

  String get label =>
      minFps == maxFps ? '${maxFps}fps' : '$minFps-${maxFps}fps';

  factory CameraFpsRange.fromMap(Map<Object?, Object?> map) => CameraFpsRange(
        minFps: (map['minFps'] as num?)?.toInt() ?? 0,
        maxFps: (map['maxFps'] as num?)?.toInt() ?? 0,
      );
}

/// Detailed hardware metadata for a single physical camera ID.
final class CameraDeviceInfo {
  const CameraDeviceInfo({
    required this.cameraId,
    required this.lensFacing,
    required this.sensorOrientation,
    required this.hardwareLevel,
    required this.hasFlash,
    required this.outputSizes,
    required this.fpsRanges,
    required this.capabilities,
  });

  final String cameraId;
  final CameraLensFacing lensFacing;
  final int sensorOrientation;
  final CameraHardwareLevel hardwareLevel;
  final bool hasFlash;
  final List<CameraOutputSize> outputSizes;
  final List<CameraFpsRange> fpsRanges;
  final List<String> capabilities;

  factory CameraDeviceInfo.fromMap(Map<Object?, Object?> map) {
    final rawSizes = (map['outputSizes'] as List<Object?>?) ?? const [];
    final rawFps = (map['fpsRanges'] as List<Object?>?) ?? const [];
    final rawCaps = (map['capabilities'] as List<Object?>?) ?? const [];

    return CameraDeviceInfo(
      cameraId: map['cameraId'] as String? ?? 'unknown',
      lensFacing: _parseEnum(
        CameraLensFacing.values,
        map['lensFacing'] as String?,
        CameraLensFacing.unknown,
      ),
      sensorOrientation: (map['sensorOrientation'] as num?)?.toInt() ?? 0,
      hardwareLevel: _parseEnum(
        CameraHardwareLevel.values,
        map['hardwareLevel'] as String?,
        CameraHardwareLevel.unknown,
      ),
      hasFlash: map['hasFlash'] as bool? ?? false,
      outputSizes: rawSizes
          .whereType<Map<Object?, Object?>>()
          .map(CameraOutputSize.fromMap)
          .toList(growable: false),
      fpsRanges: rawFps
          .whereType<Map<Object?, Object?>>()
          .map(CameraFpsRange.fromMap)
          .toList(growable: false),
      capabilities: rawCaps.whereType<String>().toList(growable: false),
    );
  }
}

/// A set of camera IDs that the OS reports can stream simultaneously.
final class ConcurrentCameraGroup {
  const ConcurrentCameraGroup({
    required this.cameraIds,
    required this.includesFrontAndBack,
  });

  final List<String> cameraIds;
  final bool includesFrontAndBack;

  factory ConcurrentCameraGroup.fromMap(Map<Object?, Object?> map) {
    final ids = (map['cameraIds'] as List<Object?>?)
            ?.whereType<String>()
            .toList(growable: false) ??
        const <String>[];
    return ConcurrentCameraGroup(
      cameraIds: ids,
      includesFrontAndBack: map['includesFrontAndBack'] as bool? ?? false,
    );
  }
}

/// Concurrent / dual-camera capability report.
final class ConcurrentCameraCapabilities {
  const ConcurrentCameraCapabilities({
    required this.isSupported,
    required this.supportsTrueDualCamera,
    required this.concurrentGroups,
    this.reason,
  });

  final bool isSupported;
  final bool supportsTrueDualCamera;
  final List<ConcurrentCameraGroup> concurrentGroups;
  final String? reason;

  factory ConcurrentCameraCapabilities.fromMap(Map<Object?, Object?> map) {
    final rawGroups = (map['concurrentGroups'] as List<Object?>?) ?? const [];
    return ConcurrentCameraCapabilities(
      isSupported: map['isSupported'] as bool? ?? false,
      supportsTrueDualCamera: map['supportsTrueDualCamera'] as bool? ?? false,
      concurrentGroups: rawGroups
          .whereType<Map<Object?, Object?>>()
          .map(ConcurrentCameraGroup.fromMap)
          .toList(growable: false),
      reason: map['reason'] as String?,
    );
  }
}

/// Complete real-device capability report returned from native code.
final class DeviceCameraCapabilities {
  const DeviceCameraCapabilities({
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

  final CameraBackend backend;
  final bool hasFrontCamera;
  final bool hasBackCamera;
  final bool hasExternalCamera;
  final List<CameraDeviceInfo> cameras;
  final ConcurrentCameraCapabilities concurrent;
  final bool supportsLiveCameraFlip;
  final int apiLevel;
  final String deviceModel;

  bool get supportsConcurrentDualCamera => concurrent.supportsTrueDualCamera;

  factory DeviceCameraCapabilities.fromMap(Map<Object?, Object?> map) {
    final rawCameras = (map['cameras'] as List<Object?>?) ?? const [];
    final rawConcurrent = map['concurrent'] as Map<Object?, Object?>?;

    return DeviceCameraCapabilities(
      backend: _parseEnum(
        CameraBackend.values,
        map['backend'] as String?,
        CameraBackend.camera2,
      ),
      hasFrontCamera: map['hasFrontCamera'] as bool? ?? false,
      hasBackCamera: map['hasBackCamera'] as bool? ?? false,
      hasExternalCamera: map['hasExternalCamera'] as bool? ?? false,
      cameras: rawCameras
          .whereType<Map<Object?, Object?>>()
          .map(CameraDeviceInfo.fromMap)
          .toList(growable: false),
      concurrent: rawConcurrent != null
          ? ConcurrentCameraCapabilities.fromMap(rawConcurrent)
          : const ConcurrentCameraCapabilities(
              isSupported: false,
              supportsTrueDualCamera: false,
              concurrentGroups: [],
              reason: 'Concurrent camera data not returned by platform.',
            ),
      supportsLiveCameraFlip: map['supportsLiveCameraFlip'] as bool? ?? false,
      apiLevel: (map['apiLevel'] as num?)?.toInt() ?? 0,
      deviceModel: map['deviceModel'] as String? ?? 'Unknown device',
    );
  }
}

T _parseEnum<T extends Enum>(List<T> values, String? name, T fallback) {
  if (name == null) return fallback;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return fallback;
}

/// Type of captured media file saved by the camera engine.
enum CapturedMediaType {
  photo,
  video,
}

/// Runtime camera and microphone permission status.
final class CameraPermissionStatus {
  const CameraPermissionStatus({
    required this.cameraGranted,
    required this.microphoneGranted,
  });

  final bool cameraGranted;
  final bool microphoneGranted;
}

/// Configuration passed when initializing a Camera2 preview session.
final class CameraConfig {
  const CameraConfig({
    required this.cameraId,
    required this.width,
    required this.height,
    required this.fps,
  });

  final String cameraId;
  final int width;
  final int height;
  final int fps;
}

/// Live recording status snapshot returned by the native engine.
final class RecordingStatus {
  const RecordingStatus({
    required this.isRecording,
    required this.elapsedMs,
    this.outputPath,
  });

  final bool isRecording;
  final int elapsedMs;
  final String? outputPath;
}

/// A real captured photo or video stored in app media storage.
final class CapturedMediaItem {
  const CapturedMediaItem({
    required this.path,
    required this.type,
    required this.timestampMs,
    required this.sizeBytes,
  });

  final String path;
  final CapturedMediaType type;
  final int timestampMs;
  final int sizeBytes;
}

/// Real video file metadata and optional cached JPEG thumbnail path.
final class VideoMetadata {
  const VideoMetadata({
    required this.width,
    required this.height,
    required this.durationMs,
    required this.hasAudio,
    this.thumbnailPath,
  });

  final int width;
  final int height;
  final int durationMs;
  final bool hasAudio;
  final String? thumbnailPath;
}

/// Audio source mix mode for PiP export.
enum AudioMixMode {
  primaryOnly,
  secondaryOnly,
  both,
}

/// Request payload for Media3 Transformer PiP composition and export.
final class PipExportRequest {
  const PipExportRequest({
    required this.primaryPath,
    required this.secondaryPath,
    required this.normalizedX,
    required this.normalizedY,
    required this.scale,
    required this.isCircle,
    required this.audioMix,
    required this.outputWidth,
    required this.outputHeight,
    this.isSplitScreen = false,
  });

  final String primaryPath;
  final String secondaryPath;
  final double normalizedX;
  final double normalizedY;
  final double scale;
  final bool isCircle;
  final bool isSplitScreen;
  final AudioMixMode audioMix;
  final int outputWidth;
  final int outputHeight;
}

/// Export progress and status snapshot from Media3 Transformer.
final class ExportStatus {
  const ExportStatus({
    required this.isExporting,
    required this.progress,
    this.outputPath,
    this.error,
  });

  final bool isExporting;
  final double progress;
  final String? outputPath;
  final String? error;
}

/// Request payload for freeze-frame JPEG + live reaction video export.
final class FreezeFrameExportRequest {
  const FreezeFrameExportRequest({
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

  final String backgroundPhotoPath;
  final String reactionVideoPath;
  final double normalizedX;
  final double normalizedY;
  final double scale;
  final bool isCircle;
  final bool muteReactionAudio;
  final int outputWidth;
  final int outputHeight;
}

/// Real hardware zoom, exposure, and AF/AE metering limits for the active camera.
final class CameraControlCapabilities {
  const CameraControlCapabilities({
    required this.minZoom,
    required this.maxZoom,
    required this.usesZoomRatio,
    required this.minExposureIndex,
    required this.maxExposureIndex,
    required this.exposureStep,
    required this.supportsFocusMetering,
    required this.supportsExposureMetering,
  });

  final double minZoom;
  final double maxZoom;
  final bool usesZoomRatio;
  final int minExposureIndex;
  final int maxExposureIndex;
  final double exposureStep;
  final bool supportsFocusMetering;
  final bool supportsExposureMetering;

  bool get supportsExposureControl =>
      maxExposureIndex > minExposureIndex && exposureStep > 0;
}

/// Request payload for composing a BeReal-style rear + front dual photo JPEG.
final class DualPhotoExportRequest {
  const DualPhotoExportRequest({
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

  final String rearPhotoPath;
  final String frontPhotoPath;
  final bool isSplitScreen;
  final bool isCircle;
  final double normalizedX;
  final double normalizedY;
  final double scale;
  final int outputWidth;
  final int outputHeight;
}
