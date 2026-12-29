import 'package:flutter/services.dart';

import 'camera_capabilities.dart';
import 'generated/camera_api.g.dart';

/// Exception thrown when native camera operations fail.
final class CameraCapabilityException implements Exception {
  const CameraCapabilityException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => code == null
      ? 'CameraCapabilityException: $message'
      : 'CameraCapabilityException($code): $message';
}

/// Typed Dart facade backed by the Pigeon-generated [CameraEngineHostApi].
class CameraEngineClient {
  CameraEngineClient({CameraEngineHostApi? api})
      : _api = api ?? CameraEngineHostApi();

  final CameraEngineHostApi _api;

  Future<DeviceCameraCapabilities> getCameraCapabilities() => _guard(() async =>
      mapWireDeviceCapabilities(await _api.getCameraCapabilities()));

  Future<ConcurrentCameraCapabilities> getConcurrentCameraCapabilities() =>
      _guard(
        () async => mapWireConcurrentCapabilities(
          await _api.getConcurrentCameraCapabilities(),
        ),
      );

  Future<DeviceCameraCapabilities> refreshCapabilities() => _guard(
      () async => mapWireDeviceCapabilities(await _api.refreshCapabilities()));

  Future<CameraPermissionStatus> requestPermissions() => _guard(() async {
        final wire = await _api.requestPermissions();
        return CameraPermissionStatus(
          cameraGranted: wire.cameraGranted,
          microphoneGranted: wire.microphoneGranted,
        );
      });

  Future<void> initializeCamera(CameraConfig config) => _guard(
        () => _api.initializeCamera(
          WireCameraConfig(
            cameraId: config.cameraId,
            width: config.width,
            height: config.height,
            fps: config.fps,
          ),
        ),
      );

  Future<void> startPreview() => _guard(_api.startPreview);

  Future<void> stopPreview() => _guard(_api.stopPreview);

  Future<void> switchCamera(String cameraId) =>
      _guard(() => _api.switchCamera(cameraId));

  Future<String> capturePhoto() => _guard(_api.capturePhoto);

  Future<String> startRecording() => _guard(_api.startRecording);

  Future<String> stopRecording() => _guard(_api.stopRecording);

  Future<void> setFlashEnabled(bool enabled) =>
      _guard(() => _api.setFlashEnabled(enabled));

  Future<RecordingStatus> getRecordingStatus() => _guard(() async {
        final wire = await _api.getRecordingStatus();
        return RecordingStatus(
          isRecording: wire.isRecording,
          elapsedMs: wire.elapsedMs,
          outputPath: wire.outputPath,
        );
      });

  Future<List<CapturedMediaItem>> listCapturedMedia() => _guard(() async {
        final items = await _api.listCapturedMedia();
        return items
            .map(
              (item) => CapturedMediaItem(
                path: item.path,
                type: item.type == WireMediaType.video
                    ? CapturedMediaType.video
                    : CapturedMediaType.photo,
                timestampMs: item.timestampMs,
                sizeBytes: item.sizeBytes,
              ),
            )
            .toList(growable: false);
      });

  Future<VideoMetadata> getVideoMetadata(String path) => _guard(() async {
        final wire = await _api.getVideoMetadata(path);
        return VideoMetadata(
          width: wire.width,
          height: wire.height,
          durationMs: wire.durationMs,
          hasAudio: wire.hasAudio,
          thumbnailPath: wire.thumbnailPath,
        );
      });

  Future<bool> deleteMedia(String path) => _guard(() => _api.deleteMedia(path));

  Future<void> shareMedia(String path) => _guard(() => _api.shareMedia(path));

  Future<String> exportPipVideo(PipExportRequest request) => _guard(
        () => _api.exportPipVideo(
          WirePipExportRequest(
            primaryPath: request.primaryPath,
            secondaryPath: request.secondaryPath,
            normalizedX: request.normalizedX,
            normalizedY: request.normalizedY,
            scale: request.scale,
            isCircle: request.isCircle,
            isSplitScreen: request.isSplitScreen,
            audioMix: switch (request.audioMix) {
              AudioMixMode.primaryOnly => WireAudioMixMode.primaryOnly,
              AudioMixMode.secondaryOnly => WireAudioMixMode.secondaryOnly,
              AudioMixMode.both => WireAudioMixMode.both,
            },
            outputWidth: request.outputWidth,
            outputHeight: request.outputHeight,
          ),
        ),
      );

  Future<ExportStatus> getExportStatus() => _guard(() async {
        final wire = await _api.getExportStatus();
        return ExportStatus(
          isExporting: wire.isExporting,
          progress: wire.progress,
          outputPath: wire.outputPath,
          error: wire.error,
        );
      });

  Future<void> cancelExport() => _guard(_api.cancelExport);

  Future<void> saveProjectJson(String projectId, String json) =>
      _guard(() => _api.saveProjectJson(projectId, json));

  Future<List<String>> loadAllProjectsJson() =>
      _guard(_api.loadAllProjectsJson);

  Future<bool> deleteProjectJson(String projectId) =>
      _guard(() => _api.deleteProjectJson(projectId));

  Future<String> exportFreezeFrameVideo(FreezeFrameExportRequest request) =>
      _guard(
        () => _api.exportFreezeFrameVideo(
          WireFreezeFrameExportRequest(
            backgroundPhotoPath: request.backgroundPhotoPath,
            reactionVideoPath: request.reactionVideoPath,
            normalizedX: request.normalizedX,
            normalizedY: request.normalizedY,
            scale: request.scale,
            isCircle: request.isCircle,
            muteReactionAudio: request.muteReactionAudio,
            outputWidth: request.outputWidth,
            outputHeight: request.outputHeight,
          ),
        ),
      );

  Future<void> saveScriptJson(String scriptId, String json) =>
      _guard(() => _api.saveScriptJson(scriptId, json));

  Future<List<String>> loadAllScriptsJson() => _guard(_api.loadAllScriptsJson);

  Future<bool> deleteScriptJson(String scriptId) =>
      _guard(() => _api.deleteScriptJson(scriptId));

  Future<CameraControlCapabilities> getCameraControlCapabilities() =>
      _guard(() async {
        final wire = await _api.getCameraControlCapabilities();
        return CameraControlCapabilities(
          minZoom: wire.minZoom,
          maxZoom: wire.maxZoom,
          usesZoomRatio: wire.usesZoomRatio,
          minExposureIndex: wire.minExposureIndex,
          maxExposureIndex: wire.maxExposureIndex,
          exposureStep: wire.exposureStep,
          supportsFocusMetering: wire.supportsFocusMetering,
          supportsExposureMetering: wire.supportsExposureMetering,
        );
      });

  Future<void> setZoom(double zoom) => _guard(() => _api.setZoom(zoom));

  Future<void> setExposureCompensation(int index) =>
      _guard(() => _api.setExposureCompensation(index));

  Future<void> focusAndMeter(double normalizedX, double normalizedY) =>
      _guard(() => _api.focusAndMeter(normalizedX, normalizedY));

  Future<int> getRecordingAmplitude() => _guard(_api.getRecordingAmplitude);

  Future<void> setVolumeShutterEnabled(bool enabled) =>
      _guard(() => _api.setVolumeShutterEnabled(enabled));

  Future<String> exportDualPhoto(DualPhotoExportRequest request) => _guard(
        () => _api.exportDualPhoto(
          WireDualPhotoExportRequest(
            rearPhotoPath: request.rearPhotoPath,
            frontPhotoPath: request.frontPhotoPath,
            isSplitScreen: request.isSplitScreen,
            isCircle: request.isCircle,
            normalizedX: request.normalizedX,
            normalizedY: request.normalizedY,
            scale: request.scale,
            outputWidth: request.outputWidth,
            outputHeight: request.outputHeight,
          ),
        ),
      );

  Future<String?> pickVideoFile() => _guard(_api.pickVideoFile);

  Future<String> concatVideoSegments(List<String> segmentPaths) =>
      _guard(() => _api.concatVideoSegments(segmentPaths));

  /// Registers a typed Pigeon listener for hardware volume shutter presses.
  void setVolumeShutterListener(void Function(String direction)? listener) {
    if (listener == null) {
      CameraHardwareEventsApi.setUp(null);
      return;
    }
    CameraHardwareEventsApi.setUp(_HardwareEventsAdapter(listener));
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException catch (error) {
      throw CameraCapabilityException(
        error.message ?? 'Native camera call failed.',
        code: error.code,
      );
    }
  }
}

final class _HardwareEventsAdapter implements CameraHardwareEventsApi {
  _HardwareEventsAdapter(this._onVolumeShutter);

  final void Function(String direction) _onVolumeShutter;

  @override
  void onVolumeShutterPressed(String direction) => _onVolumeShutter(direction);
}

/// Maps a Pigeon [WireDeviceCameraCapabilities] DTO into domain models.
DeviceCameraCapabilities mapWireDeviceCapabilities(
  WireDeviceCameraCapabilities wire,
) {
  return DeviceCameraCapabilities(
    backend: _mapBackend(wire.backend),
    hasFrontCamera: wire.hasFrontCamera,
    hasBackCamera: wire.hasBackCamera,
    hasExternalCamera: wire.hasExternalCamera,
    cameras: wire.cameras.map(_mapCameraDevice).toList(growable: false),
    concurrent: mapWireConcurrentCapabilities(wire.concurrent),
    supportsLiveCameraFlip: wire.supportsLiveCameraFlip,
    apiLevel: wire.apiLevel,
    deviceModel: wire.deviceModel,
  );
}

/// Maps a Pigeon [WireConcurrentCameraCapabilities] DTO into domain models.
ConcurrentCameraCapabilities mapWireConcurrentCapabilities(
  WireConcurrentCameraCapabilities wire,
) {
  return ConcurrentCameraCapabilities(
    isSupported: wire.isSupported,
    supportsTrueDualCamera: wire.supportsTrueDualCamera,
    concurrentGroups: wire.concurrentGroups
        .map(
          (group) => ConcurrentCameraGroup(
            cameraIds: List<String>.unmodifiable(group.cameraIds),
            includesFrontAndBack: group.includesFrontAndBack,
          ),
        )
        .toList(growable: false),
    reason: wire.reason,
  );
}

CameraDeviceInfo _mapCameraDevice(WireCameraDeviceInfo wire) {
  return CameraDeviceInfo(
    cameraId: wire.cameraId,
    lensFacing: _mapLensFacing(wire.lensFacing),
    sensorOrientation: wire.sensorOrientation,
    hardwareLevel: _mapHardwareLevel(wire.hardwareLevel),
    hasFlash: wire.hasFlash,
    outputSizes: wire.outputSizes
        .map((s) => CameraOutputSize(width: s.width, height: s.height))
        .toList(growable: false),
    fpsRanges: wire.fpsRanges
        .map((r) => CameraFpsRange(minFps: r.minFps, maxFps: r.maxFps))
        .toList(growable: false),
    capabilities: List<String>.unmodifiable(wire.capabilities),
  );
}

CameraBackend _mapBackend(WireCameraBackend backend) => switch (backend) {
      WireCameraBackend.camera2 => CameraBackend.camera2,
      WireCameraBackend.cameraX => CameraBackend.cameraX,
      WireCameraBackend.avFoundation => CameraBackend.avFoundation,
    };

CameraLensFacing _mapLensFacing(WireCameraLensFacing facing) =>
    switch (facing) {
      WireCameraLensFacing.front => CameraLensFacing.front,
      WireCameraLensFacing.back => CameraLensFacing.back,
      WireCameraLensFacing.external => CameraLensFacing.external,
      WireCameraLensFacing.unknown => CameraLensFacing.unknown,
    };

CameraHardwareLevel _mapHardwareLevel(WireHardwareLevel level) =>
    switch (level) {
      WireHardwareLevel.legacy => CameraHardwareLevel.legacy,
      WireHardwareLevel.limited => CameraHardwareLevel.limited,
      WireHardwareLevel.full => CameraHardwareLevel.full,
      WireHardwareLevel.level3 => CameraHardwareLevel.level3,
      WireHardwareLevel.external => CameraHardwareLevel.external,
      WireHardwareLevel.unknown => CameraHardwareLevel.unknown,
    };
