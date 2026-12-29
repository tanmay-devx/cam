import 'package:camera_engine/camera_engine.dart';
import 'package:camera_engine/src/generated/camera_api.g.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DeviceCameraCapabilities parses real native capability map', () {
    final map = <Object?, Object?>{
      'backend': 'camera2',
      'hasFrontCamera': true,
      'hasBackCamera': true,
      'hasExternalCamera': false,
      'supportsLiveCameraFlip': true,
      'apiLevel': 34,
      'deviceModel': 'OPPO Test',
      'cameras': <Object?>[
        <Object?, Object?>{
          'cameraId': '0',
          'lensFacing': 'back',
          'sensorOrientation': 90,
          'hardwareLevel': 'full',
          'hasFlash': true,
          'outputSizes': <Object?>[
            <Object?, Object?>{'width': 1920, 'height': 1080},
            <Object?, Object?>{'width': 3840, 'height': 2160},
          ],
          'fpsRanges': <Object?>[
            <Object?, Object?>{'minFps': 30, 'maxFps': 30},
            <Object?, Object?>{'minFps': 15, 'maxFps': 60},
          ],
          'capabilities': <Object?>['BACKWARD_COMPATIBLE', 'RAW'],
        },
      ],
      'concurrent': <Object?, Object?>{
        'isSupported': true,
        'supportsTrueDualCamera': true,
        'concurrentGroups': <Object?>[
          <Object?, Object?>{
            'cameraIds': <Object?>['0', '1'],
            'includesFrontAndBack': true,
          },
        ],
      },
    };

    final caps = DeviceCameraCapabilities.fromMap(map);
    expect(caps.backend, CameraBackend.camera2);
    expect(caps.hasFrontCamera, isTrue);
    expect(caps.hasBackCamera, isTrue);
    expect(caps.supportsConcurrentDualCamera, isTrue);
    expect(caps.cameras.single.cameraId, '0');
    expect(caps.cameras.single.hardwareLevel, CameraHardwareLevel.full);
    expect(caps.cameras.single.outputSizes.first.label, '1920x1080');
    expect(caps.cameras.single.fpsRanges.last.label, '15-60fps');
  });

  test('mapWireDeviceCapabilities maps Pigeon DTOs and enums accurately', () {
    final wire = WireDeviceCameraCapabilities(
      backend: WireCameraBackend.camera2,
      hasFrontCamera: true,
      hasBackCamera: true,
      hasExternalCamera: false,
      supportsLiveCameraFlip: true,
      apiLevel: 34,
      deviceModel: 'realme RMX3612',
      cameras: [
        WireCameraDeviceInfo(
          cameraId: '0',
          lensFacing: WireCameraLensFacing.back,
          sensorOrientation: 90,
          hardwareLevel: WireHardwareLevel.full,
          hasFlash: true,
          outputSizes: [WireOutputSize(width: 4096, height: 3072)],
          fpsRanges: [WireFpsRange(minFps: 15, maxFps: 30)],
          capabilities: ['BACKWARD_COMPATIBLE', 'RAW'],
        ),
        WireCameraDeviceInfo(
          cameraId: '1',
          lensFacing: WireCameraLensFacing.front,
          sensorOrientation: 270,
          hardwareLevel: WireHardwareLevel.level3,
          hasFlash: false,
          outputSizes: [WireOutputSize(width: 3264, height: 2448)],
          fpsRanges: [WireFpsRange(minFps: 30, maxFps: 30)],
          capabilities: ['YUV_REPROCESSING'],
        ),
      ],
      concurrent: WireConcurrentCameraCapabilities(
        isSupported: false,
        supportsTrueDualCamera: false,
        concurrentGroups: [],
        reason: 'Device firmware reports no concurrent camera ID combinations.',
      ),
    );

    final caps = mapWireDeviceCapabilities(wire);
    expect(caps.backend, CameraBackend.camera2);
    expect(caps.deviceModel, 'realme RMX3612');
    expect(caps.apiLevel, 34);
    expect(caps.cameras.length, 2);
    expect(caps.cameras[0].lensFacing, CameraLensFacing.back);
    expect(caps.cameras[0].hardwareLevel, CameraHardwareLevel.full);
    expect(caps.cameras[0].outputSizes.single.label, '4096x3072');
    expect(caps.cameras[0].fpsRanges.single.label, '15-30fps');
    expect(caps.cameras[1].lensFacing, CameraLensFacing.front);
    expect(caps.cameras[1].hardwareLevel, CameraHardwareLevel.level3);
    expect(caps.cameras[1].hasFlash, isFalse);
    expect(caps.supportsConcurrentDualCamera, isFalse);
    expect(
      caps.concurrent.reason,
      'Device firmware reports no concurrent camera ID combinations.',
    );
  });
}
