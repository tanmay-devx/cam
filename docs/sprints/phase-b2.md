# Phase B2 — Missing Offline Recording Modes

## Status
**Complete and verified on physical `realme RMX3612` (Android 14 / API 34).**

## Verification Matrix
| Feature | Implemented | Physically Verified (`RMX3612`) | Notes / Limitations |
| :--- | :---: | :---: | :--- |
| **Feature 1: Sequential Photo Capture (`PIC`)** | Yes | Yes (user confirmed) | Rear → safe close → Front → PiP/Split editor, Circle/Rect, drag/resize, retake either, EXIF-oriented export to `Pictures/CreatorCamera/`, share, project reopen. |
| **Feature 2: External Clip Import + Split-Screen** | Yes | Yes (user confirmed) | Android `ACTION_OPEN_DOCUMENT` 2-slot import sheet in `ProjectsScreen` (no file duplication; `content://` URI support), PiP/Split toggle, swap clips, Media3 Split-Screen MP4 export. |
| **Feature 3: Seamless Logical Camera Flipping** | Yes | Yes (user confirmed) | Flip Rear ↔ Front while recording with one continuous timer; records segments safely and concatenates via Media3 `EditedMediaItemSequence` into `EXPORT_FLIP_*.mp4`. Single-camera hardware (`RMX3612`) has a brief hardware close/reopen transition gap during the flip. |

## Remaining Limitations
- iOS Swift/AVFoundation implementations remain uncompiled/unverified on Fedora Linux.
- True concurrent dual-camera recording (Mode 1) remains gated off on `RMX3612` because firmware reports no `concurrentCameraIds`.
