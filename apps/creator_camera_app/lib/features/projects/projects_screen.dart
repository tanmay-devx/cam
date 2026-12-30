import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../../app/app_providers.dart';
import '../ai_studio/caption_editor_screen.dart';
import '../editor/dual_photo_editor_screen.dart';
import '../editor/dual_video_editor_screen.dart';
import '../editor/freeze_frame_editor_screen.dart';

/// Upgraded offline Project Library (Milestone C):
/// - Search by title or ID
/// - Filter by mode (`All`, `Sequential`, `Freeze-frame`, `Dual Photo`)
/// - Sort by modified date, created date, or title
/// - Rename, Duplicate, and Safe Delete (with optional unused media cleanup)
/// - Video/photo thumbnails, duration metadata, missing-file checks, and 2-Clip Import
class ProjectsScreen extends ConsumerStatefulWidget {
  const ProjectsScreen({super.key, this.client});

  final CameraEngineClient? client;

  @override
  ConsumerState<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends ConsumerState<ProjectsScreen> {
  late final CameraEngineClient _client =
      widget.client ?? ref.read(cameraEngineClientProvider);
  final TextEditingController _searchController = TextEditingController();
  final Map<String, VideoMetadata> _thumbMetaCache = {};

  String _search = '';
  ProjectModeFilter _filter = ProjectModeFilter.all;
  ProjectSortOrder _sort = ProjectSortOrder.modifiedDesc;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _thumbMetaCache.clear();
    await ref.read(projectsProvider.notifier).refresh();
  }

  String? _firstClipPath(MediaProject project, TrackRole role) {
    for (final track in project.tracks) {
      if (track.role == role && track.clips.isNotEmpty) {
        return track.clips.first.sourceUri;
      }
    }
    return null;
  }

  bool _mediaExists(String path) =>
      path.startsWith('content://') || File(path).existsSync();

  Future<VideoMetadata?> _loadVideoMeta(String path) async {
    if (_thumbMetaCache.containsKey(path)) return _thumbMetaCache[path];
    try {
      final meta = await _client.getVideoMetadata(path);
      _thumbMetaCache[path] = meta;
      return meta;
    } catch (_) {
      return null;
    }
  }

  Future<void> _renameProject(MediaProject project) async {
    final controller = TextEditingController(text: project.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename Project'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Project title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newTitle == null || newTitle.isEmpty) return;
    await ref.read(projectsProvider.notifier).renameProject(project, newTitle);
  }

  Future<void> _exportProjectBackup(MediaProject project) async {
    try {
      await _client.shareTextFile(
        '${project.id}.creator.json',
        const JsonEncoder.withIndent('  ').convert(project.toJson()),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Backup export failed: $e')));
    }
  }

  Future<void> _importProjectBackup() async {
    try {
      final raw = await _client.pickTextFileContent();
      if (!mounted || raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, Object?>;
      final imported = MediaProject.fromJson(decoded);
      await _client.saveProjectJson(imported.id, jsonEncode(imported.toJson()));
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Restored project "${imported.title}".')),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Invalid backup JSON: $e')));
    }
  }

  Future<void> _duplicateProject(MediaProject project) async {
    await ref.read(projectsProvider.notifier).duplicateProject(project);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Project duplicated.')));
  }

  Future<void> _deleteProject(
    MediaProject project,
    List<MediaProject> allProjects,
  ) async {
    final orphans = ProjectCatalog.unreferencedMediaOnDelete(
      deleted: project,
      remaining: allProjects,
    );
    var deleteUnused = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Delete project?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Delete "${project.title}" from your projects library.'),
              if (orphans.isNotEmpty) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: deleteUnused,
                  onChanged: (v) =>
                      setDialogState(() => deleteUnused = v ?? false),
                  title: Text(
                    'Also delete ${orphans.length} unused media file(s)',
                    style: const TextStyle(fontSize: 13),
                  ),
                  subtitle: const Text(
                    'Files used by other projects are never deleted.',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    final removedFiles = await ref
        .read(projectsProvider.notifier)
        .deleteProjectSafely(project, deleteUnusedMedia: deleteUnused);
    await ref.read(capturedMediaProvider.notifier).refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            removedFiles > 0
                ? 'Deleted project and $removedFiles unused media file(s).'
                : 'Deleted project (source media kept safe).',
          ),
        ),
      );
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
    await _reload();
  }

  String _formatDuration(int ms) {
    if (ms <= 0) return '';
    final total = (ms / 1000).floor();
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return ' • $m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final projectsAsync = ref.watch(projectsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Projects'),
        actions: [
          PopupMenuButton<ProjectSortOrder>(
            tooltip: 'Sort projects',
            icon: const Icon(Icons.sort),
            initialValue: _sort,
            onSelected: (value) => setState(() => _sort = value),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: ProjectSortOrder.modifiedDesc,
                child: Text('Recently Modified'),
              ),
              PopupMenuItem(
                value: ProjectSortOrder.createdDesc,
                child: Text('Recently Created'),
              ),
              PopupMenuItem(
                value: ProjectSortOrder.titleAsc,
                child: Text('Title (A–Z)'),
              ),
            ],
          ),
          IconButton(
            tooltip: 'Import project backup (.json)',
            icon: const Icon(Icons.restore_page),
            onPressed: _importProjectBackup,
          ),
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
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _search = v),
              decoration: InputDecoration(
                hintText: 'Search projects...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _search = '');
                        },
                      )
                    : null,
                isDense: true,
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _filterChip('All', ProjectModeFilter.all),
                const SizedBox(width: 8),
                _filterChip('Sequential', ProjectModeFilter.sequential),
                const SizedBox(width: 8),
                _filterChip('Freeze-frame', ProjectModeFilter.freezeFrame),
                const SizedBox(width: 8),
                _filterChip('Dual Photo', ProjectModeFilter.dualPhoto),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: projectsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(
                child: Text(
                  'Failed to load projects: $err',
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ),
              data: (allProjects) {
                final visible = ProjectCatalog.query(
                  allProjects,
                  search: _search,
                  filter: _filter,
                  sort: _sort,
                );
                if (visible.isEmpty) {
                  return Center(
                    child: Text(
                      allProjects.isEmpty
                          ? 'No saved projects yet.'
                          : 'No projects match your filter.',
                      style: const TextStyle(color: Color(0xFFB4B4C2)),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final project = visible[index];
                      return _buildProjectCard(project, allProjects);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, ProjectModeFilter value) {
    return ChoiceChip(
      label: Text(label),
      selected: _filter == value,
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  Widget _buildProjectCard(
    MediaProject project,
    List<MediaProject> allProjects,
  ) {
    final isDualPhoto = ProjectCatalog.isDualPhotoProject(project);
    final isFreeze =
        !isDualPhoto && project.captureMode == CaptureMode.freezeOverlay;
    final primary = _firstClipPath(
      project,
      (isFreeze || isDualPhoto) ? TrackRole.freezeFrame : TrackRole.primaryVideo,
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
    final durationText = _formatDuration(project.estimatedDurationMs);

    return Card(
      child: ListTile(
        leading: _ProjectThumb(
          primaryPath: primary,
          isPhoto: isDualPhoto || isFreeze,
          filesExist: filesExist,
          loadVideoMeta: _loadVideoMeta,
        ),
        title: Text(
          project.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          filesExist
              ? '${isDualPhoto ? 'Dual Photo' : (isFreeze ? 'Freeze-frame' : 'Sequential PiP')}$durationText • '
                    '${overlay?.shape.name ?? 'rectangle'}'
              : 'Missing source file(s)',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: filesExist ? const Color(0xFFB4B4C2) : Colors.orangeAccent,
            fontSize: 12,
          ),
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (action) {
            if (action == 'rename') {
              unawaited(_renameProject(project));
            } else if (action == 'duplicate') {
              unawaited(_duplicateProject(project));
            } else if (action == 'captions') {
              unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        CaptionEditorScreen(initialProject: project),
                  ),
                ),
              );
            } else if (action == 'backup') {
              unawaited(_exportProjectBackup(project));
            } else if (action == 'delete') {
              unawaited(_deleteProject(project, allProjects));
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'rename', child: Text('Rename')),
            const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
            if (!isDualPhoto)
              const PopupMenuItem(
                value: 'captions',
                child: Text('Captions (.srt)'),
              ),
            const PopupMenuItem(
              value: 'backup',
              child: Text('Export Backup (.json)'),
            ),
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
        onTap: filesExist
            ? () async {
                await Navigator.of(context).push(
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
                await _reload();
              }
            : null,
      ),
    );
  }
}

class _ProjectThumb extends StatelessWidget {
  const _ProjectThumb({
    required this.primaryPath,
    required this.isPhoto,
    required this.filesExist,
    required this.loadVideoMeta,
  });

  final String? primaryPath;
  final bool isPhoto;
  final bool filesExist;
  final Future<VideoMetadata?> Function(String path) loadVideoMeta;

  @override
  Widget build(BuildContext context) {
    const boxSize = 48.0;
    if (!filesExist || primaryPath == null) {
      return Container(
        width: boxSize,
        height: boxSize,
        decoration: BoxDecoration(
          color: const Color(0xFF22222B),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          Icons.broken_image_outlined,
          color: Colors.orangeAccent,
        ),
      );
    }

    if (isPhoto) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.file(
          File(primaryPath!),
          width: boxSize,
          height: boxSize,
          fit: BoxFit.cover,
          cacheWidth: 160,
          errorBuilder: (_, _, _) => const SizedBox(
            width: boxSize,
            height: boxSize,
            child: Icon(Icons.image, color: Colors.amber),
          ),
        ),
      );
    }

    return FutureBuilder<VideoMetadata?>(
      future: loadVideoMeta(primaryPath!),
      builder: (context, snapshot) {
        final thumb = snapshot.data?.thumbnailPath;
        if (thumb != null && File(thumb).existsSync()) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.file(
              File(thumb),
              width: boxSize,
              height: boxSize,
              fit: BoxFit.cover,
              cacheWidth: 160,
            ),
          );
        }
        return Container(
          width: boxSize,
          height: boxSize,
          decoration: BoxDecoration(
            color: const Color(0xFF22222B),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.picture_in_picture_alt,
            color: Color(0xFFFFB300),
          ),
        );
      },
    );
  }
}
