# Milestone C — Application Shell & Project Management

## Implemented
- **5-Tab Navigation Shell (`Riverpod` + `GoRouter`):**
  - `lib/app/app_providers.dart` — shared `CameraEngineClient`, active tab tracking (`activeTabIndexProvider`), `ProjectsNotifier`, `CapturedMediaNotifier`, `CameraPreferences`.
  - `lib/app/app_router.dart` — `StatefulShellRoute.indexedStack` across `/home`, `/camera`, `/projects`, `/ai`, `/settings`.
  - `CameraStudioScreen` pauses Camera2 preview & disables volume shutter whenever switching away from the Camera tab and resumes cleanly on return.
- **Home (`lib/features/home/home_screen.dart`):** Quick shortcuts (Camera, Sequential, Dual Photo, Freeze-frame, Teleprompter, Dual Clip Editor), live project & local MB stats, Recent Projects (`Continue Editing`), and dismissible quick-start card.
- **Upgraded Projects (`lib/features/projects/projects_screen.dart` + `packages/project_model/lib/src/project_catalog.dart`):** Search, mode filter chips, sorting (modified / created / title), rename, duplicate, safe deletion with orphan-media detection (`unreferencedMediaOnDelete`), video/photo thumbnails, duration metadata, missing-file status, and 2-clip import sheet.
- **AI Studio (`lib/features/ai_studio/ai_studio_screen.dart`):** Honest offline-first shell explaining Milestone G/H tools with shortcut to Teleprompter Scripts (zero fake AI output).
- **Settings (`lib/features/settings/settings_screen.dart`):** Device Capabilities shortcut, default resolution/FPS preferences, storage summary, permission re-check, and app info.

## Dependencies Added
- `flutter_riverpod: ^2.6.1` (state management per Master Spec)
- `go_router: ^14.6.2` (5-tab persistent shell navigation per Master Spec)

## Verification Status
- Verified visually on `realme RMX3612` (5-tab GoRouter/Riverpod shell, Home, Projects, AI Studio, Settings); fixed 29px chip row overflow in `settings_screen.dart` using `Wrap`.
- Pending final post-fix `flutter analyze`, `flutter test`, and debug build check before commit.
