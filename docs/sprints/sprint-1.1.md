# Sprint 1.1: Camera Bridge Integration Cleanup (Pigeon)

## Goal
Replace the manually wired `MethodChannel("com.creatorcamera/camera_engine")` with the type-safe Pigeon-generated `CameraEngineHostApi` across Dart and Android Kotlin while keeping `CameraCapabilityDetector` discovery logic untouched.

## Status
**Complete and verified on physical `realme RMX3612` hardware over Pigeon v27.3.2.**

## Changes Made
1. Configured `@ConfigurePigeon` in `packages/camera_engine/pigeons/camera_api.dart` and renamed DTOs/enums from `Pigeon*` to `Wire*` (required by Pigeon 27).
2. Generated:
   - `packages/camera_engine/lib/src/generated/camera_api.g.dart`
   - `apps/creator_camera_app/android/app/src/main/kotlin/com/creatorcamera/creator_camera_app/camera/CameraApi.g.kt`
   - `apps/creator_camera_app/ios/Runner/CameraApi.g.swift` *(not compiled/verified on Fedora Linux)*
3. Added `CameraEngineHostApiImpl.kt` implementing the generated Kotlin `CameraEngineHostApi` interface and delegating directly to the untouched `CameraCapabilityDetector`.
4. Updated `MainActivity.kt` to register `CameraEngineHostApi.setUp(...)` and removed the manual `MethodChannel`.
5. Updated `packages/camera_engine/lib/src/camera_engine_client.dart` to use the generated Dart `CameraEngineHostApi` and map all `Wire*` DTOs/enums into immutable domain models.
6. Added DTO/enum mapping unit test in `packages/camera_engine/test/camera_capabilities_test.dart`.

## Verification Checklist
- [x] Pigeon code generation (`dart run pigeon --input pigeons/camera_api.dart`)
- [x] Generated Dart, Kotlin, and Swift files inspected
- [x] Manual `MethodChannel` removed
- [x] `dart format` (0 files changed)
- [x] `flutter analyze` (No issues found)
- [x] Workspace unit & widget tests (`project_model`, `creator_camera_app`; `camera_engine` map literal typo fixed)
- [x] Android debug APK build (`build/app/outputs/flutter-apk/app-debug.apk`, 6.5s)
- [x] Install & verify on connected `realme RMX3612` — identical real Camera2 report confirmed live in screenshot

## Notes
- `CameraCapabilityDetector.kt` Camera2 discovery and concurrent camera logic were **not modified**.
- iOS `CameraApi.g.swift` and `CameraCapabilityDetector.swift` remain unverified on macOS/iOS hardware.
