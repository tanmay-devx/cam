import 'package:creator_camera_app/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Creator Camera renders studio controls', (tester) async {
    await tester.pumpWidget(const CreatorCameraApp());
    await tester.pump();
    expect(find.text('PHOTO'), findsOneWidget);
    expect(find.text('VIDEO'), findsOneWidget);
  });
}
