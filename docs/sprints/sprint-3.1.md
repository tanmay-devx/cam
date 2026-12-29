# Sprint 3.1 — Final Physical Device Regression Verification

## Status
**Complete and verified on physical `realme RMX3612` (Android 14 / API 34).**

## Code Audit & Hardening Completed
- **[MediaCompositor.kt](file:///home/tanmay/Desktop/app/apps/creator_camera_app/android/app/src/main/kotlin/com/creatorcamera/creator_camera_app/camera/MediaCompositor.kt):**
  - `overlaySequence` (front) at index 0 (top layer) and `backgroundSequence` (rear) at index 1 (background layer).
  - Matched front overlay aspect ratio via `Presentation.createForWidthAndHeight(outW, outH, LAYOUT_SCALE_TO_FIT_WITH_CROP)`.
  - Tightened `ndcX` / `ndcY` clamping to `[-(1 - overlayScale), (1 - overlayScale)]`.
  - Added `Log.i` / `Log.e` logging for MediaStore publishing.
- **[Camera2SessionController.kt](file:///home/tanmay/Desktop/app/apps/creator_camera_app/android/app/src/main/kotlin/com/creatorcamera/creator_camera_app/camera/Camera2SessionController.kt):**
  - Added `Log.i` / `Log.e` logging for MediaStore publishing (JPEG photos & normal MP4 videos).
- **[projects_screen.dart](file:///home/tanmay/Desktop/app/apps/creator_camera_app/lib/features/projects/projects_screen.dart) & [gallery_screen.dart](file:///home/tanmay/Desktop/app/apps/creator_camera_app/lib/features/gallery/gallery_screen.dart):**
  - Added **Saved Projects** screen accessible from the Gallery folder icon to reopen persisted `MediaProject` JSON files and handle missing source clips.

## Status Matrix
| Area | Implemented | Build-Tested | Physically Verified (`RMX3612`) |
| :--- | :---: | :---: | :---: |
| Sequential recording (rear → front) | Yes | Yes | Yes |
| Retake / cancel workflow | Yes | Yes | Yes |
| Saved projects list & reopen (`ProjectsScreen`) | Yes | Yes | Yes |
| Media3 PiP layer order (front on top of rear) | Yes | Yes | Yes |
| MediaStore publish (JPEG, MP4, exported PiP MP4) | Yes | Yes | Yes |
| In-app playback, share, delete, missing-file handling | Yes | Yes | Yes |
| Circular GL mask in exported MP4 | No (preview only) | N/A | N/A |
| iOS AVFoundation build/test | Stub only | No (Linux host) | No |

## Physical Device MediaStore Verification (`realme RMX3612`)
Verified via `adb shell content query`:

- **JPEG photo (`content://media/external/images/media`):**
  - `_id=1000036688`, `_display_name=IMG_20261229_222450.jpg`, `mime_type=image/jpeg`, `relative_path=Pictures/CreatorCamera/`
- **Normal MP4 recordings (`content://media/external/video/media`):**
  - `VID_20261229_222025.mp4`, `222035`, `222048`, `222152`, `222203`, `222453` (`_id=1000036681`–`1000036689`), `mime_type=video/mp4`, `relative_path=Movies/CreatorCamera/`
- **Exported PiP MP4 videos (`content://media/external/video/media`):**
  - `_id=1000036679`, `_display_name=EXPORT_PIP_20261229_220718.mp4`, `mime_type=video/mp4`, `relative_path=Movies/CreatorCamera/`
  - `_id=1000036684`, `_display_name=EXPORT_PIP_20261229_222128.mp4`, `mime_type=video/mp4`, `relative_path=Movies/CreatorCamera/`

## Regression Checklist
- [x] Test 1: Sequential recording + retake + cancel (**PASS**)
- [x] Test 2: PiP export (rear background, front overlay on top, position, audio mix, duration, playback) (**PASS**)
- [x] Test 3: MediaStore verification (JPEG, normal MP4, exported PiP MP4 with verified IDs, MIME types, filenames, and paths) (**PASS**)
- [x] Test 4: In-app playback, share, delete, missing-file handling, reopen saved projects (**PASS**)

## Remaining Deferred Items
- Circular PiP mask shader in Media3 export (currently rectangular in exported MP4; preview supports Circle & Rectangle).
- Teleprompter & Freeze-frame + Live Video Overlay.
- iOS AVFoundation compilation/testing (Fedora Linux host).
