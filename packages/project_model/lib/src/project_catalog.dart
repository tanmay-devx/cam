import 'media_project.dart';

/// Filter options for browsing saved [MediaProject]s.
enum ProjectModeFilter {
  all,
  sequential,
  freezeFrame,
  dualPhoto,
}

/// Sort order for saved [MediaProject]s.
enum ProjectSortOrder {
  modifiedDesc,
  createdDesc,
  titleAsc,
}

/// Pure Dart helper for searching, filtering, sorting, duplicating, and
/// computing orphaned media files across a list of [MediaProject]s.
final class ProjectCatalog {
  const ProjectCatalog._();

  static bool isDualPhotoProject(MediaProject project) =>
      project.title.startsWith('Dual Photo');

  static List<MediaProject> query(
    List<MediaProject> projects, {
    String search = '',
    ProjectModeFilter filter = ProjectModeFilter.all,
    ProjectSortOrder sort = ProjectSortOrder.modifiedDesc,
  }) {
    final q = search.trim().toLowerCase();
    final filtered = projects.where((project) {
      final matchesFilter = switch (filter) {
        ProjectModeFilter.all => true,
        ProjectModeFilter.dualPhoto => isDualPhotoProject(project),
        ProjectModeFilter.freezeFrame =>
          !isDualPhotoProject(project) &&
              project.captureMode == CaptureMode.freezeOverlay,
        ProjectModeFilter.sequential =>
          project.captureMode == CaptureMode.sequential,
      };
      if (!matchesFilter) return false;
      if (q.isEmpty) return true;
      return project.title.toLowerCase().contains(q) ||
          project.id.toLowerCase().contains(q);
    }).toList();

    filtered.sort((a, b) {
      return switch (sort) {
        ProjectSortOrder.modifiedDesc => b.updatedAt.compareTo(a.updatedAt),
        ProjectSortOrder.createdDesc => b.createdAt.compareTo(a.createdAt),
        ProjectSortOrder.titleAsc =>
          a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      };
    });
    return filtered;
  }

  /// Creates an independent copy of [source] with a new ID and timestamp,
  /// preserving references to the original media assets.
  static MediaProject duplicate(
    MediaProject source, {
    required String newId,
    required DateTime now,
  }) {
    return source.copyWith(
      id: newId,
      title: '${source.title} (Copy)',
      createdAt: now.toUtc(),
      updatedAt: now.toUtc(),
    );
  }

  /// Returns source URIs referenced by [deleted] that are **not** referenced by
  /// any other project in [remaining] — safe for orphan media cleanup.
  static Set<String> unreferencedMediaOnDelete({
    required MediaProject deleted,
    required List<MediaProject> remaining,
  }) {
    final stillInUse = <String>{};
    for (final project in remaining) {
      if (project.id == deleted.id) continue;
      stillInUse.addAll(project.referencedSourceUris);
    }
    return deleted.referencedSourceUris.difference(stillInUse);
  }
}
