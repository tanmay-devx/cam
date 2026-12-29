# Sprint 1: Real Device Camera Capability Detection

## Goal
Implement real native Android Camera2 capability discovery and concurrent camera detection (`CameraManager.getConcurrentCameraIds()`), expose typed results to Flutter, and display them in **Settings → Device Capabilities**.

## Status
**Complete and verified on physical Android hardware.**

## Changed Files
- `packages/camera_engine/pigeons/camera_api.dart` — expanded Pigeon contract (`getCameraCapabilities`, `getConcurrentCameraCapabilities`, `refreshCapabilities`).
- `packages/camera_engine/lib/src/camera_capabilities.dart` — immutable Dart models for devices, output sizes, FPS ranges, capabilities, and concurrent groups.
- `packages/camera_engine/lib/src/camera_engine_client.dart` — typed Dart facade matching the Pigeon contract with error handling.
- `packages/camera_engine/test/camera_capabilities_test.dart` — unit test verifying capability map parsing.
- `packages/camera_engine/pubspec.yaml` — aligned `pigeon: ^27.3.1` with Flutter 3.50.4 workspace analyzer constraints.
- `packages/project_model/pubspec.yaml` — aligned `test: ^1.30.0` with workspace `matcher`/`test_api`.
- `apps/creator_camera_app/android/app/src/main/kotlin/com/creatorcamera/creator_camera_app/camera/CameraCapabilityDetector.kt` — real Camera2 discovery & concurrent camera detection.
- `apps/creator_camera_app/android/app/src/main/kotlin/com/creatorcamera/creator_camera_app/MainActivity.kt` — MethodChannel wiring (`com.creatorcamera/camera_engine`).
- `apps/creator_camera_app/ios/Runner/CameraCapabilityDetector.swift` — prepared iOS `AVFoundation` / `AVCaptureMultiCamSession.isMultiCamSupported` implementation (**not compiled or verified on Fedora Linux**).
- `apps/creator_camera_app/lib/features/settings/device_capabilities_screen.dart` — Settings → Device Capabilities UI (using `package:material_ui/material_ui.dart`).
- `apps/creator_camera_app/lib/main.dart` — app shell navigating to Device Capabilities.
- `apps/creator_camera_app/test/widget_test.dart` — widget test for the shell.
- `apps/creator_camera_app/pubspec.yaml` — added `resolution: workspace` and `camera_engine` path dependency.

## Test & Build Verification
- Workspace pub resolution: **passed** (75 packages, single root lockfile).
- `packages/camera_engine` unit test (`flutter test`): **passed**.
- `apps/creator_camera_app` static analysis (`flutter analyze`): **No issues found**.
- `apps/creator_camera_app` widget test (`flutter test`): **passed**.
- Android debug APK (`flutter build apk --debug`): **passed**.
- ADB install (`adb install --no-streaming -r`): **passed** on connected device (`RCT4JZIBMNHQZDOB`).

## Real Hardware Verification Results (`realme RMX3612`, API 34)
Verified directly in the app's **Settings → Device Capabilities** screen:

- **Backend:** `camera2` (API 34)
- **Front camera:** Available
- **Rear camera:** Available
- **External camera:** Not available
- **Concurrent IDs reported:** Not available
- **True Dual Camera (Front + Rear simultaneous):** **Not available**
  - Firmware message: *"Device firmware reports no concurrent camera ID combinations."*

### Discovered Cameras (2)
| Camera | Facing | Hardware Level | Orientation | Flash | Top Resolutions | FPS Ranges | Capabilities |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `0` | BACK | `FULL` | `90°` | Yes | `4096x3072`, `4080x3072`, `4000x3000`, `4160x2340`, `3120x3120`, `4000x2250` | `10fps`, `15fps`, `15-20fps`, `20fps`, `5-30fps`, `15-30fps`, `30fps` | `BACKWARD_COMPATIBLE`, `MANUAL_SENSOR`, `MANUAL_POST_PROCESSING`, `READ_SENSOR_SETTINGS`, `RAW`, `BURST_CAPTURE` |
| `1` | FRONT | `LEVEL3` | `270°` | No | `3264x2448`, `3264x1840`, `2448x2448`, `2560x1920`, `3264x1472`, `3240x1458` | `10fps`, `15fps`, `15-20fps`, `20fps`, `5-30fps`, `30fps` | `BACKWARD_COMPATIBLE`, `MANUAL_SENSOR`, `MANUAL_POST_PROCESSING`, `READ_SENSOR_SETTINGS`, `RAW`, `BURST_CAPTURE`, `PRIVATE_REPROCESSING`, `YUV_REPROCESSING` |

### Architectural Implication
Because `realme RMX3612` reports no concurrent camera ID combinations via `CameraManager.getConcurrentCameraIds()`, it must route to **Tier 2 fallback (Sequential Camera Recording)** per `docs/architecture/002-camera-capability-strategy.md`. True dual-camera recording remains enabled only when hardware genuinely reports front+back concurrency.

## Remaining Limitations
- iOS `CameraCapabilityDetector.swift` has **not** been compiled or verified on macOS/iOS hardware (development host is Fedora Linux).
- `CameraCapabilityDetector.kt` is currently wired via a `MethodChannel` matching the Pigeon contract; running `dart run pigeon` codegen is still pending for generated boilerplate.
- Camera preview, recording, video editing, and backend infrastructure are intentionally out of scope for Sprint 1.
