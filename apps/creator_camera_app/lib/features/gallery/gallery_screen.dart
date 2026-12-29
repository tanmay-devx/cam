import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/projects_screen.dart';
import 'video_player_screen.dart';

/// Displays real photos and videos captured or exported by Creator Camera.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key, this._client});

  final CameraEngineClient? _client;

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  late final CameraEngineClient _client =
      widget._client ?? CameraEngineClient();
  late Future<List<CapturedMediaItem>> _itemsFuture;
  final Map<String, VideoMetadata> _videoMetaCache = {};

  @override
  void initState() {
    super.initState();
    _itemsFuture = _client.listCapturedMedia();
  }

  void _reload() {
    _videoMetaCache.clear();
    setState(() {
      _itemsFuture = _client.listCapturedMedia();
    });
  }

  Future<VideoMetadata?> _loadVideoMeta(String path) async {
    if (_videoMetaCache.containsKey(path)) return _videoMetaCache[path];
    try {
      final meta = await _client.getVideoMetadata(path);
      _videoMetaCache[path] = meta;
      return meta;
    } catch (_) {
      return null;
    }
  }

  String _formatDuration(int ms) {
    final total = (ms / 1000).floor();
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Gallery'),
        actions: [
          IconButton(
            tooltip: 'Saved Projects',
            icon: const Icon(Icons.folder_open),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ProjectsScreen()),
              );
            },
          ),
          IconButton(
            tooltip: 'Refresh gallery',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<List<CapturedMediaItem>>(
        future: _itemsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Failed to load media: ${snapshot.error}',
                  style: const TextStyle(color: Colors.redAccent),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final items = snapshot.data ?? const <CapturedMediaItem>[];
          if (items.isEmpty) {
            return const Center(
              child: Text(
                'No photos or videos captured yet.',
                style: TextStyle(color: Colors.white70),
              ),
            );
          }

          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final isVideo = item.type == CapturedMediaType.video;
              return GestureDetector(
                onTap: () => isVideo
                    ? _openVideo(item)
                    : _showPhotoDetails(context, item),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: isVideo
                      ? _buildVideoTile(item)
                      : Image.file(
                          File(item.path),
                          fit: BoxFit.cover,
                          cacheWidth: 360,
                          errorBuilder: (_, _, _) => const ColoredBox(
                            color: Color(0xFF1F1F24),
                            child: Icon(
                              Icons.broken_image,
                              color: Colors.white54,
                            ),
                          ),
                        ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildVideoTile(CapturedMediaItem item) {
    return FutureBuilder<VideoMetadata?>(
      future: _loadVideoMeta(item.path),
      builder: (context, snapshot) {
        final meta = snapshot.data;
        final thumb = meta?.thumbnailPath;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (thumb != null && File(thumb).existsSync())
              Image.file(File(thumb), fit: BoxFit.cover)
            else
              const ColoredBox(
                color: Color(0xFF1F1F24),
                child: Center(
                  child: Icon(Icons.videocam, color: Colors.white70, size: 32),
                ),
              ),
            const Positioned(
              right: 6,
              top: 6,
              child: Icon(
                Icons.play_circle_fill,
                color: Colors.white,
                size: 20,
              ),
            ),
            if (meta != null && meta.durationMs > 0)
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _formatDuration(meta.durationMs),
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _openVideo(CapturedMediaItem item) async {
    final deleted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => VideoPlayerScreen(
          path: item.path,
          title: item.path.split('/').last,
        ),
      ),
    );
    if (deleted == true) _reload();
  }

  void _showPhotoDetails(BuildContext context, CapturedMediaItem item) {
    final kb = (item.sizeBytes / 1024).toStringAsFixed(1);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1B20),
        title: const Text(
          'Captured Photo',
          style: TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File(item.path),
                  height: 240,
                  cacheWidth: 720,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Text(
                    'Photo file missing.',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ),
            ),
            Text('Size: $kb KB', style: const TextStyle(color: Colors.white70)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await _client.shareMedia(item.path);
            },
            child: const Text('Share'),
          ),
          TextButton(
            onPressed: () async {
              await _client.deleteMedia(item.path);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              _reload();
            },
            child: const Text('Delete'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
