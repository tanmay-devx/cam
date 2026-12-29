# Unified Media Project Format (Draft v1)

All offline recording and editing workflows read and write this unified structure (implemented in `packages/project_model` and persisted via `packages/local_storage`).

## Core Entities

### `MediaProject`
- `id`: String (UUID v4)
- `title`: String
- `createdAt` / `updatedAt`: ISO-8601 UTC timestamps
- `aspectRatio`: `9:16` | `16:9` | `1:1` | `4:5`
- `captureMode`: `single` | `dual_concurrent` | `sequential` | `freeze_overlay`
- `tracks`: List of `MediaTrack`
- `teleprompterScriptId`: optional String
- `exportSettings`: `ExportSettings`

### `MediaTrack`
- `id`: String
- `role`: `primary_video` | `secondary_video` | `freeze_frame` | `audio` | `overlay`
- `clips`: List of `MediaClip`

### `MediaClip`
- `id`: String
- `sourceUri`: String (local app-private path)
- `cameraFacing`: `front` | `back` | `external` | `unknown`
- `startMs`: int (trim start in source)
- `endMs`: int (trim end in source)
- `timelineOffsetMs`: int (position on project timeline)
- `durationMs`: int
- `rotationDegrees`: int (0, 90, 180, 270)
- `isMuted`: bool

### `ExportSettings`
- `width`: int
- `height`: int
- `fps`: int
- `videoBitrateBps`: int
- `codec`: `h264` | `hevc`

## Versioning
Every serialized project includes `schemaVersion: 1` so future migrations in `project_model` and Drift remain deterministic.
