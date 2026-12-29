import 'package:material_ui/material_ui.dart';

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
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.amber,
          brightness: Brightness.dark,
        ),
      ),
      home: const CameraStudioScreen(),
    );
  }
}
