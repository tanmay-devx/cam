import 'package:creator_camera_app/features/ai_studio/ai_studio_screen.dart';
import 'package:creator_camera_app/features/ai_studio/caption_editor_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('AiStudioScreen renders 100% offline template & dictation studio', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: AiStudioScreen()),
      ),
    );

    expect(find.text('Creator Studio'), findsOneWidget);
    expect(find.text('100% On-Device Studio'), findsOneWidget);
    expect(find.text('Captions & SRT'), findsOneWidget);
    expect(find.text('Saved Scripts'), findsOneWidget);
    expect(find.text('Build Template Outline'), findsOneWidget);
    expect(find.text('Dictate (Mic)'), findsOneWidget);

    await tester.ensureVisible(find.text('Build Template Outline'));
    await tester.tap(find.text('Build Template Outline'));
    await tester.pump();

    final listScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Tap a hook to copy:'),
      200,
      scrollable: listScrollable,
    );
    expect(find.text('Tap a hook to copy:'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Save to Teleprompter'),
      200,
      scrollable: listScrollable,
    );
    expect(find.text('Save to Teleprompter'), findsOneWidget);
  });

  testWidgets('CaptionEditorScreen supports offline SRT and mic dictation', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: CaptionEditorScreen()),
      ),
    );

    expect(find.text('Captions & SRT Studio'), findsOneWidget);
    expect(find.text('Dictate Line (Mic)'), findsOneWidget);
    expect(find.text('Open .srt File'), findsOneWidget);
    expect(find.text('Paste SRT'), findsOneWidget);
    expect(find.text('Burn Captions MP4'), findsOneWidget);
  });
}
