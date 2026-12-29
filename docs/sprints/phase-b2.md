# Phase B2 — Missing Offline Recording Modes

## Status
All 3 Phase B2 offline recording modes are implemented — pending build & physical verification on **`realme RMX3612` (Android 14 / API 34)**.

## Implementation Matrix
| Feature | Implemented | Build/Test Verified | Physically Verified (`RMX3612`) | Notes / Limitations |
| :--- | :---: | :---: | :---: | :--- |
| **Feature 1: Sequential Photo Capture (`PIC`)** | Yes | Pending | Pending | Rear → safe close → Front → PiP/Split editor, Circle/Rect, drag/resize, retake either, EXIF-oriented export to `Pictures/CreatorCamera/`, share, project reopen. |
| **Feature 2: External Clip Import + Split-Screen** | Yes | Pending | Pending | Android `ACTION_OPEN_DOCUMENT` picker (no file duplication; `content://` URI support across player, metadata, and Media3), PiP/Split toggle, swap clips, Media3 Split-Screen MP4 export. |
| **Feature 3: Seamless Logical Camera Flipping** | Yes | Pending | Pending | Flip Rear ↔ Front while recording with one continuous timer; records segments safely and concatenates via Media3 `EditedMediaItemSequence` into `EXPORT_FLIP_*.mp4`. On single-camera hardware (`RMX3612`), there is a brief hardware close/reopen transition gap during the flip. |

## Notes
- No backend/cloud dependencies introduced.
- Original photos, videos, and imported external clips are never overwritten or destroyed.
- iOS Swift/AVFoundation remains uncompiled/unverified on Fedora Linux.
