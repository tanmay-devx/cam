import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/ai_studio/ai_studio_screen.dart';
import '../features/capture/camera_studio_screen.dart';
import '../features/home/home_screen.dart';
import '../features/projects/projects_screen.dart';
import '../features/settings/settings_screen.dart';
import 'app_providers.dart';

/// Application GoRouter with a persistent 5-tab creator shell (`Camera` default).
final appRouter = GoRouter(
  initialLocation: '/camera',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        return _CreatorShellScaffold(navigationShell: navigationShell);
      },
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/home',
              builder: (_, _) => const HomeScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/camera',
              builder: (_, _) => const CameraStudioScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/projects',
              builder: (_, _) => const ProjectsScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/ai',
              builder: (_, _) => const AiStudioScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/settings',
              builder: (_, _) => const SettingsScreen(),
            ),
          ],
        ),
      ],
    ),
  ],
);

class _CreatorShellScaffold extends ConsumerWidget {
  const _CreatorShellScaffold({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onSelectTab(WidgetRef ref, int index) {
    ref.read(activeTabIndexProvider.notifier).state = index;
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
    if (index == 0 || index == 2) {
      ref.invalidate(projectsProvider);
      ref.invalidate(capturedMediaProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF0E0E13),
        indicatorColor: const Color(0xFFFFB300).withValues(alpha: 0.22),
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) => _onSelectTab(ref, index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: Color(0xFFFFB300)),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.camera_alt_outlined),
            selectedIcon: Icon(Icons.camera_alt, color: Color(0xFFFFB300)),
            label: 'Camera',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder, color: Color(0xFFFFB300)),
            label: 'Projects',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            selectedIcon: Icon(Icons.auto_awesome, color: Color(0xFFFFB300)),
            label: 'AI Studio',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings, color: Color(0xFFFFB300)),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
