import 'dart:convert';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../editor/dual_video_editor_screen.dart';

/// Lists offline-persisted [MediaProject] JSON documents so users can reopen them.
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
              final primary = _firstClipPath(project, TrackRole.primaryVideo);
              final secondary =
                  _firstClipPath(project, TrackRole.secondaryVideo);
              final filesExist = primary != null &&
                  secondary != null &&
                  File(primary).existsSync() &&
                  File(secondary).existsSync();
              final overlay = project.pipOverlay;

              return Card(
                color: const Color(0xFF1B1B20),
                child: ListTile(
                  leading: Icon(
                    filesExist
                        ? Icons.picture_in_picture_alt
                        : Icons.broken_image_outlined,
                    color: filesExist ? Colors.amber : Colors.orangeAccent,
                  ),
                  title: Text(
                    '${project.title} (${project.id})',
                    style: const TextStyle(color: Colors.white),
                  ),
                  subtitle: Text(
                    filesExist
                        ? 'Shape: ${overlay?.shape.name ?? 'rectangle'} • '
                            'Scale: ${((overlay?.scale ?? 0.3) * 100).round()}% • '
                            'Audio: ${overlay?.audioSource.name ?? 'both'}'
                        : 'One or more source video files are missing.',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: Colors.white54,
                  ),
                  onTap: filesExist
                      ? () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => DualVideoEditorScreen(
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
