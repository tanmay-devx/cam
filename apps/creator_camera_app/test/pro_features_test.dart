import 'package:camera_engine/camera_engine.dart';
import 'package:creator_camera_app/features/capture/pro_manual_drawer.dart';
import 'package:creator_camera_app/features/editor/pro_editor_panels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

void main() {
  test('buildVideoColorMatrix returns valid 20-element matrix for presets', () {
    for (final preset in const ['none', 'warm', 'cool', 'vivid', 'mono']) {
      final matrix = buildVideoColorMatrix(
        VideoAdjustments(
          brightness: 0.1,
          contrast: 0.1,
          saturation: 1.2,
          filterPreset: preset,
        ),
      );
      expect(matrix.length, 20);
      expect(matrix[18], 1.0);
    }
  });

  testWidgets('ProExportOptionsSheet gates 4K, 60fps, and HEVC by capability', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProExportOptionsSheet(
            capabilities: ExportCapabilityReport(
              supportsHevc: false,
              supports4k: false,
              supports60Fps: false,
            ),
            initialSettings: ExportSettings(
              width: 1080,
              height: 1920,
              fps: 60,
              videoBitrateBps: 8000000,
              codec: VideoCodec.hevc,
            ),
          ),
        ),
      ),
    );

    expect(find.text('4K (Unsupported)'), findsOneWidget);
    expect(find.text('60 FPS (Unsupported)'), findsOneWidget);
    expect(find.text('HEVC (N/A)'), findsOneWidget);

    final hevcChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'HEVC (N/A)'),
    );
    expect(hevcChip.onSelected, isNull);
  });

  testWidgets(
    'ProManualControlsDrawer hides unsupported manual sensor controls',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProManualControlsDrawer(
                caps: const ManualCameraControlCapabilities(
                  supportsManualFocus: false,
                  minFocusDistance: 0.0,
                  availableWhiteBalanceModes: ['auto', 'daylight'],
                  supportsManualSensor: false,
                  minIso: 100,
                  maxIso: 1600,
                  minExposureTimeNs: 100000,
                  maxExposureTimeNs: 33000000,
                  supportsVideoStabilization: false,
                ),
                manualFocusDiopters: null,
                awbMode: 'auto',
                manualIso: null,
                manualExposureTimeNs: null,
                stabilizationEnabled: false,
                onFocusChanged: (_) {},
                onAwbChanged: (_) {},
                onManualExposureChanged: (_, _) {},
                onStabilizationChanged: (_) {},
                onResetAll: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('ISO'), findsNothing);
      expect(find.text('Focus'), findsNothing);
      expect(find.text('EIS'), findsNothing);
      expect(find.text('DAYLIGHT'), findsOneWidget);
    },
  );

  testWidgets(
    'ProManualControlsDrawer renders discrete shutter stops when MANUAL_SENSOR is supported',
    (tester) async {
      int? selectedIso;
      int? selectedExpNs;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProManualControlsDrawer(
                caps: const ManualCameraControlCapabilities(
                  supportsManualFocus: true,
                  minFocusDistance: 10.0,
                  availableWhiteBalanceModes: ['auto', 'daylight', 'cloudy'],
                  supportsManualSensor: true,
                  minIso: 100,
                  maxIso: 3200,
                  minExposureTimeNs: 500_000,
                  maxExposureTimeNs: 66_666_667,
                  supportsVideoStabilization: true,
                ),
                manualFocusDiopters: null,
                awbMode: 'auto',
                manualIso: null,
                manualExposureTimeNs: null,
                stabilizationEnabled: false,
                onFocusChanged: (_) {},
                onAwbChanged: (_) {},
                onManualExposureChanged: (iso, expNs) {
                  selectedIso = iso;
                  selectedExpNs = expNs;
                },
                onStabilizationChanged: (_) {},
                onResetAll: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('ISO'), findsOneWidget);
      expect(find.text('Shutter'), findsOneWidget);
      expect(find.text('Focus'), findsOneWidget);
      expect(find.text('1/60'), findsOneWidget);

      await tester.tap(find.text('1/60'));
      await tester.pump();
      expect(selectedIso, 400);
      expect(selectedExpNs, 16_666_667);
    },
  );

  testWidgets('ProTrimPanel clamps edge durations safely without RangeError', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProTrimPanel(
            primaryDurationMs: 600,
            primaryStartMs: 900,
            primaryEndMs: 500,
            secondaryDurationMs: 800,
            secondaryStartMs: 750,
            secondaryEndMs: 0,
            onPrimaryChanged: (_, _) {},
            onSecondaryChanged: (_, _) {},
            onReset: () {},
          ),
        ),
      ),
    );

    expect(find.text('Main Clip'), findsOneWidget);
    expect(find.text('Overlay Clip'), findsOneWidget);
  });

  testWidgets('ThermalWarningBanner appears only for thermal status >= 2', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ThermalWarningBanner(thermalStatus: 0),
              ThermalWarningBanner(thermalStatus: 3),
            ],
          ),
        ),
      ),
    );

    expect(find.textContaining('thermal throttling'), findsOneWidget);
  });
}
