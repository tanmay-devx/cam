import 'package:creator_camera_app/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Creator Camera renders 5-tab navigation shell', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: CreatorCameraApp()));
    await tester.pump();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Projects'), findsOneWidget);
    expect(find.text('AI Studio'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    expect(find.text('PHOTO'), findsOneWidget);
    expect(find.text('VIDEO'), findsOneWidget);
  });
}
