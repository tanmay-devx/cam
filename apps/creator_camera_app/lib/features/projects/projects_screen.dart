import 'dart:convert';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../editor/dual_photo_editor_screen.dart';
import '../editor/dual_video_editor_screen.dart';
import '../editor/freeze_frame_editor_screen.dart';

/// Lists offline-persisted [MediaProject] JSON documents (Sequential PiP and
/// Freeze-frame + Live Reaction) with safe project-only deletion.
class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key, this._client});

  final CameraEngineClient? _client;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  late final CameraEngineClient _client =
      widget._client ?? CameraEngineClient();
  late Future<List<MediaProject>> _projectsFuture;

  @override
  void initState() {
    super.initState();
    _projectsFuture = _loadProjects();
  }

  Future<List<MediaProject>> _loadProjects() async {
    final rawDocs = await _client.loadAllProjectsJson();
    final projects = <MediaProject>[];
    for (final raw in rawDocs) {
      try {
        final decoded = jsonDecode(raw) as Map<String, Object?>;
        projects.add(MediaProject.fromJson(decoded));
      } catch (_) {
        // Skip malformed or legacy JSON files safely.
      }
    }
    return projects;
  }

  void _reload() {
    setState(() {
      _projectsFuture = _loadProjects();
    });
  }

  String? _firstClipPath(MediaProject project, TrackRole role) {
    for (final track in project.tracks) {
      if (track.role == role && track.clips.isNotEmpty) {
        return track.clips.first.sourceUri;
      }
    }
    return null;
  }

  Future<void> _deleteProject(MediaProject project) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1B20),
        title: const Text('Remove project?'),
        content: const Text(
          'Removes only this project file. Original photos and videos remain safe in storage.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _client.deleteProjectJson(project.id);
    _reload();
  }

  Future<void> _importTwoVideos() async {
    String? clip1;
    String? clip2;

    final ready = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: const Color(0xFF16161C),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Import 2 Videos (PiP / Split-Screen)',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 14),
                Card(
                  child: ListTile(
                    leading: Icon(
                      clip1 != null ? Icons.check_circle : Icons.looks_one,
                      color: clip1 != null ? Colors.green : Colors.amber,
                    ),
                    title: const Text('Clip 1 (Background / Top)'),
                    subtitle: Text(
                      clip1 == null
                          ? 'Tap to choose MP4'
                          : Uri.decodeFull(clip1!.split('/').last),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () async {
                      final picked = await _client.pickVideoFile();
                      if (picked != null) {
                        setSheetState(() => clip1 = picked);
                      }
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: Icon(
                      clip2 != null ? Icons.check_circle : Icons.looks_two,
                      color: clip2 != null ? Colors.green : Colors.amber,
                    ),
                    title: const Text('Clip 2 (Overlay / Bottom)'),
                    subtitle: Text(
                      clip2 == null
                          ? 'Tap to choose MP4'
                          : Uri.decodeFull(clip2!.split('/').last),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () async {
                      final picked = await _client.pickVideoFile();
                      if (picked != null) {
                        setSheetState(() => clip2 = picked);
                      }
                    },
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: (clip1 != null && clip2 != null)
                      ? () => Navigator.of(sheetContext).pop(true)
                      : null,
                  icon: const Icon(Icons.movie_edit),
                  label: const Text('Open Dual Video Editor'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (ready != true || clip1 == null || clip2 == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DualVideoEditorScreen(
          primaryVideoPath: clip1!,
          secondaryVideoPath: clip2!,
        ),
      ),
    );
    _reload();
  }

  bool _mediaExists(String path) =>
      path.startsWith('content://') || File(path).existsSync();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Saved Projects'),
        actions: [
          IconButton(
            tooltip: 'Refresh projects',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importTwoVideos,
        icon: const Icon(Icons.video_library),
        label: const Text('Import 2 Videos'),
      ),
      body: FutureBuilder<List<MediaProject>>(
        future: _projectsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Failed to load projects: ${snapshot.error}',
                style: const TextStyle(color: Colors.redAccent),
              ),
            );
          }
          final projects = snapshot.data ?? const <MediaProject>[];
          if (projects.isEmpty) {
            return const Center(
              child: Text(
                'No saved projects yet.',
                style: TextStyle(color: Colors.white70),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            itemCount: projects.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final project = projects[index];
              final isDualPhoto = project.title.startsWith('Dual Photo');
              final isFreeze = !isDualPhoto &&
                  project.captureMode == CaptureMode.freezeOverlay;
              final primary = _firstClipPath(
                project,
                (isFreeze || isDualPhoto)
                    ? TrackRole.freezeFrame
                    : TrackRole.primaryVideo,
              );
              final secondary = _firstClipPath(
                project,
                isDualPhoto ? TrackRole.overlay : TrackRole.secondaryVideo,
              );
              final filesExist =
                  primary != null &&
                  secondary != null &&
                  _mediaExists(primary) &&
                  _mediaExists(secondary);
              final overlay = project.pipOverlay;

              return Card(
                color: const Color(0xFF1B1B20),
                child: ListTile(
                  leading: Icon(
                    filesExist
                        ? (isDualPhoto
                              ? Icons.burst_mode
                              : (isFreeze
                                    ? Icons.photo_camera_front
                                    : Icons.picture_in_picture_alt))
                        : Icons.broken_image_outlined,
                    color: filesExist
                        ? (isDualPhoto
                              ? Colors.greenAccent
                              : (isFreeze
                                    ? Colors.lightBlueAccent
                                    : Colors.amber))
                        : Colors.orangeAccent,
                  ),
                  title: Text(
                    '${project.title} (${project.id})',
                    style: const TextStyle(color: Colors.white),
                  ),
                  subtitle: Text(
                    filesExist
                        ? '${isDualPhoto ? 'Dual Photo' : (isFreeze ? 'Freeze-frame' : 'Sequential PiP')} • '
                              'Shape: ${overlay?.shape.name ?? 'rectangle'} • '
                              'Scale: ${((overlay?.scale ?? 0.3) * 100).round()}%'
                        : 'One or more source media files are missing.',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove project',
                    icon: const Icon(
                      Icons.delete_outline,
                      color: Colors.white54,
                    ),
                    onPressed: () => _deleteProject(project),
                  ),
                  onTap: filesExist
                      ? () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => isDualPhoto
                                  ? DualPhotoEditorScreen(
                                      rearPhotoPath: primary,
                                      frontPhotoPath: secondary,
                                      existingProject: project,
                                    )
                                  : (isFreeze
                                        ? FreezeFrameEditorScreen(
                                            backgroundPhotoPath: primary,
                                            reactionVideoPath: secondary,
                                            existingProject: project,
                                          )
                                        : DualVideoEditorScreen(
                                            primaryVideoPath: primary,
                                            secondaryVideoPath: secondary,
                                            existingProject: project,
                                          )),
                            ),
                          );
                        }
                      : null,
                ),
              );
            },
          );
        },
      ),
    );
  }
}
