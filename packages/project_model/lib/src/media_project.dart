/// Supported capture modes for a [MediaProject].
enum CaptureMode {
  single,
  dualConcurrent,
  sequential,
  freezeOverlay,
}

/// Supported export aspect ratios.
enum ProjectAspectRatio {
  vertical9x16,
  horizontal16x9,
  square1x1,
  portrait4x5,
}

/// Logical role of a track within a [MediaProject].
enum TrackRole {
  primaryVideo,
  secondaryVideo,
  freezeFrame,
  audio,
  overlay,
}

/// Camera facing direction associated with a [MediaClip].
enum CameraFacing {
  front,
  back,
  external,
  unknown,
}

/// Video codec choices for offline export.
enum VideoCodec {
  h264,
  hevc,
}

/// Visual shape of a picture-in-picture secondary video overlay.
enum OverlayShape {
  circle,
  rectangle,
}

/// Audio mixing choice for dual-video playback and export.
enum AudioSourceMix {
  primaryOnly,
  secondaryOnly,
  both,
}

/// Normalized positioning and appearance of the PiP overlay.
final class PipOverlaySettings {
  const PipOverlaySettings({
    this.normalizedX = 0.65,
    this.normalizedY = 0.08,
    this.scale = 0.30,
    this.shape = OverlayShape.rectangle,
    this.audioSource = AudioSourceMix.both,
  });

  /// Left offset relative to the preview/export canvas width (0.0 .. 1.0).
  final double normalizedX;

  /// Top offset relative to the preview/export canvas height (0.0 .. 1.0).
  final double normalizedY;

  /// Overlay width relative to the canvas width (0.15 .. 0.60).
  final double scale;

  final OverlayShape shape;
  final AudioSourceMix audioSource;

  PipOverlaySettings copyWith({
    double? normalizedX,
    double? normalizedY,
    double? scale,
    OverlayShape? shape,
    AudioSourceMix? audioSource,
  }) =>
      PipOverlaySettings(
        normalizedX: normalizedX ?? this.normalizedX,
        normalizedY: normalizedY ?? this.normalizedY,
        scale: scale ?? this.scale,
        shape: shape ?? this.shape,
        audioSource: audioSource ?? this.audioSource,
      );

  Map<String, Object?> toJson() => {
        'normalizedX': normalizedX,
        'normalizedY': normalizedY,
        'scale': scale,
        'shape': shape.name,
        'audioSource': audioSource.name,
      };

  static PipOverlaySettings fromJson(Map<String, Object?> json) =>
      PipOverlaySettings(
        normalizedX: (json['normalizedX'] as num?)?.toDouble() ?? 0.65,
        normalizedY: (json['normalizedY'] as num?)?.toDouble() ?? 0.08,
        scale: (json['scale'] as num?)?.toDouble() ?? 0.30,
        shape: OverlayShape.values.byName(
          json['shape'] as String? ?? OverlayShape.rectangle.name,
        ),
        audioSource: AudioSourceMix.values.byName(
          json['audioSource'] as String? ?? AudioSourceMix.both.name,
        ),
      );
}

/// Export configuration stored alongside a [MediaProject].
final class ExportSettings {
  const ExportSettings({
    required this.width,
    required this.height,
    required this.fps,
    required this.videoBitrateBps,
    this.codec = VideoCodec.h264,
  });

  final int width;
  final int height;
  final int fps;
  final int videoBitrateBps;
  final VideoCodec codec;

  Map<String, Object?> toJson() => {
        'width': width,
        'height': height,
        'fps': fps,
        'videoBitrateBps': videoBitrateBps,
        'codec': codec.name,
      };

  static ExportSettings fromJson(Map<String, Object?> json) => ExportSettings(
        width: json['width']! as int,
        height: json['height']! as int,
        fps: json['fps']! as int,
        videoBitrateBps: json['videoBitrateBps']! as int,
        codec: VideoCodec.values.byName(json['codec']! as String),
      );
}

/// A single trimmed media segment placed on a [MediaTrack].
final class MediaClip {
  const MediaClip({
    required this.id,
    required this.sourceUri,
    required this.cameraFacing,
    required this.startMs,
    required this.endMs,
    required this.timelineOffsetMs,
    required this.durationMs,
    this.rotationDegrees = 0,
    this.isMuted = false,
  });

  final String id;
  final String sourceUri;
  final CameraFacing cameraFacing;
  final int startMs;
  final int endMs;
  final int timelineOffsetMs;
  final int durationMs;
  final int rotationDegrees;
  final bool isMuted;

  Map<String, Object?> toJson() => {
        'id': id,
        'sourceUri': sourceUri,
        'cameraFacing': cameraFacing.name,
        'startMs': startMs,
        'endMs': endMs,
        'timelineOffsetMs': timelineOffsetMs,
        'durationMs': durationMs,
        'rotationDegrees': rotationDegrees,
        'isMuted': isMuted,
      };

  static MediaClip fromJson(Map<String, Object?> json) => MediaClip(
        id: json['id']! as String,
        sourceUri: json['sourceUri']! as String,
        cameraFacing:
            CameraFacing.values.byName(json['cameraFacing']! as String),
        startMs: json['startMs']! as int,
        endMs: json['endMs']! as int,
        timelineOffsetMs: json['timelineOffsetMs']! as int,
        durationMs: json['durationMs']! as int,
        rotationDegrees: json['rotationDegrees']! as int,
        isMuted: json['isMuted']! as bool,
      );
}

/// Ordered collection of clips sharing a logical role.
final class MediaTrack {
  const MediaTrack({
    required this.id,
    required this.role,
    this.clips = const [],
  });

  final String id;
  final TrackRole role;
  final List<MediaClip> clips;

  Map<String, Object?> toJson() => {
        'id': id,
        'role': role.name,
        'clips': clips.map((clip) => clip.toJson()).toList(),
      };

  static MediaTrack fromJson(Map<String, Object?> json) {
    final rawClips = json['clips']! as List<Object?>;
    return MediaTrack(
      id: json['id']! as String,
      role: TrackRole.values.byName(json['role']! as String),
      clips: rawClips
          .map((item) => MediaClip.fromJson(item! as Map<String, Object?>))
          .toList(),
    );
  }
}

/// Root unified media project entity (schema v1).
final class MediaProject {
  const MediaProject({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.aspectRatio,
    required this.captureMode,
    required this.exportSettings,
    this.tracks = const [],
    this.teleprompterScriptId,
    this.pipOverlay,
    this.schemaVersion = currentSchemaVersion,
  });

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final ProjectAspectRatio aspectRatio;
  final CaptureMode captureMode;
  final List<MediaTrack> tracks;
  final String? teleprompterScriptId;
  final PipOverlaySettings? pipOverlay;
  final ExportSettings exportSettings;

  MediaProject copyWith({
    String? id,
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
    ProjectAspectRatio? aspectRatio,
    CaptureMode? captureMode,
    List<MediaTrack>? tracks,
    String? teleprompterScriptId,
    PipOverlaySettings? pipOverlay,
    ExportSettings? exportSettings,
  }) =>
      MediaProject(
        schemaVersion: schemaVersion,
        id: id ?? this.id,
        title: title ?? this.title,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        aspectRatio: aspectRatio ?? this.aspectRatio,
        captureMode: captureMode ?? this.captureMode,
        tracks: tracks ?? this.tracks,
        teleprompterScriptId: teleprompterScriptId ?? this.teleprompterScriptId,
        pipOverlay: pipOverlay ?? this.pipOverlay,
        exportSettings: exportSettings ?? this.exportSettings,
      );

  /// All unique source media URIs/paths referenced across every track.
  Set<String> get referencedSourceUris => {
        for (final track in tracks)
          for (final clip in track.clips) clip.sourceUri,
      };

  /// Longest clip end/duration across tracks in milliseconds.
  int get estimatedDurationMs {
    var maxMs = 0;
    for (final track in tracks) {
      for (final clip in track.clips) {
        final end = clip.timelineOffsetMs + clip.durationMs;
        if (end > maxMs) maxMs = end;
      }
    }
    return maxMs;
  }

  Map<String, Object?> toJson() => {
        'schemaVersion': schemaVersion,
        'id': id,
        'title': title,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'aspectRatio': aspectRatio.name,
        'captureMode': captureMode.name,
        'tracks': tracks.map((track) => track.toJson()).toList(),
        'teleprompterScriptId': teleprompterScriptId,
        'pipOverlay': pipOverlay?.toJson(),
        'exportSettings': exportSettings.toJson(),
      };

  static MediaProject fromJson(Map<String, Object?> json) {
    final rawTracks = json['tracks']! as List<Object?>;
    final rawOverlay = json['pipOverlay'] as Map<String, Object?>?;
    return MediaProject(
      schemaVersion: json['schemaVersion']! as int,
      id: json['id']! as String,
      title: json['title']! as String,
      createdAt: DateTime.parse(json['createdAt']! as String).toUtc(),
      updatedAt: DateTime.parse(json['updatedAt']! as String).toUtc(),
      aspectRatio:
          ProjectAspectRatio.values.byName(json['aspectRatio']! as String),
      captureMode: CaptureMode.values.byName(json['captureMode']! as String),
      tracks: rawTracks
          .map((item) => MediaTrack.fromJson(item! as Map<String, Object?>))
          .toList(),
      teleprompterScriptId: json['teleprompterScriptId'] as String?,
      pipOverlay:
          rawOverlay != null ? PipOverlaySettings.fromJson(rawOverlay) : null,
      exportSettings: ExportSettings.fromJson(
          json['exportSettings']! as Map<String, Object?>),
    );
  }
}
