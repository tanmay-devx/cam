import 'dart:convert';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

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
            padding: const EdgeInsets.all(16),
            itemCount: projects.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final project = projects[index];
              final isFreeze = project.captureMode == CaptureMode.freezeOverlay;
              final primary = _firstClipPath(
                project,
                isFreeze ? TrackRole.freezeFrame : TrackRole.primaryVideo,
              );
              final secondary = _firstClipPath(
                project,
                TrackRole.secondaryVideo,
              );
              final filesExist =
                  primary != null &&
                  secondary != null &&
                  File(primary).existsSync() &&
                  File(secondary).existsSync();
              final overlay = project.pipOverlay;

              return Card(
                color: const Color(0xFF1B1B20),
                child: ListTile(
                  leading: Icon(
                    filesExist
                        ? (isFreeze
                              ? Icons.photo_camera_front
                              : Icons.picture_in_picture_alt)
                        : Icons.broken_image_outlined,
                    color: filesExist
                        ? (isFreeze ? Colors.lightBlueAccent : Colors.amber)
                        : Colors.orangeAccent,
                  ),
                  title: Text(
                    '${project.title} (${project.id})',
                    style: const TextStyle(color: Colors.white),
                  ),
                  subtitle: Text(
                    filesExist
                        ? '${isFreeze ? 'Freeze-frame' : 'Sequential PiP'} • '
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
                              builder: (_) => isFreeze
                                  ? FreezeFrameEditorScreen(
                                      backgroundPhotoPath: primary,
                                      reactionVideoPath: secondary,
                                      existingProject: project,
                                    )
                                  : DualVideoEditorScreen(
                                      primaryVideoPath: primary,
                                      secondaryVideoPath: secondary,
                                      existingProject: project,
                                    ),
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
