import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';

/// Milestone E collapsible Pro Manual Controls drawer (only surfaces hardware
/// controls genuinely supported by the active Camera2 sensor).
class ProManualControlsDrawer extends StatelessWidget {
  const ProManualControlsDrawer({
    super.key,
    required this.caps,
    required this.manualFocusDiopters,
    required this.awbMode,
    required this.manualIso,
    required this.manualExposureTimeNs,
    required this.stabilizationEnabled,
    required this.onFocusChanged,
    required this.onAwbChanged,
    required this.onManualExposureChanged,
    required this.onStabilizationChanged,
    required this.onResetAll,
  });

  static const List<(int, String)> _standardShutters = <(int, String)>[
    (500_000, '1/2000'),
    (1_000_000, '1/1000'),
    (2_000_000, '1/500'),
    (4_000_000, '1/250'),
    (8_000_000, '1/125'),
    (16_666_667, '1/60'),
    (33_333_333, '1/30'),
    (66_666_667, '1/15'),
  ];

  final ManualCameraControlCapabilities caps;
  final double? manualFocusDiopters;
  final String awbMode;
  final int? manualIso;
  final int? manualExposureTimeNs;
  final bool stabilizationEnabled;

  final ValueChanged<double?> onFocusChanged;
  final ValueChanged<String> onAwbChanged;
  final void Function(int? iso, int? exposureTimeNs) onManualExposureChanged;
  final ValueChanged<bool> onStabilizationChanged;
  final VoidCallback onResetAll;

  List<(int, String)> _supportedShutters() {
    final supported = _standardShutters
        .where(
          (s) =>
              s.$1 >= caps.minExposureTimeNs &&
              s.$1 <= caps.maxExposureTimeNs,
        )
        .toList(growable: false);
    if (supported.isNotEmpty) return supported;
    final clamped = 16_666_667.clamp(
      caps.minExposureTimeNs,
      caps.maxExposureTimeNs,
    );
    return <(int, String)>[(clamped, 'Manual')];
  }

  String _formatShutter(int ns) {
    if (ns <= 0) return 'Auto';
    final denom = (1_000_000_000 / ns).round();
    if (denom >= 2) return '1/${denom}s';
    final sec = ns / 1_000_000_000.0;
    return '${sec.toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final shutters = _supportedShutters();
    final defaultShutter = shutters
        .firstWhere(
          (s) => s.$1 >= 16_666_667,
          orElse: () => shutters.last,
        )
        .$1;
    final curExp = manualExposureTimeNs ?? defaultShutter;

    final safeMinIso = caps.minIso.clamp(25, 12800);
    final safeMaxIso = caps.maxIso.clamp(safeMinIso + 25, 51200);
    final curIso = (manualIso ?? 400).clamp(safeMinIso, safeMaxIso);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.tune, color: Colors.amber, size: 16),
              const SizedBox(width: 6),
              const Text(
                'PRO CONTROLS',
                style: TextStyle(
                  color: Colors.amber,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              if (caps.supportsVideoStabilization)
                FilterChip(
                  label: const Text('EIS', style: TextStyle(fontSize: 11)),
                  selected: stabilizationEnabled,
                  visualDensity: VisualDensity.compact,
                  onSelected: onStabilizationChanged,
                ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: onResetAll,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: Colors.white70,
                ),
                child: const Text('Auto All', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
          if (caps.availableWhiteBalanceModes.length > 1) ...[
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  const Text(
                    'WB ',
                    style: TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                  for (final m in caps.availableWhiteBalanceModes)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          m.toUpperCase(),
                          style: const TextStyle(fontSize: 10),
                        ),
                        selected: awbMode == m,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => onAwbChanged(m),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (caps.supportsManualFocus && caps.minFocusDistance > 0)
            Row(
              children: [
                const SizedBox(
                  width: 48,
                  child: Text(
                    'Focus',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: (manualFocusDiopters ?? 0.0).clamp(
                      0.0,
                      caps.minFocusDistance,
                    ),
                    min: 0.0,
                    max: caps.minFocusDistance,
                    activeColor: Colors.amber,
                    onChanged: (v) => onFocusChanged(v),
                  ),
                ),
                TextButton(
                  onPressed: () => onFocusChanged(null),
                  style: TextButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                  ),
                  child: Text(
                    manualFocusDiopters == null
                        ? 'AF'
                        : '${manualFocusDiopters!.toStringAsFixed(1)}d',
                    style: TextStyle(
                      color: manualFocusDiopters == null
                          ? Colors.white54
                          : Colors.amber,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          if (caps.supportsManualSensor) ...[
            Row(
              children: [
                const SizedBox(
                  width: 48,
                  child: Text(
                    'ISO',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: curIso.toDouble(),
                    min: safeMinIso.toDouble(),
                    max: safeMaxIso.toDouble(),
                    activeColor: Colors.amber,
                    onChanged: (v) =>
                        onManualExposureChanged(v.round(), curExp),
                  ),
                ),
                TextButton(
                  onPressed: () => onManualExposureChanged(null, null),
                  style: TextButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                  ),
                  child: Text(
                    manualIso == null ? 'Auto' : '$manualIso',
                    style: TextStyle(
                      color: manualIso == null ? Colors.white54 : Colors.amber,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                const SizedBox(
                  width: 48,
                  child: Text(
                    'Shutter',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: ChoiceChip(
                            label: const Text(
                              'Auto',
                              style: TextStyle(fontSize: 10),
                            ),
                            selected: manualExposureTimeNs == null &&
                                manualIso == null,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) =>
                                onManualExposureChanged(null, null),
                          ),
                        ),
                        for (final step in shutters)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: ChoiceChip(
                              label: Text(
                                step.$2,
                                style: const TextStyle(fontSize: 10),
                              ),
                              selected: manualExposureTimeNs == step.$1,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) =>
                                  onManualExposureChanged(curIso, step.$1),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (manualExposureTimeNs != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      _formatShutter(manualExposureTimeNs!),
                      style: const TextStyle(
                        color: Colors.amber,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class LensSelectorBar extends StatelessWidget {
  const LensSelectorBar({
    super.key,
    required this.lenses,
    required this.activeCameraId,
    required this.supportsConcurrentDual,
    required this.onSelectLens,
    required this.onDualTap,
    this.showPro = false,
    this.onTogglePro,
  });

  final List<CameraLensOption> lenses;
  final String? activeCameraId;
  final bool supportsConcurrentDual;
  final ValueChanged<CameraLensOption> onSelectLens;
  final VoidCallback onDualTap;
  final bool showPro;
  final VoidCallback? onTogglePro;

  @override
  Widget build(BuildContext context) {
    final visibleLenses = lenses
        .where((l) => l.lensFacing != CameraLensFacing.unknown)
        .toList(growable: false);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final lens in visibleLenses)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => onSelectLens(lens),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: lens.cameraId == activeCameraId
                        ? Colors.amber
                        : Colors.black54,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: lens.cameraId == activeCameraId
                          ? Colors.amber
                          : Colors.white24,
                    ),
                  ),
                  child: Text(
                    lens.label,
                    style: TextStyle(
                      color: lens.cameraId == activeCameraId
                          ? Colors.black
                          : Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          GestureDetector(
            onTap: onDualTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: supportsConcurrentDual
                    ? Colors.teal.withValues(alpha: 0.75)
                    : Colors.black54,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: supportsConcurrentDual
                      ? Colors.tealAccent
                      : Colors.white24,
                ),
              ),
              child: Text(
                supportsConcurrentDual ? 'DUAL LIVE' : 'DUAL (SEQ)',
                style: TextStyle(
                  color: supportsConcurrentDual
                      ? Colors.white
                      : Colors.white60,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (onTogglePro != null) ...[
            const SizedBox(width: 6),
            GestureDetector(
              onTap: onTogglePro,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: showPro ? Colors.amber : Colors.black54,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: showPro ? Colors.amber : Colors.white24,
                  ),
                ),
                child: Text(
                  'PRO',
                  style: TextStyle(
                    color: showPro ? Colors.black : Colors.amber,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ThermalWarningBanner extends StatelessWidget {
  const ThermalWarningBanner({super.key, required this.thermalStatus});

  final int thermalStatus;

  @override
  Widget build(BuildContext context) {
    if (thermalStatus < 2) return const SizedBox.shrink();
    final isSevere = thermalStatus >= 3;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: (isSevere ? Colors.red : Colors.orange).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.thermostat, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              isSevere
                  ? 'Device thermal throttling active — lower resolution or pause recording.'
                  : 'Device warming up (moderate thermal load).',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
