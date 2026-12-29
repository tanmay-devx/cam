import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../../app/app_providers.dart';
import '../capture/dual_photo_studio_screen.dart';
import '../capture/freeze_frame_studio_screen.dart';
import '../capture/sequential_studio_screen.dart';
import '../editor/dual_photo_editor_screen.dart';
import '../editor/dual_video_editor_screen.dart';
import '../editor/freeze_frame_editor_screen.dart';
import '../gallery/gallery_screen.dart';
import '../teleprompter/teleprompter_scripts_screen.dart';

/// Milestone C Creator Studio dashboard (Tab 0).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _openStudio(
    BuildContext context,
    WidgetRef ref,
    Widget screen,
  ) async {
    final client = ref.read(cameraEngineClientProvider);
    await client.setVolumeShutterEnabled(false);
    await client.stopPreview();
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    await ref.read(projectsProvider.notifier).refresh();
    await ref.read(capturedMediaProvider.notifier).refresh();
  }

  void _openProject(BuildContext context, MediaProject project) {
    final isDualPhoto = ProjectCatalog.isDualPhotoProject(project);
    final isFreeze =
        !isDualPhoto && project.captureMode == CaptureMode.freezeOverlay;
    final primary = _firstPath(
      project,
      (isFreeze || isDualPhoto) ? TrackRole.freezeFrame : TrackRole.primaryVideo,
    );
    final secondary = _firstPath(
      project,
      isDualPhoto ? TrackRole.overlay : TrackRole.secondaryVideo,
    );
    if (primary == null || secondary == null) return;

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

  String? _firstPath(MediaProject project, TrackRole role) {
    for (final track in project.tracks) {
      if (track.role == role && track.clips.isNotEmpty) {
        return track.clips.first.sourceUri;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectsAsync = ref.watch(projectsProvider);
    final mediaAsync = ref.watch(capturedMediaProvider);
    final showOnboarding = ref.watch(showOnboardingCardProvider);

    final projects = projectsAsync.valueOrNull ?? const <MediaProject>[];
    final media = mediaAsync.valueOrNull ?? const <CapturedMediaItem>[];
    final totalMb = (media.fold<int>(0, (s, e) => s + e.sizeBytes) /
            (1024 * 1024))
        .toStringAsFixed(1);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Creator Studio'),
        actions: [
          IconButton(
            tooltip: 'Gallery',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const GalleryScreen()),
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            ref.read(projectsProvider.notifier).refresh(),
            ref.read(capturedMediaProvider.notifier).refresh(),
          ]);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (showOnboarding)
              Card(
                color: const Color(0xFF1D1A12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome, color: Color(0xFFFFB300)),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Offline-first studio ready: shoot in Camera, mix dual clips in Projects, or load a Teleprompter script.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Dismiss',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => ref
                            .read(showOnboardingCardProvider.notifier)
                            .state = false,
                      ),
                    ],
                  ),
                ),
              ),
            if (showOnboarding) const SizedBox(height: 12),
            // Storage & project stats bar
            Row(
              children: [
                Expanded(
                  child: _StatCard(
                    icon: Icons.folder_special,
                    label: 'Projects',
                    value: '${projects.length}',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatCard(
                    icon: Icons.perm_media,
                    label: 'Media',
                    value: '${media.length} ($totalMb MB)',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              'Quick Capture & Modes',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 2.1,
              children: [
                _ShortcutCard(
                  icon: Icons.camera_alt,
                  label: 'Camera Studio',
                  subtitle: 'Photo & Video',
                  color: const Color(0xFFFFB300),
                  onTap: () => context.go('/camera'),
                ),
                _ShortcutCard(
                  icon: Icons.switch_video,
                  label: 'Sequential Video',
                  subtitle: 'Rear → Front PiP',
                  color: Colors.amberAccent,
                  onTap: () => _openStudio(
                    context,
                    ref,
                    const SequentialStudioScreen(),
                  ),
                ),
                _ShortcutCard(
                  icon: Icons.burst_mode,
                  label: 'Dual Photo',
                  subtitle: 'BeReal-style JPEG',
                  color: Colors.greenAccent,
                  onTap: () => _openStudio(
                    context,
                    ref,
                    const DualPhotoStudioScreen(),
                  ),
                ),
                _ShortcutCard(
                  icon: Icons.photo_camera_front,
                  label: 'Freeze-Frame',
                  subtitle: 'Photo + Reaction',
                  color: Colors.lightBlueAccent,
                  onTap: () => _openStudio(
                    context,
                    ref,
                    const FreezeFrameStudioScreen(),
                  ),
                ),
                _ShortcutCard(
                  icon: Icons.subtitles,
                  label: 'Teleprompter',
                  subtitle: 'Manage Scripts',
                  color: Colors.orangeAccent,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TeleprompterScriptsScreen(),
                      ),
                    );
                  },
                ),
                _ShortcutCard(
                  icon: Icons.video_library,
                  label: 'Dual Clip Editor',
                  subtitle: 'Import 2 MP4s',
                  color: Colors.tealAccent,
                  onTap: () => context.go('/projects'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Text(
                  'Continue Editing',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => context.go('/projects'),
                  child: const Text('See All'),
                ),
              ],
            ),
            if (projects.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No saved projects yet. Record a Sequential Video, Dual Photo, or Freeze-Frame clip to start editing.',
                    style: TextStyle(color: Color(0xFFB4B4C2)),
                  ),
                ),
              )
            else
              for (final project in projects.take(3)) ...[
                _RecentProjectTile(
                  project: project,
                  onTap: () => _openProject(context, project),
                ),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFFFFB300), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShortcutCard extends StatelessWidget {
  const _ShortcutCard({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentProjectTile extends StatelessWidget {
  const _RecentProjectTile({required this.project, required this.onTap});

  final MediaProject project;
  final VoidCallback onTap;

  bool _allExist(MediaProject p) {
    for (final uri in p.referencedSourceUris) {
      if (!uri.startsWith('content://') && !File(uri).existsSync()) {
        return false;
      }
    }
    return p.referencedSourceUris.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final ready = _allExist(project);
    return Card(
      child: ListTile(
        leading: Icon(
          ready ? Icons.play_circle_outline : Icons.broken_image_outlined,
          color: ready ? const Color(0xFFFFB300) : Colors.orangeAccent,
        ),
        title: Text(project.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          ready ? 'Tap to continue editing' : 'Missing source file(s)',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: ready ? onTap : null,
      ),
    );
  }
}
