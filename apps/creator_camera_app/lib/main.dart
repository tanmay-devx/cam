import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app_router.dart';
import 'app/creator_theme.dart';

void main() {
  runApp(const ProviderScope(child: CreatorCameraApp()));
}

class CreatorCameraApp extends StatelessWidget {
  const CreatorCameraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Creator Camera',
      debugShowCheckedModeBanner: false,
      theme: CreatorTheme.dark,
      routerConfig: appRouter,
    );
  }
}
