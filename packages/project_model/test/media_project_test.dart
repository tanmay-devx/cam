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
}
