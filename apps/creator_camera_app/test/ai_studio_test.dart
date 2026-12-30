import 'package:creator_camera_app/app/app_providers.dart';
import 'package:creator_camera_app/features/ai_studio/ai_studio_screen.dart';
import 'package:creator_camera_app/features/ai_studio/caption_editor_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('AiStudioScreen shows real tools without fake AI results', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendSettingsProvider.overrideWith(
            (ref) => const BackendSettings(baseUrl: 'http://127.0.0.1:59999/api/v1'),
          ),
        ],
        child: const MaterialApp(home: AiStudioScreen()),
      ),
    );

    expect(find.text('AI Studio'), findsOneWidget);
    expect(find.text('Captions & SRT'), findsOneWidget);
    expect(find.text('Saved Scripts'), findsOneWidget);
    expect(find.text('Generate Script & Hooks'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
  });

  testWidgets('CaptionEditorScreen supports offline SRT workflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: CaptionEditorScreen()),
      ),
    );

    expect(find.text('Captions & SRT Studio'), findsOneWidget);
    expect(find.text('Import SRT (Offline)'), findsOneWidget);
    expect(find.text('AI Transcribe (Cloud)'), findsOneWidget);
  });
}
