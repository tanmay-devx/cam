# Sprint 2: Real Android Creator Camera

## Implemented
- **Permissions (`AndroidManifest.xml` + `MainActivity.kt`):** Runtime `CAMERA` and `RECORD_AUDIO` requests with safe denial handling.
- **Pigeon API (`camera_api.dart`):** Added `requestPermissions`, `initializeCamera`, `startPreview`, `stopPreview`, `switchCamera`, `capturePhoto`, `startRecording`, `stopRecording`, `setFlashEnabled`, `getRecordingStatus`, and `listCapturedMedia`.
- **Native Camera2 Engine (`Camera2SessionController.kt` + `CameraPreviewViewFactory.kt`):**
  - Live preview rendered to a native `TextureView` hosted via `AndroidView("com.creatorcamera/camera_preview")`.
  - Front/rear camera switching (single-camera; respects `realme RMX3612` reporting no concurrent front+rear support).
  - JPEG photo capture via `ImageReader` saved to app storage.
  - H.264/AAC MP4 video recording with microphone audio via `MediaRecorder`.
  - Flash/torch toggle, orientation hints, pause/resume/destroy cleanup.
- **Camera Studio UI (`camera_studio_screen.dart`):** Dark full-bleed camera interface with flash, resolution, FPS, Device Capabilities shortcut, PHOTO/VIDEO mode toggle, shutter/record button with timer pill, camera switch, and Gallery shortcut.
- **Gallery (`gallery_screen.dart`):** Grid view of real captured photos and recorded videos stored on device.

## Hardware Target & Verification
- `realme RMX3612`, Android 14 (API 34). No concurrent dual-camera session attempted.
- **Verified on device:** permissions, rear & front live preview, flash/resolution/FPS controls, camera switching, JPEG photo capture, MP4 video recording with mic audio, Gallery display, and pause/resume lifecycle.
- **Checks:** `dart run pigeon` passed, `camera_engine` tests (`+2`) passed, `flutter analyze` (0 issues), `flutter test` passed, debug APK built (`6.4s`), installed via `adb install --no-streaming`.
- **Remaining:** In-app video playback (files are verified externally), iOS Swift compilation/testing (Linux host), and Sprint 3 creator features (sequential dual-camera recording, teleprompter, freeze-frame overlay, Media3 editor/export).
