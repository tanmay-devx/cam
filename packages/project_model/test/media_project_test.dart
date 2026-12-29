import 'package:project_model/project_model.dart';
import 'package:test/test.dart';

void main() {
  test('MediaProject round-trips through JSON with schema v1', () {
    final now = DateTime.utc(2026, 12, 29, 12);
    final project = MediaProject(
      id: 'proj-001',
      title: 'Dual Cam Test',
      createdAt: now,
      updatedAt: now,
      aspectRatio: ProjectAspectRatio.vertical9x16,
      captureMode: CaptureMode.dualConcurrent,
      exportSettings: const ExportSettings(
        width: 1080,
        height: 1920,
        fps: 30,
        videoBitrateBps: 8_000_000,
      ),
      tracks: const [
        MediaTrack(
          id: 'track-primary',
          role: TrackRole.primaryVideo,
          clips: [
            MediaClip(
              id: 'clip-1',
              sourceUri: '/local/clip-1.mp4',
              cameraFacing: CameraFacing.back,
              startMs: 0,
              endMs: 5000,
              timelineOffsetMs: 0,
              durationMs: 5000,
            ),
          ],
        ),
      ],
    );

    final decoded = MediaProject.fromJson(project.toJson());
    expect(decoded.schemaVersion, MediaProject.currentSchemaVersion);
    expect(decoded.id, project.id);
    expect(decoded.captureMode, CaptureMode.dualConcurrent);
    expect(decoded.tracks.single.clips.single.cameraFacing, CameraFacing.back);
    expect(decoded.exportSettings.codec, VideoCodec.h264);
  });

  test('PipOverlaySettings round-trips through MediaProject JSON', () {
    final now = DateTime.utc(2026, 12, 29, 15);
    final project = MediaProject(
      id: 'proj-seq-001',
      title: 'Sequential PiP',
      createdAt: now,
      updatedAt: now,
      aspectRatio: ProjectAspectRatio.vertical9x16,
      captureMode: CaptureMode.sequential,
      pipOverlay: const PipOverlaySettings(
        normalizedX: 0.1,
        normalizedY: 0.72,
        scale: 0.35,
        shape: OverlayShape.circle,
        audioSource: AudioSourceMix.primaryOnly,
      ),
      exportSettings: const ExportSettings(
        width: 1080,
        height: 1920,
        fps: 30,
        videoBitrateBps: 8_000_000,
      ),
    );

    final decoded = MediaProject.fromJson(project.toJson());
    expect(decoded.pipOverlay, isNotNull);
    expect(decoded.pipOverlay!.normalizedX, 0.1);
    expect(decoded.pipOverlay!.normalizedY, 0.72);
    expect(decoded.pipOverlay!.scale, 0.35);
    expect(decoded.pipOverlay!.shape, OverlayShape.circle);
    expect(decoded.pipOverlay!.audioSource, AudioSourceMix.primaryOnly);
  });

  test('TeleprompterScript round-trips through JSON', () {
    final now = DateTime.utc(2026, 12, 29, 18);
    final script = TeleprompterScript(
      id: 'scr-001',
      title: 'Intro Hook',
      body: 'Welcome back to Creator Camera!\nLine two.',
      createdAt: now,
      updatedAt: now,
      scrollSpeed: 55.0,
      fontSize: 26.0,
      opacity: 0.8,
      mirrored: true,
    );

    final decoded = TeleprompterScript.fromJson(script.toJson());
    expect(decoded.id, script.id);
    expect(decoded.title, script.title);
    expect(decoded.body, script.body);
    expect(decoded.scrollSpeed, 55.0);
    expect(decoded.fontSize, 26.0);
    expect(decoded.opacity, 0.8);
    expect(decoded.mirrored, isTrue);
  });

  test('ProjectCatalog queries, duplicates, and identifies unreferenced media safely', () {
    final t1 = DateTime.utc(2026, 12, 29, 10);
    final t2 = DateTime.utc(2026, 12, 29, 12);
    const exportCfg = ExportSettings(
      width: 1080,
      height: 1920,
      fps: 30,
      videoBitrateBps: 8_000_000,
    );

    final seq = MediaProject(
      id: 'seq-1',
      title: 'Morning Walk',
      createdAt: t1,
      updatedAt: t1,
      aspectRatio: ProjectAspectRatio.vertical9x16,
      captureMode: CaptureMode.sequential,
      exportSettings: exportCfg,
      tracks: const [
        MediaTrack(
          id: 't1',
          role: TrackRole.primaryVideo,
          clips: [
            MediaClip(
              id: 'c1',
              sourceUri: '/shared_rear.mp4',
              cameraFacing: CameraFacing.back,
              startMs: 0,
              endMs: 4000,
              timelineOffsetMs: 0,
              durationMs: 4000,
            ),
            MediaClip(
              id: 'c2',
              sourceUri: '/unique_front.mp4',
              cameraFacing: CameraFacing.front,
              startMs: 0,
              endMs: 3000,
              timelineOffsetMs: 0,
              durationMs: 3000,
            ),
          ],
        ),
      ],
    );

    final freeze = MediaProject(
      id: 'frz-1',
      title: 'Reaction Shot',
      createdAt: t2,
      updatedAt: t2,
      aspectRatio: ProjectAspectRatio.vertical9x16,
      captureMode: CaptureMode.freezeOverlay,
      exportSettings: exportCfg,
      tracks: const [
        MediaTrack(
          id: 't2',
          role: TrackRole.freezeFrame,
          clips: [
            MediaClip(
              id: 'c3',
              sourceUri: '/shared_rear.mp4',
              cameraFacing: CameraFacing.back,
              startMs: 0,
              endMs: 0,
              timelineOffsetMs: 0,
              durationMs: 0,
            ),
          ],
        ),
      ],
    );

    final dualPhoto = MediaProject(
      id: 'dphoto-1',
      title: 'Dual Photo',
      createdAt: t2,
      updatedAt: t2,
      aspectRatio: ProjectAspectRatio.portrait4x5,
      captureMode: CaptureMode.freezeOverlay,
      exportSettings: exportCfg,
    );

    final all = [seq, freeze, dualPhoto];

    expect(
      ProjectCatalog.query(all, search: 'walk').map((p) => p.id),
      ['seq-1'],
    );
    expect(
      ProjectCatalog.query(all, filter: ProjectModeFilter.dualPhoto)
          .map((p) => p.id),
      ['dphoto-1'],
    );
    expect(
      ProjectCatalog.query(all, filter: ProjectModeFilter.freezeFrame)
          .map((p) => p.id),
      ['frz-1'],
    );
    expect(
      ProjectCatalog.query(all, sort: ProjectSortOrder.titleAsc).first.id,
      'dphoto-1',
    );

    final copy = ProjectCatalog.duplicate(seq, newId: 'seq-copy', now: t2);
    expect(copy.id, 'seq-copy');
    expect(copy.title, 'Morning Walk (Copy)');
    expect(copy.referencedSourceUris, seq.referencedSourceUris);

    final orphans = ProjectCatalog.unreferencedMediaOnDelete(
      deleted: seq,
      remaining: all,
    );
    expect(orphans, {'/unique_front.mp4'});
  });
}
