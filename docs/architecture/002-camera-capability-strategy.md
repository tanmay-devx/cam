# ADR 002: Camera Capability Detection & Fallback Strategy

## Status
Accepted (Sprint 0)

## Context
Dual-camera recording, in-recording camera flipping, and high-resolution simultaneous capture are **not** universally supported across Android and iOS hardware. Pretending these features work everywhere leads to runtime crashes or broken recordings.

## Decision
Every camera session begins by querying a typed `DeviceCameraCapabilities` report from `camera_engine` before enabling capture modes in the UI.

### Capability Flags (initial baseline)
- `hasFrontCamera` / `hasBackCamera`
- `supportsConcurrentDualCamera` (Android `CameraManager.concurrentCameraIds` / iOS `AVCaptureMultiCamSession.isMultiCamSupported`)
- `supportsLiveCameraFlip` (seamless switch vs. stop-restart-concat fallback)
- `supportedResolutions` / `supportedFrameRates` per camera ID
- `backend`: `camera2`, `camerax`, or `avfoundation`

### Mode Fallback Tiers
1. **True Dual-Camera Recording**
   - *Tier 1 (Hardware supported):* Simultaneous front + back capture via Camera2 concurrent streams (Android) or `AVCaptureMultiCamSession` (iOS).
   - *Tier 2 (Unsupported hardware):* Explicitly notify the user and offer **Sequential Camera Recording** (record A, switch, record B, compose in editor).
2. **Camera Flipping During Recording**
   - *Tier 1:* Seamless lens switch within active session when supported.
   - *Tier 2:* Fast segmented stop/switch/restart with automatic stitch metadata in the unified project model.
3. **Freeze-Frame with Live Video Overlay**
   - Supported offline via captured still frame texture + live camera preview stream.

## Rules
- Never fake hardware capabilities in production code.
- Always surface capability limitations clearly in the UI and in `Settings -> Device Capabilities`.
