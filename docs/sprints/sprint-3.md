# Sprint 3: Sequential Creator Studio

## Implemented Core User Journey
1. **Sequential Recording (`sequential_studio_screen.dart`):** Rear clip → safe close → Front clip → Review screen (retake either clip, cancel, or open Dual Video Editor). Never attempts concurrent front+rear capture on `realme RMX3612`.
2. **Persistent Project Model (`packages/project_model`):** Added `PipOverlaySettings` (`normalizedX`, `normalizedY`, `scale`, `shape`, `audioSource`) and offline JSON persistence (`MediaToolsController.saveProjectJson` / `loadAllProjectsJson`).
3. **Dual Video Editor (`dual_video_editor_screen.dart`):** Dual native `TextureView` video layers, shared play/pause/seek timeline, draggable overlay, resize slider, Circle/Rectangle shape toggle, 4 corner presets, audio mix selector (`Both` / `Rear` / `Front`), auto-save to project JSON, and Export button.
4. **In-App Gallery & Video Player (`gallery_screen.dart`, `video_player_screen.dart`):** Video thumbnails & duration badges (`MediaMetadataRetriever`), full-screen native playback with play/pause/seek/audio, native share sheet (`FileProvider`), delete, and missing-file handling.
5. **PiP MP4 Export (`MediaCompositor.kt`, `export_screen.dart`):** Jetpack **Media3 Transformer 1.6.1** (`Composition` + `EditedMediaItemSequence` + `VideoCompositorSettings`), progress polling, cancellation, error handling, play/share exported MP4.

## Known Limitations
- **Circular overlay mask in Media3 export:** Editor preview supports both Circle and Rectangle; Media3 `OverlaySettings` positions/scales the secondary video natively (rectangular crop in exported MP4 until a custom GL circular mask shader is added).
- **Secondary features deferred:** Teleprompter and Freeze-frame + Live Overlay are deferred until the core sequential recording → editor → export journey is verified on hardware.
- **iOS:** Swift Pigeon output is updated only; not compiled/verified on Fedora Linux.
