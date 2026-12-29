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

  String _formatShutter(int ns) {
    if (ns <= 0) return 'Auto';
    final denom = (1_000_000_000 / ns).round();
    if (denom >= 2) return '1/${denom}s';
    final sec = ns / 1_000_000_000.0;
    return '${sec.toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final safeMinExp = caps.minExposureTimeNs.clamp(50_000, 100_000_000);
    final safeMaxExp = caps.maxExposureTimeNs.clamp(safeMinExp + 1, 500_000_000);
    final curExp = (manualExposureTimeNs ?? 16_666_667)
        .clamp(safeMinExp, safeMaxExp);

    final safeMinIso = caps.minIso.clamp(50, 6400);
    final safeMaxIso = caps.maxIso.clamp(safeMinIso + 50, 25600);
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
                  width: 44,
                  child: Text(
                    'Focus',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: (manualFocusDiopters ?? 0.0)
                        .clamp(0.0, caps.minFocusDistance),
                    min: 0.0,
                    max: caps.minFocusDistance,
                    activeColor: Colors.amber,
                    onChanged: (v) => onFocusChanged(v),
                  ),
                ),
                GestureDetector(
                  onTap: () => onFocusChanged(null),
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
                  width: 44,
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
                GestureDetector(
                  onTap: () => onManualExposureChanged(null, null),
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
            Row(
              children: [
                const SizedBox(
                  width: 44,
                  child: Text(
                    'Shutter',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: curExp.toDouble(),
                    min: safeMinExp.toDouble(),
                    max: safeMaxExp.toDouble(),
                    activeColor: Colors.amber,
                    onChanged: (v) =>
                        onManualExposureChanged(curIso, v.round()),
                  ),
                ),
                GestureDetector(
                  onTap: () => onManualExposureChanged(null, null),
                  child: Text(
                    manualExposureTimeNs == null
                        ? 'Auto'
                        : _formatShutter(manualExposureTimeNs!),
                    style: TextStyle(
                      color: manualExposureTimeNs == null
                          ? Colors.white54
                          : Colors.amber,
                      fontSize: 11,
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
  });

  final List<CameraLensOption> lenses;
  final String? activeCameraId;
  final bool supportsConcurrentDual;
  final ValueChanged<CameraLensOption> onSelectLens;
  final VoidCallback onDualTap;

  @override
  Widget build(BuildContext context) {
    final backLenses =
        lenses.where((l) => l.lensFacing == CameraLensFacing.back).toList();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final lens in backLenses)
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
