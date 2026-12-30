import 'package:camera_engine/camera_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../ai_studio/creator_api_client.dart';
import '../gallery/gallery_screen.dart';
import 'device_capabilities_screen.dart';

/// App settings screen (Tab 4): quality defaults, capabilities, storage, permissions.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(cameraPreferencesProvider);
    final mediaAsync = ref.watch(capturedMediaProvider);
    final media = mediaAsync.valueOrNull ?? const <CapturedMediaItem>[];
    final totalMb = (media.fold<int>(0, (s, e) => s + e.sizeBytes) /
            (1024 * 1024))
        .toStringAsFixed(1);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Camera Hardware & Quality',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.perm_device_information,
                color: Color(0xFFFFB300),
              ),
              title: const Text('Device Capabilities'),
              subtitle: const Text(
                'Inspect real Camera2 sensors, FPS, resolutions, and dual-cam status.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DeviceCapabilitiesScreen(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Default Capture Resolution & FPS',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('1080p'),
                        selected: prefs.preferredHeight == 1080,
                        onSelected: (_) => ref
                            .read(cameraPreferencesProvider.notifier)
                            .state = prefs.copyWith(preferredHeight: 1080),
                      ),
                      ChoiceChip(
                        label: const Text('720p'),
                        selected: prefs.preferredHeight == 720,
                        onSelected: (_) => ref
                            .read(cameraPreferencesProvider.notifier)
                            .state = prefs.copyWith(preferredHeight: 720),
                      ),
                      ChoiceChip(
                        label: const Text('30 FPS'),
                        selected: prefs.preferredFps == 30,
                        onSelected: (_) => ref
                            .read(cameraPreferencesProvider.notifier)
                            .state = prefs.copyWith(preferredFps: 30),
                      ),
                      ChoiceChip(
                        label: const Text('24 FPS'),
                        selected: prefs.preferredFps == 24,
                        onSelected: (_) => ref
                            .read(cameraPreferencesProvider.notifier)
                            .state = prefs.copyWith(preferredFps: 24),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Storage & Permissions',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.storage, color: Color(0xFFFFB300)),
              title: const Text('Local Media Storage'),
              subtitle: Text('${media.length} captured items • $totalMb MB'),
              trailing: TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const GalleryScreen(),
                    ),
                  );
                },
                child: const Text('Open Gallery'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.security, color: Color(0xFFFFB300)),
              title: const Text('Camera & Microphone Permissions'),
              subtitle: const Text('Check or re-request runtime permissions'),
              onTap: () async {
                final client = ref.read(cameraEngineClientProvider);
                final status = await client.requestPermissions();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        'Camera: ${status.cameraGranted ? 'Granted' : 'Denied'} • '
                        'Mic: ${status.microphoneGranted ? 'Granted' : 'Denied'}',
                      ),
                    ),
                  );
              },
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Cloud Backend & AI Server',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_sync, color: Color(0xFFFFB300)),
              title: const Text('NestJS Backend URL'),
              subtitle: Text(ref.watch(backendSettingsProvider).baseUrl),
              trailing: const Icon(Icons.edit),
              onTap: () async {
                final cfg = ref.read(backendSettingsProvider);
                final ctrl = TextEditingController(text: cfg.baseUrl);
                final next = await showDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Backend API URL'),
                    content: TextField(
                      controller: ctrl,
                      decoration: const InputDecoration(
                        hintText: 'http://127.0.0.1:3000/api/v1',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () =>
                            Navigator.of(ctx).pop(ctrl.text.trim()),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                ctrl.dispose();
                if (next != null && next.isNotEmpty) {
                  ref.read(backendSettingsProvider.notifier).state = cfg
                      .copyWith(baseUrl: next);
                }
              },
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.health_and_safety, color: Color(0xFFFFB300)),
              title: const Text('Test Backend Connection'),
              subtitle: const Text('Verify Postgres, Redis & AI provider keys'),
              onTap: () async {
                final cfg = ref.read(backendSettingsProvider);
                final report = await CreatorApiClient(
                  baseUrl: cfg.baseUrl,
                  bearerToken: cfg.bearerToken,
                  devUserId: cfg.devUserId,
                ).checkHealth();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        report.reachable
                            ? 'Online — DB: ${report.database}, Redis: ${report.redis}, AI Scripts: ${report.aiScriptConfigured}, Whisper: ${report.aiCaptionsConfigured}'
                            : 'Unreachable: ${report.errorMessage}',
                      ),
                    ),
                  );
              },
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.palette, color: Color(0xFFFFB300)),
              title: const Text('Creator Camera v1.0.0'),
              subtitle: const Text(
                'Dark-first offline-first Creator Studio (Android Camera2 + Media3)',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
