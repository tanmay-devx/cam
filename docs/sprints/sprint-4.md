# Sprint 4 — Creator Tools & Creative Recording Modes

## Implemented Features
1. **Phase 4A — Smart Teleprompter**
   - `TeleprompterScript` model in `packages/project_model` (+ unit test).
   - Offline script CRUD (`saveScriptJson`, `loadAllScriptsJson`, `deleteScriptJson`) in `MediaToolsController.kt` under `CreatorCamera/scripts/`.
   - [teleprompter_scripts_screen.dart](file:///home/tanmay/Desktop/app/apps/creator_camera_app/lib/features/teleprompter/teleprompter_scripts_screen.dart) — create, edit, rename, delete, reopen scripts.
   - [teleprompter_overlay.dart](file:///home/tanmay/Desktop/app/apps/creator_camera_app/lib/features/teleprompter/teleprompter_overlay.dart) — floating overlay over live Camera2 preview with start/pause/resume/reset, speed, font size, alignment, vertical drag position, opacity, color, mirror text, and 3s countdown auto-record.
2. **Phase 4B — Freeze-frame + Live Video Overlay**
   - [freeze_frame_studio_screen.dart](file:///home/tanmay/Desktop/app/apps/creator_camera_app/lib/features/capture/freeze_frame_studio_screen.dart) — rear photo first (order switchable), closes camera safely, opens reaction camera over frozen photo background, records live reaction.
   - [freeze_frame_editor_screen.dart](file:///home/tanmay/Desktop/app/apps/creator_camera_app/lib/features/editor/freeze_frame_editor_screen.dart) — draggable/resizable Circle/Rectangle reaction overlay, 4 corner presets, mic mute toggle, retake reaction, replace background, persistent `MediaProject` JSON.
   - `MediaCompositor.exportFreezeFrameVideo(...)` using Media3 `MediaItem.Builder().setImageDurationMs(...)` + `MediaStore` publish (`Movies/CreatorCamera/`).
3. **Phase 4C — True Circular PiP Export**
   - [CircleMaskEffect.kt](file:///home/tanmay/Desktop/app/apps/creator_camera_app/android/app/src/main/kotlin/com/creatorcamera/creator_camera_app/camera/CircleMaskEffect.kt) — real OpenGL ES 2.0 `BaseGlShaderProgram` + `GlEffect` circular alpha-mask shader with premultiplied anti-aliased transparency applied on square-cropped overlays when `isCircle == true` (for **both** Sequential PiP and Freeze-frame exports).
4. **Projects Integration**
   - Reused existing [projects_screen.dart](file:///home/tanmay/Desktop/app/apps/creator_camera_app/lib/features/projects/projects_screen.dart) to reopen both `sequential` and `freezeOverlay` projects, with safe project-only deletion (`deleteProjectJson`) so shared media assets are never accidentally removed.

## Verification Status (Phase A Stabilization — `realme RMX3612`, Android 14 / API 34)
- **Physically verified (user confirmed on device):**
  - Unified `CreatorTheme` dark palette across screens.
  - Async `MediaStore` publishing without UI freezes.
  - Teleprompter `−`/`+` WPM speed controls, `TAP` / `AUTO` modes, and WPM persistence.
  - Teleprompter `L` / `C` / `R` eye-line preset moved to the front of the control bar (no horizontal scrolling required).
  - Freeze-frame studio, `sessionGeneration` camera switch fix, and Media3 export.
  - Circular PiP export (confirmed working on device; raw `/tmp/phase_a_circle.mp4` frame was not pulled for automated inspection).
  - Existing sequential recording, editor, and `ProjectsScreen` persistence regression.
- **Not yet tested on host:** iOS Swift/AVFoundation compilation (Fedora Linux host).
- **Secrets & hygiene:** Clean tree; no API keys or secrets committed.
