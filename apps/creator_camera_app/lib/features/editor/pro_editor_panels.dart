import 'dart:math' as math;

import 'package:camera_engine/camera_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

/// Builds a 4x5 RGBA matrix for live Flutter preview approximating Media3
/// Brightness, Contrast, Saturation, and filter presets.
List<double> buildVideoColorMatrix(VideoAdjustments adj) {
  final satBase = switch (adj.filterPreset) {
    'mono' => 0.0,
    'vivid' => (adj.saturation + 0.28).clamp(0.0, 2.0),
    'warm' => (adj.saturation + 0.12).clamp(0.0, 2.0),
    'cool' => (adj.saturation - 0.05).clamp(0.0, 2.0),
    _ => adj.saturation.clamp(0.0, 2.0),
  };

  final contrast = (1.0 +
          adj.contrast +
          (adj.filterPreset == 'vivid' ? 0.10 : 0.0))
      .clamp(0.2, 2.0);
  final brightnessOffset = (adj.brightness * 120.0) + (1.0 - contrast) * 128.0;

  final invSat = 1.0 - satBase;
  const rWeight = 0.2126;
  const gWeight = 0.7152;
  const bWeight = 0.0722;

  final r0 = (invSat * rWeight + satBase) * contrast;
  final g0 = (invSat * gWeight) * contrast;
  final b0 = (invSat * bWeight) * contrast;

  final r1 = (invSat * rWeight) * contrast;
  final g1 = (invSat * gWeight + satBase) * contrast;
  final b1 = (invSat * bWeight) * contrast;

  final r2 = (invSat * rWeight) * contrast;
  final g2 = (invSat * gWeight) * contrast;
  final b2 = (invSat * bWeight + satBase) * contrast;

  final warmR = adj.filterPreset == 'warm'
      ? 14.0
      : (adj.filterPreset == 'cool' ? -10.0 : 0.0);
  final warmB = adj.filterPreset == 'warm'
      ? -12.0
      : (adj.filterPreset == 'cool' ? 14.0 : 0.0);

  return <double>[
    r0, g0, b0, 0, brightnessOffset + warmR,
    r1, g1, b1, 0, brightnessOffset,
    r2, g2, b2, 0, brightnessOffset + warmB,
    0, 0, 0, 1, 0,
  ];
}

String formatCompactMs(int ms) {
  final totalSec = (ms ~/ 1000).clamp(0, 35999);
  final m = (totalSec ~/ 60).toString().padLeft(2, '0');
  final s = (totalSec % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

class ProTrimPanel extends StatelessWidget {
  const ProTrimPanel({
    super.key,
    required this.primaryDurationMs,
    required this.primaryStartMs,
    required this.primaryEndMs,
    required this.secondaryDurationMs,
    required this.secondaryStartMs,
    required this.secondaryEndMs,
    required this.onPrimaryChanged,
    required this.onSecondaryChanged,
    required this.onReset,
    this.onChangeEnd,
  });

  final int primaryDurationMs;
  final int primaryStartMs;
  final int primaryEndMs;
  final int secondaryDurationMs;
  final int secondaryStartMs;
  final int secondaryEndMs;
  final void Function(int startMs, int endMs) onPrimaryChanged;
  final void Function(int startMs, int endMs) onSecondaryChanged;
  final VoidCallback onReset;
  final VoidCallback? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final pMax = math.max(1000.0, primaryDurationMs.toDouble()).clamp(
      1000.0,
      3600000.0,
    );
    const minGap = 250.0;
    final pStart = primaryStartMs.toDouble().clamp(0.0, pMax - minGap);
    final pRawEnd = primaryEndMs > 0 ? primaryEndMs.toDouble() : pMax;
    final pEnd = pRawEnd.clamp(pStart + minGap, pMax);

    final sMax = math.max(1000.0, secondaryDurationMs.toDouble()).clamp(
      1000.0,
      3600000.0,
    );
    final sStart = secondaryStartMs.toDouble().clamp(0.0, sMax - minGap);
    final sRawEnd = secondaryEndMs > 0 ? secondaryEndMs.toDouble() : sMax;
    final sEnd = sRawEnd.clamp(sStart + minGap, sMax);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Text(
              'Main Clip',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(width: 8),
            Text(
              '${formatCompactMs(pStart.round())} – ${formatCompactMs(pEnd.round())}',
              style: const TextStyle(color: Colors.amber, fontSize: 12),
            ),
            const Spacer(),
            TextButton(
              onPressed: onReset,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: Colors.white70,
              ),
              child: const Text('Reset'),
            ),
          ],
        ),
        RangeSlider(
          values: RangeValues(pStart, pEnd),
          min: 0,
          max: pMax,
          activeColor: Colors.amber,
          onChanged: (v) => onPrimaryChanged(v.start.round(), v.end.round()),
          onChangeEnd: (_) => onChangeEnd?.call(),
        ),
        Row(
          children: [
            const Text(
              'Overlay Clip',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(width: 8),
            Text(
              '${formatCompactMs(sStart.round())} – ${formatCompactMs(sEnd.round())}',
              style: const TextStyle(color: Colors.amber, fontSize: 12),
            ),
          ],
        ),
        RangeSlider(
          values: RangeValues(sStart, sEnd),
          min: 0,
          max: sMax,
          activeColor: Colors.amber,
          onChanged: (v) => onSecondaryChanged(v.start.round(), v.end.round()),
          onChangeEnd: (_) => onChangeEnd?.call(),
        ),
      ],
    );
  }
}

class ProTextPanel extends StatelessWidget {
  const ProTextPanel({
    super.key,
    required this.overlays,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final List<TextOverlayItem> overlays;
  final VoidCallback onAdd;
  final ValueChanged<TextOverlayItem> onEdit;
  final ValueChanged<String> onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            FilledButton.icon(
              onPressed: onAdd,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.amber,
                foregroundColor: Colors.black,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Text'),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Drag text directly over the video preview',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ),
          ],
        ),
        if (overlays.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: overlays.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final item = overlays[index];
                return InputChip(
                  label: Text(
                    item.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => onEdit(item),
                  onDeleted: () => onDelete(item.id),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class ProColorPanel extends StatelessWidget {
  const ProColorPanel({
    super.key,
    required this.adjustments,
    required this.onChanged,
    required this.onReset,
    this.onPresetOrSliderEnd,
  });

  final VideoAdjustments adjustments;
  final ValueChanged<VideoAdjustments> onChanged;
  final VoidCallback onReset;
  final VoidCallback? onPresetOrSliderEnd;

  static const _presets = <(String, String)>[
    ('none', 'Natural'),
    ('warm', 'Warm'),
    ('cool', 'Cool'),
    ('vivid', 'Vivid'),
    ('mono', 'B&W'),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _presets.map((p) {
                    final selected = adjustments.filterPreset == p.$1;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(p.$2),
                        selected: selected,
                        onSelected: (_) {
                          onChanged(adjustments.copyWith(filterPreset: p.$1));
                          onPresetOrSliderEnd?.call();
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            TextButton(
              onPressed: onReset,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: Colors.white70,
              ),
              child: const Text('Reset'),
            ),
          ],
        ),
        _CompactSliderRow(
          label: 'Bright',
          value: adjustments.brightness.clamp(-0.5, 0.5),
          min: -0.5,
          max: 0.5,
          valueLabel: adjustments.brightness.toStringAsFixed(2),
          onChanged: (v) => onChanged(adjustments.copyWith(brightness: v)),
          onChangeEnd: onPresetOrSliderEnd,
        ),
        _CompactSliderRow(
          label: 'Contrast',
          value: adjustments.contrast.clamp(-0.5, 0.5),
          min: -0.5,
          max: 0.5,
          valueLabel: adjustments.contrast.toStringAsFixed(2),
          onChanged: (v) => onChanged(adjustments.copyWith(contrast: v)),
          onChangeEnd: onPresetOrSliderEnd,
        ),
        _CompactSliderRow(
          label: 'Color',
          value: adjustments.saturation.clamp(0.0, 2.0),
          min: 0.0,
          max: 2.0,
          valueLabel: '${(adjustments.saturation * 100).round()}%',
          onChanged: (v) => onChanged(adjustments.copyWith(saturation: v)),
          onChangeEnd: onPresetOrSliderEnd,
        ),
      ],
    );
  }
}

class ProAudioPanel extends StatelessWidget {
  const ProAudioPanel({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.onPickMusic,
    required this.onClearMusic,
    this.onChangeEnd,
  });

  final AudioTrackSettings settings;
  final ValueChanged<AudioTrackSettings> onChanged;
  final VoidCallback onPickMusic;
  final VoidCallback onClearMusic;
  final VoidCallback? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final hasMusic = settings.musicUri != null && settings.musicUri!.isNotEmpty;
    final musicName = hasMusic
        ? Uri.decodeFull(settings.musicUri!.split('/').last)
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CompactSliderRow(
          label: 'Main',
          value: settings.primaryVolume.clamp(0.0, 1.5),
          min: 0.0,
          max: 1.5,
          valueLabel: '${(settings.primaryVolume * 100).round()}%',
          onChanged: (v) => onChanged(settings.copyWith(primaryVolume: v)),
          onChangeEnd: onChangeEnd,
        ),
        _CompactSliderRow(
          label: 'Overlay',
          value: settings.secondaryVolume.clamp(0.0, 1.5),
          min: 0.0,
          max: 1.5,
          valueLabel: '${(settings.secondaryVolume * 100).round()}%',
          onChanged: (v) => onChanged(settings.copyWith(secondaryVolume: v)),
          onChangeEnd: onChangeEnd,
        ),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: onPickMusic,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: Colors.amber,
              ),
              icon: const Icon(Icons.music_note, size: 16),
              label: Text(hasMusic ? 'Change Music' : 'Add Music Track'),
            ),
            if (hasMusic) ...[
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  musicName ?? 'Track selected',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18, color: Colors.white54),
                onPressed: onClearMusic,
              ),
            ],
          ],
        ),
        if (hasMusic)
          _CompactSliderRow(
            label: 'Music',
            value: settings.musicVolume.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            valueLabel: '${(settings.musicVolume * 100).round()}%',
            onChanged: (v) => onChanged(settings.copyWith(musicVolume: v)),
            onChangeEnd: onChangeEnd,
          ),
      ],
    );
  }
}

class _CompactSliderRow extends StatelessWidget {
  const _CompactSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.valueLabel,
    required this.onChanged,
    this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String valueLabel;
  final ValueChanged<double> onChanged;
  final VoidCallback? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),
        Expanded(
          child: Slider(
            value: value,
            min: min,
            max: max,
            activeColor: Colors.amber,
            onChanged: onChanged,
            onChangeEnd: (_) => onChangeEnd?.call(),
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            valueLabel,
            textAlign: TextAlign.end,
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ),
      ],
    );
  }
}

final class ProExportConfig {
  const ProExportConfig({
    required this.width,
    required this.height,
    required this.fps,
    required this.bitrateBps,
    required this.useHevc,
  });

  final int width;
  final int height;
  final int fps;
  final int bitrateBps;
  final bool useHevc;
}

class ProExportOptionsSheet extends StatefulWidget {
  const ProExportOptionsSheet({
    super.key,
    required this.capabilities,
    required this.initialSettings,
  });

  final ExportCapabilityReport capabilities;
  final ExportSettings initialSettings;

  @override
  State<ProExportOptionsSheet> createState() => _ProExportOptionsSheetState();
}

class _ProExportOptionsSheetState extends State<ProExportOptionsSheet> {
  late int _width;
  late int _height;
  late int _fps;
  late int _bitrateBps;
  late bool _useHevc;

  @override
  void initState() {
    super.initState();
    _width = widget.initialSettings.width;
    _height = widget.initialSettings.height;
    if (_width > 1080 && !widget.capabilities.supports4k) {
      _width = 1080;
      _height = 1920;
    }
    _fps = widget.capabilities.supports60Fps && widget.initialSettings.fps >= 60
        ? 60
        : 30;
    _bitrateBps = widget.initialSettings.videoBitrateBps;
    _useHevc =
        widget.capabilities.supportsHevc &&
        widget.initialSettings.codec == VideoCodec.hevc;
  }

  @override
  Widget build(BuildContext context) {
    final caps = widget.capabilities;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Export Settings',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              const Text('Resolution', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('720p HD'),
                    selected: _width == 720,
                    onSelected: (_) => setState(() {
                      _width = 720;
                      _height = 1280;
                    }),
                  ),
                  ChoiceChip(
                    label: const Text('1080p Full HD'),
                    selected: _width == 1080,
                    onSelected: (_) => setState(() {
                      _width = 1080;
                      _height = 1920;
                    }),
                  ),
                  ChoiceChip(
                    label: Text(caps.supports4k ? '4K UHD' : '4K (Unsupported)'),
                    selected: _width == 2160,
                    onSelected: caps.supports4k
                        ? (_) => setState(() {
                              _width = 2160;
                              _height = 3840;
                            })
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Frame Rate & Codec', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('30 FPS'),
                    selected: _fps == 30,
                    onSelected: (_) => setState(() => _fps = 30),
                  ),
                  ChoiceChip(
                    label: Text(
                      caps.supports60Fps ? '60 FPS' : '60 FPS (Unsupported)',
                    ),
                    selected: _fps == 60,
                    onSelected: caps.supports60Fps
                        ? (_) => setState(() => _fps = 60)
                        : null,
                  ),
                  ChoiceChip(
                    label: const Text('H.264'),
                    selected: !_useHevc,
                    onSelected: (_) => setState(() => _useHevc = false),
                  ),
                  ChoiceChip(
                    label: Text(caps.supportsHevc ? 'HEVC (H.265)' : 'HEVC (N/A)'),
                    selected: _useHevc,
                    onSelected: caps.supportsHevc
                        ? (_) => setState(() => _useHevc = true)
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Quality (Bitrate)', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Standard (6 Mbps)'),
                    selected: _bitrateBps == 6000000,
                    onSelected: (_) => setState(() => _bitrateBps = 6000000),
                  ),
                  ChoiceChip(
                    label: const Text('High (12 Mbps)'),
                    selected: _bitrateBps == 12000000,
                    onSelected: (_) => setState(() => _bitrateBps = 12000000),
                  ),
                  ChoiceChip(
                    label: const Text('Pro (20 Mbps)'),
                    selected: _bitrateBps == 20000000,
                    onSelected: (_) => setState(() => _bitrateBps = 20000000),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop(
                    ProExportConfig(
                      width: _width,
                      height: _height,
                      fps: _fps,
                      bitrateBps: _bitrateBps,
                      useHevc: _useHevc,
                    ),
                  );
                },
                icon: const Icon(Icons.movie_creation),
                label: const Text('Export MP4'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
