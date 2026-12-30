import 'dart:async';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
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
                        onSelected: (_) => unawaited(
                          ref
                              .read(cameraPreferencesProvider.notifier)
                              .setResolution(1080),
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('720p'),
                        selected: prefs.preferredHeight == 720,
                        onSelected: (_) => unawaited(
                          ref
                              .read(cameraPreferencesProvider.notifier)
                              .setResolution(720),
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('30 FPS'),
                        selected: prefs.preferredFps == 30,
                        onSelected: (_) => unawaited(
                          ref
                              .read(cameraPreferencesProvider.notifier)
                              .setFps(30),
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('24 FPS'),
                        selected: prefs.preferredFps == 24,
                        onSelected: (_) => unawaited(
                          ref
                              .read(cameraPreferencesProvider.notifier)
                              .setFps(24),
                        ),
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
          const Card(
            child: ListTile(
              leading: Icon(Icons.verified_user, color: Color(0xFFFFB300)),
              title: Text('Creator Camera v1.0.0'),
              subtitle: Text(
                '100% On-Device • Zero Sign-In • Zero Cloud Required',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
