import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../../app/app_providers.dart';
import '../editor/dual_video_editor_screen.dart';
import '../editor/export_screen.dart';
import 'creator_api_client.dart';

/// Captions & Subtitles Studio (Milestone G):
/// - Cloud AI Whisper transcription when backend & OPENAI_API_KEY are configured
/// - 100% offline SRT import/paste, inline timing & text editor, SRT export/copy
/// - Timed Media3 MP4 caption burn-in and project caption attachment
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
  bool _isTranscribing = false;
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
    for (final t in p.tracks) {
      if (t.role == TrackRole.primaryVideo && t.clips.isNotEmpty) {
        return t.clips.first.sourceUri;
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

  Future<void> _generateAiCaptions() async {
    final path = _selectedVideoPath;
    if (path == null || path.isEmpty) {
      setState(() => _errorMessage = 'Select a recorded MP4 video first.');
      return;
    }
    final settings = ref.read(backendSettingsProvider);
    final api = CreatorApiClient(
      baseUrl: settings.baseUrl,
      bearerToken: settings.bearerToken,
      devUserId: settings.devUserId,
    );

    setState(() {
      _isTranscribing = true;
      _errorMessage = null;
      _statusMessage = 'Uploading audio/video to NestJS BullMQ worker...';
    });

    try {
      var job = await api.submitCaptionJob(filePath: path, language: _language);
      setState(() => _statusMessage = 'Job ${job.jobId} (${job.queueMode})...');

      for (var i = 0; i < 45; i++) {
        if (!mounted) return;
        if (job.status == 'COMPLETED') {
          setState(() {
            _isTranscribing = false;
            _segments = List<CaptionSegment>.from(job.segments);
            _statusMessage =
                'Generated ${job.segments.length} captions via ${job.queueMode}.';
          });
          return;
        }
        if (job.status == 'FAILED') {
          setState(() {
            _isTranscribing = false;
            _statusMessage = null;
            _errorMessage = job.error ?? 'Caption transcription job failed.';
          });
          return;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
        job = await api.getJobStatus(job.jobId);
      }
      if (mounted) {
        setState(() {
          _isTranscribing = false;
          _errorMessage = 'Transcription job timed out waiting for worker.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTranscribing = false;
        _statusMessage = null;
        _errorMessage = '$e';
      });
    }
  }

  Future<void> _importSrtDialog() async {
    final controller = TextEditingController();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (clip?.text != null) controller.text = clip!.text!;

    if (!mounted) {
      controller.dispose();
      return;
    }
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import SRT Subtitles'),
        content: TextField(
          controller: controller,
          maxLines: 8,
          minLines: 4,
          decoration: const InputDecoration(
            hintText: '1\n00:00:00,500 --> 00:00:02,500\nWelcome back!',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    controller.dispose();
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
    final textCtrl = TextEditingController(text: existing?.text ?? '');
    final defaultStart = existing?.startMs ??
        (_segments.isEmpty ? 0 : _segments.last.endMs + 200);
    final startCtrl = TextEditingController(
      text: (defaultStart / 1000.0).toStringAsFixed(1),
    );
    final endCtrl = TextEditingController(
      text: ((existing?.endMs ?? (defaultStart + 2500)) / 1000.0)
          .toStringAsFixed(1),
    );

    final updated = await showDialog<CaptionSegment>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Caption Line' : 'Edit Caption'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: textCtrl,
                maxLines: 3,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Subtitle text'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: startCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Start (sec)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: endCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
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
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final text = textCtrl.text.trim();
              if (text.isEmpty) return;
              final sSec = double.tryParse(startCtrl.text.trim()) ?? 0.0;
              final eSec = double.tryParse(endCtrl.text.trim()) ?? (sSec + 2.5);
              final sMs = (sSec * 1000).round().clamp(0, 3600000);
              final eMs = (eSec * 1000).round().clamp(sMs + 300, 3600000);
              Navigator.of(ctx).pop(
                CaptionSegment(
                  id: existing?.id ??
                      'cap_${DateTime.now().millisecondsSinceEpoch}',
                  startMs: sMs,
                  endMs: eMs,
                  text: text,
                  language: _language,
                ),
              );
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();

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

    final pPath = _primaryPathFromProject();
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
                onPressed: _isTranscribing ? null : _generateAiCaptions,
                icon: _isTranscribing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome),
                label: const Text('AI Transcribe (Cloud)'),
              ),
              OutlinedButton.icon(
                onPressed: _importSrtDialog,
                icon: const Icon(Icons.subtitles),
                label: const Text('Import SRT (Offline)'),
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
                  'No captions yet.\nUse "AI Transcribe" when connected to the NestJS Whisper backend, or "Import SRT" / "+ Add Line" 100% offline.',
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
