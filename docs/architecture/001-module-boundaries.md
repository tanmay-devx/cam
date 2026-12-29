# ADR 001: Module Boundaries & Architecture

## Status
Accepted (Sprint 0)

## Context
Creator Camera is a cross-platform Flutter application targeting Android (Kotlin, Camera2/CameraX, Media3) and iOS (Swift, AVFoundation). The app must stay maintainable, testable, offline-first for core recording/editing, and strictly isolate native camera/media code from UI code.

## Decision
Use a **Dart/Flutter workspace monorepo** with a feature-first app and four reusable internal packages:

```text
apps/creator_camera_app  ──►  packages/camera_engine   (Pigeon + Kotlin + Swift)
                         ──►  packages/media_pipeline  (Pigeon + Kotlin + Swift)
                         ──►  packages/project_model   (pure Dart)
                         ──►  packages/local_storage   (Drift + SQLite)
```

### Boundaries
1. **UI / Features (`apps/creator_camera_app/lib/features/*`)**
   - Own presentation, Riverpod providers/notifiers, and GoRouter routes.
   - Never invoke `MethodChannel`, `EventChannel`, or raw platform APIs directly.
   - Depend only on package interfaces (`camera_engine`, `media_pipeline`, `project_model`, `local_storage`).
2. **Camera Engine (`packages/camera_engine`)**
   - Owns all Pigeon definitions for camera capabilities, session lifecycle, recording, photo capture, and lens flipping.
   - Android uses **Camera2** for advanced workflows (true dual-camera, precise frame/session control) and **CameraX** for simpler/fallback workflows.
   - iOS uses **AVFoundation** (`AVCaptureMultiCamSession` when supported, `AVCaptureSession` otherwise).
3. **Media Pipeline (`packages/media_pipeline`)**
   - Owns all Pigeon definitions for dual-clip composition, trim, overlays, and export.
   - Android uses **Media3**; iOS uses **AVFoundation**.
4. **Project Model (`packages/project_model`)**
   - Pure Dart package defining the unified media project format, serialization, and validation.
   - Zero Flutter or native dependencies so it can be unit-tested quickly on the Dart VM.
5. **Local Storage (`packages/local_storage`)**
   - Owns **Drift/SQLite** schema, migrations, and offline repositories for projects, clips, and teleprompter scripts.
6. **Future Backend**
   - Out of scope until core camera and editing milestones are stable. AI captions/scripts will integrate later behind an explicit interface without breaking offline workflows.

## Consequences
- Native changes stay isolated inside plugins.
- Features can be developed and tested independently against typed interfaces.
- Mock implementations, if used in unit/widget tests, must live in tests or be explicitly labeled as test doubles.
