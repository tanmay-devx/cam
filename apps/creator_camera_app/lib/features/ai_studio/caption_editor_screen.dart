import 'dart:async';
import 'dart:convert';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../../app/app_providers.dart';
import '../editor/dual_video_editor_screen.dart';
import '../editor/export_screen.dart';
import '../editor/freeze_frame_editor_screen.dart';

/// 100% On-Device Captions & SRT Studio (Zero Cloud / Zero Login):
/// - On-device Android mic dictation appended as timed caption lines
/// - Import/Export `.srt` subtitle files via Document Picker / Share Sheet
/// - Edit caption text & timestamps, attach to Project, or burn into MP4
class CaptionEditorScreen extends ConsumerStatefulWidget {
  const CaptionEditorScreen({
    super.key,
    this.initialProject,
    this.initialVideoPath,
  });

  final MediaProject? initialProject;
  final String? initialVideoPath;

  @override
  ConsumerState<CaptionEditorScreen> createState() =>
      _CaptionEditorScreenState();
}

class _CaptionEditorScreenState extends ConsumerState<CaptionEditorScreen> {
  final CameraEngineClient _cameraClient = CameraEngineClient();
  String? _selectedVideoPath;
  String _language = 'hinglish';
  List<CaptionSegment> _segments = [];
  bool _isDictating = false;
  String? _statusMessage;
  String? _errorMessage;
  List<CapturedMediaItem> _videos = const [];

  @override
  void initState() {
    super.initState();
    _selectedVideoPath = widget.initialVideoPath ?? _primaryPathFromProject();
    if (widget.initialProject != null &&
        widget.initialProject!.captions.isNotEmpty) {
      _segments = List<CaptionSegment>.from(widget.initialProject!.captions);
    }
    unawaited(_loadVideos());
  }

  String? _primaryPathFromProject() {
    final p = widget.initialProject;
    if (p == null) return null;
    for (final role in const [TrackRole.primaryVideo, TrackRole.secondaryVideo]) {
      for (final t in p.tracks) {
        if (t.role == role && t.clips.isNotEmpty) {
          return t.clips.first.sourceUri;
        }
      }
    }
    return null;
  }

  Future<void> _loadVideos() async {
    try {
      final media = await _cameraClient.listCapturedMedia();
      if (!mounted) return;
      final vids = media
          .where((m) => m.type == CapturedMediaType.video)
          .toList(growable: false);
      setState(() {
        _videos = vids;
        _selectedVideoPath ??= vids.isNotEmpty ? vids.first.path : null;
      });
    } catch (_) {}
  }

  Future<void> _dictateCaptionLine() async {
    if (_isDictating) return;
    setState(() {
      _isDictating = true;
      _errorMessage = null;
      _statusMessage = 'Listening on-device... Speak one caption phrase.';
    });
    try {
      final spoken = await _cameraClient.dictateSpeechOnce(
        localeTag: _language == 'hi' ? 'hi-IN' : 'en-IN',
      );
      if (!mounted) return;
      final clean = spoken.trim();
      if (clean.isEmpty) {
        setState(() {
          _isDictating = false;
          _statusMessage = 'No speech recognized.';
        });
        return;
      }
      final startMs = _segments.isEmpty ? 0 : _segments.last.endMs + 200;
      final estMs = (clean.split(RegExp(r'\s+')).length * 420).clamp(1500, 7000);
      setState(() {
        _isDictating = false;
        _segments.add(
          CaptionSegment(
            id: 'cap_${DateTime.now().millisecondsSinceEpoch}',
            startMs: startMs,
            endMs: startMs + estMs,
            text: clean,
            language: _language,
          ),
        );
        _statusMessage = 'Added dictated caption offline.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDictating = false;
        _statusMessage = null;
        _errorMessage = '$e';
      });
    }
  }

  Future<void> _importSrtFromFile() async {
    try {
      final raw = await _cameraClient.pickTextFileContent();
      if (!mounted || raw == null) return;
      final decoded = CaptionSrtCodec.decode(raw, language: _language);
      if (decoded.isEmpty) {
        setState(() => _errorMessage = 'Selected file contained no valid SRT blocks.');
        return;
      }
      setState(() {
        _segments = decoded;
        _errorMessage = null;
        _statusMessage = 'Imported ${decoded.length} SRT lines from file.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'File import failed: $e');
    }
  }

  Future<void> _importSrtDialog() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => _ImportSrtDialog(initialText: clip?.text ?? ''),
    );
    if (raw == null || !mounted) return;
    final decoded = CaptionSrtCodec.decode(raw, language: _language);
    if (decoded.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No valid SRT blocks found.')),
      );
      return;
    }
    setState(() {
      _segments = decoded;
      _errorMessage = null;
      _statusMessage = 'Imported ${decoded.length} SRT subtitle lines offline.';
    });
  }

  Future<void> _addOrEditSegment({CaptionSegment? existing, int? index}) async {
    final defaultStart = existing?.startMs ??
        (_segments.isEmpty ? 0 : _segments.last.endMs + 200);
    final updated = await showDialog<CaptionSegment>(
      context: context,
      builder: (_) => _CaptionLineDialog(
        existing: existing,
        defaultStartMs: defaultStart,
        language: _language,
      ),
    );
    if (updated == null || !mounted) return;
    setState(() {
      if (index != null) {
        _segments[index] = updated;
      } else {
        _segments.add(updated);
      }
      _segments.sort((a, b) => a.startMs.compareTo(b.startMs));
    });
  }

  Future<void> _exportSrtFile() async {
    final srt = CaptionSrtCodec.encode(_segments);
    if (srt.trim().isEmpty) return;
    await _cameraClient.shareTextFile(
      'captions_${DateTime.now().millisecondsSinceEpoch}.srt',
      srt,
    );
  }

  Future<void> _copySrt() async {
    final srt = CaptionSrtCodec.encode(_segments);
    if (srt.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: srt));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('SRT subtitles copied to clipboard.')),
    );
  }

  Future<void> _saveToProjectAndOpenEditor() async {
    final project = widget.initialProject;
    if (project == null) return;
    final subOverlays = CaptionSrtCodec.toTextOverlays(_segments);
    final preserved = project.textOverlays
        .where((t) => !t.id.startsWith('sub_'))
        .toList();
    final updated = project.copyWith(
      captions: _segments,
      textOverlays: [...preserved, ...subOverlays],
      updatedAt: DateTime.now().toUtc(),
    );
    await _cameraClient.saveProjectJson(
      updated.id,
      jsonEncode(updated.toJson()),
    );
    await ref.read(projectsProvider.notifier).refresh();
    if (!mounted) return;

    final pPath = updated.tracks
        .where((t) => t.role == TrackRole.primaryVideo)
        .expand((t) => t.clips)
        .firstOrNull
        ?.sourceUri;
    final freezePath = updated.tracks
        .where((t) => t.role == TrackRole.freezeFrame)
        .expand((t) => t.clips)
        .firstOrNull
        ?.sourceUri;
    final sPath = updated.tracks
        .where((t) => t.role == TrackRole.secondaryVideo)
        .expand((t) => t.clips)
        .firstOrNull
        ?.sourceUri;
    if (pPath != null && sPath != null) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => DualVideoEditorScreen(
            primaryVideoPath: pPath,
            secondaryVideoPath: sPath,
            existingProject: updated,
          ),
        ),
      );
    } else if (freezePath != null && sPath != null) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => FreezeFrameEditorScreen(
            backgroundPhotoPath: freezePath,
            reactionVideoPath: sPath,
            existingProject: updated,
          ),
        ),
      );
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _burnSingleVideoCaptions() async {
    final path = _selectedVideoPath;
    if (path == null || _segments.isEmpty) return;
    final overlays = CaptionSrtCodec.toTextOverlays(_segments)
        .map(
          (t) => TextOverlaySpec(
            text: t.text,
            normalizedX: t.normalizedX,
            normalizedY: t.normalizedY,
            fontSize: t.fontSize,
            colorValue: t.colorValue,
            backgroundColorValue: t.backgroundColorValue,
            startMs: t.startMs,
            endMs: t.endMs,
          ),
        )
        .toList(growable: false);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExportScreen(
          proRequest: ProVideoExportRequest(
            primaryPath: path,
            secondaryPath: path,
            isSplitScreen: false,
            isCircle: false,
            normalizedX: 0,
            normalizedY: 0,
            scale: 0.0,
            textOverlays: overlays,
            outputWidth: 720,
            outputHeight: 1280,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canExport = _segments.isNotEmpty && _selectedVideoPath != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Captions & SRT Studio'),
        actions: [
          IconButton(
            tooltip: 'Export .srt file',
            icon: const Icon(Icons.share),
            onPressed: _segments.isEmpty ? null : _exportSrtFile,
          ),
          IconButton(
            tooltip: 'Copy SRT',
            icon: const Icon(Icons.copy),
            onPressed: _segments.isEmpty ? null : _copySrt,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(_addOrEditSegment()),
        icon: const Icon(Icons.add),
        label: const Text('Add Line'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          if (_videos.isNotEmpty && widget.initialProject == null)
            Card(
              child: ListTile(
                leading: const Icon(Icons.videocam, color: Colors.amber),
                title: const Text('Source Video Clip'),
                subtitle: Text(
                  _selectedVideoPath?.split('/').last ?? 'Select MP4',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: PopupMenuButton<String>(
                  icon: const Icon(Icons.arrow_drop_down),
                  onSelected: (v) => setState(() => _selectedVideoPath = v),
                  itemBuilder: (_) => _videos
                      .map(
                        (v) => PopupMenuItem<String>(
                          value: v.path,
                          child: Text(
                            v.path.split('/').last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final lang in const [
                ('hinglish', 'Hinglish'),
                ('en', 'English'),
                ('hi', 'Hindi'),
              ])
                ChoiceChip(
                  label: Text(lang.$2),
                  selected: _language == lang.$1,
                  onSelected: (_) => setState(() => _language = lang.$1),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _isDictating ? null : _dictateCaptionLine,
                icon: Icon(_isDictating ? Icons.mic : Icons.mic_none),
                label: Text(_isDictating ? 'Listening...' : 'Dictate Line (Mic)'),
              ),
              OutlinedButton.icon(
                onPressed: _importSrtFromFile,
                icon: const Icon(Icons.file_open),
                label: const Text('Open .srt File'),
              ),
              OutlinedButton.icon(
                onPressed: _importSrtDialog,
                icon: const Icon(Icons.content_paste),
                label: const Text('Paste SRT'),
              ),
              if (widget.initialProject != null)
                FilledButton.tonalIcon(
                  onPressed:
                      _segments.isEmpty ? null : _saveToProjectAndOpenEditor,
                  icon: const Icon(Icons.movie_edit),
                  label: const Text('Attach & Edit Project'),
                )
              else
                FilledButton.tonalIcon(
                  onPressed: canExport ? _burnSingleVideoCaptions : null,
                  icon: const Icon(Icons.download),
                  label: const Text('Burn Captions MP4'),
                ),
            ],
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              _statusMessage!,
              style: const TextStyle(color: Colors.amber, fontSize: 12),
            ),
          ],
          if (_errorMessage != null) ...[
            const SizedBox(height: 10),
            Card(
              color: const Color(0xFF2B1717),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _errorMessage!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (_segments.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'No captions yet.\nUse "Dictate Line (Mic)" on-device, "Open .srt File", "Paste SRT", or "+ Add Line" offline.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            )
          else
            for (var i = 0; i < _segments.length; i++)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(_segments[i].text),
                  subtitle: Text(
                    '${CaptionSrtCodec.formatSrtTime(_segments[i].startMs)} --> ${CaptionSrtCodec.formatSrtTime(_segments[i].endMs)}',
                    style: const TextStyle(color: Colors.amber, fontSize: 11),
                  ),
                  onTap: () => unawaited(
                    _addOrEditSegment(existing: _segments[i], index: i),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.white54),
                    onPressed: () => setState(() => _segments.removeAt(i)),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _ImportSrtDialog extends StatefulWidget {
  const _ImportSrtDialog({required this.initialText});

  final String initialText;

  @override
  State<_ImportSrtDialog> createState() => _ImportSrtDialogState();
}

class _ImportSrtDialogState extends State<_ImportSrtDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import SRT Subtitles'),
      content: SingleChildScrollView(
        child: TextField(
          controller: _controller,
          maxLines: 8,
          minLines: 4,
          decoration: const InputDecoration(
            hintText: '1\n00:00:00,500 --> 00:00:02,500\nWelcome back!',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Import'),
        ),
      ],
    );
  }
}

class _CaptionLineDialog extends StatefulWidget {
  const _CaptionLineDialog({
    required this.defaultStartMs,
    required this.language,
    this.existing,
  });

  final CaptionSegment? existing;
  final int defaultStartMs;
  final String language;

  @override
  State<_CaptionLineDialog> createState() => _CaptionLineDialogState();
}

class _CaptionLineDialogState extends State<_CaptionLineDialog> {
  late final TextEditingController _textCtrl = TextEditingController(
    text: widget.existing?.text ?? '',
  );
  late final TextEditingController _startCtrl = TextEditingController(
    text: ((widget.existing?.startMs ?? widget.defaultStartMs) / 1000.0)
        .toStringAsFixed(1),
  );
  late final TextEditingController _endCtrl = TextEditingController(
    text: ((widget.existing?.endMs ?? (widget.defaultStartMs + 2500)) / 1000.0)
        .toStringAsFixed(1),
  );
  String? _errorText;

  @override
  void dispose() {
    _textCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Caption Line' : 'Edit Caption'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _textCtrl,
              maxLines: 3,
              autofocus: true,
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
              decoration: InputDecoration(
                labelText: 'Subtitle text',
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _startCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Start (sec)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _endCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'End (sec)'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final text = _textCtrl.text.trim();
            if (text.isEmpty) {
              setState(() => _errorText = 'Enter caption text');
              return;
            }
            final sSec = double.tryParse(_startCtrl.text.trim()) ?? 0.0;
            final eSec = double.tryParse(_endCtrl.text.trim()) ?? (sSec + 2.5);
            final sMs = (sSec * 1000).round().clamp(0, 3600000);
            final eMs = (eSec * 1000).round().clamp(sMs + 300, 3600000);
            Navigator.of(context).pop(
              CaptionSegment(
                id: widget.existing?.id ??
                    'cap_${DateTime.now().millisecondsSinceEpoch}',
                startMs: sMs,
                endMs: eMs,
                text: text,
                language: widget.language,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
