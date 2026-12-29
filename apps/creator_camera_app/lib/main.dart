import 'package:material_ui/material_ui.dart';

import 'app/creator_theme.dart';
import 'features/capture/camera_studio_screen.dart';

void main() {
  runApp(const CreatorCameraApp());
}

class CreatorCameraApp extends StatelessWidget {
  const CreatorCameraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Creator Camera',
      debugShowCheckedModeBanner: false,
      theme: CreatorTheme.dark,
      home: const CameraStudioScreen(),
    );
  }
}
