# Creator Camera — Master Completion Roadmap

## Hardware & Environment Constraints
- **Android regression device:** `realme RMX3612` (Android 14 / API 34).
  - Does **not** support concurrent front/rear cameras (`concurrentCameraIds` is empty).
  - Single-camera logical flipping has a brief close/reopen transition gap between segments.
- **Development host:** Fedora Linux — iOS Swift/AVFoundation cannot be compiled or tested until built in Xcode on macOS.

## Milestone Roadmap
| Milestone | Focus | Status | Commit |
| :--- | :--- | :--- | :--- |
| **0–1.1** | Foundation, real Camera2 capability detection, Pigeon v27.3.2 | Verified (`RMX3612`) | `dc1ec62` (merged) |
| **2–3.1** | Camera2 studio, sequential video, PiP editor, Media3 export, MediaStore | Verified (`RMX3612`) | `dc1ec62` (merged) |
| **Phase A** | CreatorTheme, Teleprompter, Freeze-frame, Circular GL shader | Verified (`RMX3612`) | `dc1ec62` |
| **Phase B1** | Zoom, tap-to-focus, exposure EV, 3×3 grid, volume shutter, voice-pause auto-cue | Verified (`RMX3612`) | `9ceca89` |
| **Phase B2** | Dual Photo (`PIC`), External Clip Import + Split-Screen, Logical Camera Flipping | Verified (`RMX3612`) | `fc260a4` |
| **Milestone C** | Riverpod + GoRouter 5-tab shell, Home, upgraded Projects, AI Studio shell, Settings | Implemented (Pending final commit) | — |
| **Milestone D** | Pro Video Editor (trim, split, reorder, undo/redo, text overlays, audio mixing, filters, export quality) | Planned | — |
| **Milestone E** | Camera Pro Controls (multi-lens, manual AF/WB/ISO/shutter, stabilization, true dual-cam where supported) | Planned | — |
| **Milestone F** | Freeze-frame & Teleprompter finishing polish | Planned | — |
| **Milestone G & H** | AI Studio + NestJS/PostgreSQL/Prisma/Redis/R2/Firebase backend | Planned | — |
| **Milestone I** | Complete iOS Swift + AVFoundation + `AVCaptureMultiCamSession` | Planned (needs macOS) | — |
| **Milestone J** | Production hardening, release signing, Play Store / App Store readiness | Planned | — |

## Feature Matrix
| Feature | Implemented | Automated tested | Android verified | iOS verified |
| :--- | :---: | :---: | :---: | :---: |
| Camera2 Capability & Concurrent Detection | Yes | Yes | Yes (`RMX3612`) | Stub only |
| Pigeon v27.3.2 Type-Safe Bridge | Yes | Yes | Yes | Generated only |
| Live Camera2 Preview, Photo & Video + Audio | Yes | Yes | Yes | No |
| Zoom, Tap-to-Focus, Exposure EV, Grid, Volume Shutter | Yes | No | Yes | No |
| Teleprompter + Eye-Line `L/C/R` + Voice-Pause Auto-Cue | Yes | Yes (`VoicePauseDetector`) | Yes | No |
| Sequential Video Studio + Dual Video Editor (PiP & Split) | Yes | No | Yes | No |
| Circular PiP GL Alpha-Mask Shader Export (`CircleMaskEffect`) | Yes | No | Yes (user confirmed) | No |
| Sequential Photo Capture (`PIC`) + PiP/Split JPEG Export | Yes | No | Yes | No |
| Freeze-Frame + Live Reaction Video Studio & Export | Yes | No | Yes | No |
| External MP4 Import (`ACTION_OPEN_DOCUMENT`) | Yes | No | Yes | No |
| Logical Camera Flipping (Segmented + Media3 Concat) | Yes | No | Yes | No |
| MediaStore Publishing (`Pictures/` & `Movies/CreatorCamera/`) | Yes | No | Yes | N/A |
| 5-Tab Shell (`Riverpod` + `GoRouter`), Home, Upgraded Projects | Yes | Yes (`ProjectCatalog`, widget test) | Yes (`RMX3612`, overflow fix pending re-check) | No |
| Pro Timeline Editor (Trim, Split, Text, Audio, Filters) | Planned | No | No | No |
| True Concurrent Dual Camera | Missing (HW-gated) | No | No | No |
| AI Studio & NestJS Cloud Backend | Planned | No | No | No |
