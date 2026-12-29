import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';

class DeviceCapabilitiesScreen extends StatefulWidget {
  const DeviceCapabilitiesScreen({super.key, this._client});

  final CameraEngineClient? _client;

  @override
  State<DeviceCapabilitiesScreen> createState() =>
      _DeviceCapabilitiesScreenState();
}

class _DeviceCapabilitiesScreenState extends State<DeviceCapabilitiesScreen> {
  late final CameraEngineClient _client =
      widget._client ?? CameraEngineClient();
  late Future<DeviceCameraCapabilities> _future;

  @override
  void initState() {
    super.initState();
    _future = _client.getCameraCapabilities();
  }

  void _refresh() {
    setState(() {
      _future = _client.refreshCapabilities();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Device Capabilities'),
        actions: [
          IconButton(
            tooltip: 'Refresh capabilities',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
      body: FutureBuilder<DeviceCameraCapabilities>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 48,
                      color: Colors.red,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Failed to read camera capabilities:\n${snapshot.error}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }

          final caps = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _SummaryCard(caps: caps),
              const SizedBox(height: 12),
              _ConcurrentCard(concurrent: caps.concurrent),
              const SizedBox(height: 16),
              Text(
                'Discovered Cameras (${caps.cameras.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final camera in caps.cameras) ...[
                _CameraCard(camera: camera),
                const SizedBox(height: 8),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.caps});

  final DeviceCameraCapabilities caps;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              caps.deviceModel,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text('Backend: ${caps.backend.name}  •  API ${caps.apiLevel}'),
            const Divider(height: 20),
            _StatusRow('Front camera', caps.hasFrontCamera),
            _StatusRow('Rear camera', caps.hasBackCamera),
            _StatusRow('External camera', caps.hasExternalCamera),
            _StatusRow(
              'True Dual Camera',
              caps.concurrent.supportsTrueDualCamera,
            ),
          ],
        ),
      ),
    );
  }
}

class _ConcurrentCard extends StatelessWidget {
  const _ConcurrentCard({required this.concurrent});

  final ConcurrentCameraCapabilities concurrent;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Concurrent Camera Support',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            _StatusRow('Concurrent IDs reported', concurrent.isSupported),
            _StatusRow(
              'Front + Rear simultaneous',
              concurrent.supportsTrueDualCamera,
            ),
            if (concurrent.reason != null) ...[
              const SizedBox(height: 8),
              Text(
                concurrent.reason!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (concurrent.concurrentGroups.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final group in concurrent.concurrentGroups)
                Text(
                  'Group [${group.cameraIds.join(', ')}] '
                  '${group.includesFrontAndBack ? '(Front + Rear)' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CameraCard extends StatelessWidget {
  const _CameraCard({required this.camera});

  final CameraDeviceInfo camera;

  @override
  Widget build(BuildContext context) {
    final topSizes = camera.outputSizes.take(6).map((s) => s.label).join(', ');
    final fps = camera.fpsRanges.map((r) => r.label).join(', ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Camera ${camera.cameraId} (${camera.lensFacing.name.toUpperCase()})',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              'Hardware: ${camera.hardwareLevel.name.toUpperCase()}  •  '
              'Orientation: ${camera.sensorOrientation}°  •  '
              'Flash: ${camera.hasFlash ? 'Yes' : 'No'}',
            ),
            const SizedBox(height: 6),
            Text('Top resolutions: ${topSizes.isEmpty ? 'None' : topSizes}'),
            const SizedBox(height: 4),
            Text('FPS ranges: ${fps.isEmpty ? 'None' : fps}'),
            if (camera.capabilities.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Capabilities: ${camera.capabilities.join(', ')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow(this.label, this.supported);

  final String label;
  final bool supported;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(
            supported ? Icons.check_circle : Icons.cancel,
            size: 18,
            color: supported ? Colors.green : Colors.orange,
          ),
          const SizedBox(width: 8),
          Text('$label: ${supported ? 'Available' : 'Not available'}'),
        ],
      ),
    );
  }
}
