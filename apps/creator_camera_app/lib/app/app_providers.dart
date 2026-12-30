import 'dart:convert';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_model/project_model.dart';

/// Shared singleton [CameraEngineClient] provider.
final cameraEngineClientProvider = Provider<CameraEngineClient>(
  (ref) => CameraEngineClient(),
);

/// Currently active bottom navigation tab index (`1` = Camera).
final activeTabIndexProvider = StateProvider<int>((ref) => 1);

/// Controls whether the first-run creator quick-start card is shown on Home.
final showOnboardingCardProvider = StateProvider<bool>((ref) => true);

/// Default camera capture preferences shared between Settings and Camera Studio.
final class CameraPreferences {
  const CameraPreferences({
    this.preferredHeight = 1080,
    this.preferredFps = 30,
  });

  final int preferredHeight;
  final int preferredFps;

  CameraPreferences copyWith({int? preferredHeight, int? preferredFps}) =>
      CameraPreferences(
        preferredHeight: preferredHeight ?? this.preferredHeight,
        preferredFps: preferredFps ?? this.preferredFps,
      );
}

final cameraPreferencesProvider = StateProvider<CameraPreferences>(
  (ref) => const CameraPreferences(),
);

/// Configurable Milestone H NestJS backend connection settings.
final class BackendSettings {
  const BackendSettings({
    this.baseUrl = 'http://127.0.0.1:3000/api/v1',
    this.bearerToken = '',
    this.devUserId = 'local-creator-dev',
  });

  final String baseUrl;
  final String bearerToken;
  final String devUserId;

  BackendSettings copyWith({
    String? baseUrl,
    String? bearerToken,
    String? devUserId,
  }) =>
      BackendSettings(
        baseUrl: baseUrl ?? this.baseUrl,
        bearerToken: bearerToken ?? this.bearerToken,
        devUserId: devUserId ?? this.devUserId,
      );
}

final backendSettingsProvider = StateProvider<BackendSettings>(
  (ref) => const BackendSettings(),
);

/// Reactive repository of offline [MediaProject] JSON documents.
final projectsProvider =
    AsyncNotifierProvider<ProjectsNotifier, List<MediaProject>>(
  ProjectsNotifier.new,
);

class ProjectsNotifier extends AsyncNotifier<List<MediaProject>> {
  @override
  Future<List<MediaProject>> build() => _fetch();

  Future<List<MediaProject>> _fetch() async {
    final client = ref.read(cameraEngineClientProvider);
    final rawDocs = await client.loadAllProjectsJson();
    final projects = <MediaProject>[];
    for (final raw in rawDocs) {
      try {
        final decoded = jsonDecode(raw) as Map<String, Object?>;
        projects.add(MediaProject.fromJson(decoded));
      } catch (_) {
        // Skip corrupted legacy JSON safely.
      }
    }
    return projects;
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(_fetch);
  }

  Future<void> renameProject(MediaProject project, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final client = ref.read(cameraEngineClientProvider);
    final updated = project.copyWith(
      title: trimmed,
      updatedAt: DateTime.now().toUtc(),
    );
    await client.saveProjectJson(updated.id, jsonEncode(updated.toJson()));
    await refresh();
  }

  Future<void> duplicateProject(MediaProject project) async {
    final client = ref.read(cameraEngineClientProvider);
    final now = DateTime.now().toUtc();
    final copy = ProjectCatalog.duplicate(
      project,
      newId: 'copy_${now.millisecondsSinceEpoch}',
      now: now,
    );
    await client.saveProjectJson(copy.id, jsonEncode(copy.toJson()));
    await refresh();
  }

  /// Deletes [project] safely and optionally cleans up unreferenced local files.
  Future<int> deleteProjectSafely(
    MediaProject project, {
    bool deleteUnusedMedia = false,
  }) async {
    final client = ref.read(cameraEngineClientProvider);
    final current = state.valueOrNull ?? await _fetch();
    var removedMedia = 0;

    if (deleteUnusedMedia) {
      final orphans = ProjectCatalog.unreferencedMediaOnDelete(
        deleted: project,
        remaining: current,
      );
      for (final uri in orphans) {
        if (!uri.startsWith('content://') && File(uri).existsSync()) {
          final ok = await client.deleteMedia(uri);
          if (ok) removedMedia += 1;
        }
      }
    }

    await client.deleteProjectJson(project.id);
    await refresh();
    return removedMedia;
  }
}

/// Reactive list of captured photos & videos stored by Creator Camera.
final capturedMediaProvider =
    AsyncNotifierProvider<CapturedMediaNotifier, List<CapturedMediaItem>>(
  CapturedMediaNotifier.new,
);

class CapturedMediaNotifier extends AsyncNotifier<List<CapturedMediaItem>> {
  @override
  Future<List<CapturedMediaItem>> build() {
    final client = ref.read(cameraEngineClientProvider);
    return client.listCapturedMedia();
  }

  Future<void> refresh() async {
    final client = ref.read(cameraEngineClientProvider);
    state = const AsyncLoading();
    state = await AsyncValue.guard(client.listCapturedMedia);
  }
}
