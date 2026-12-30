import 'dart:convert';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import 'teleprompter_timing.dart';

/// Offline script manager: create, edit, rename, delete, and select a script.
class TeleprompterScriptsScreen extends StatefulWidget {
  const TeleprompterScriptsScreen({super.key, this._client});

  final CameraEngineClient? _client;

  @override
  State<TeleprompterScriptsScreen> createState() =>
      _TeleprompterScriptsScreenState();
}

class _TeleprompterScriptsScreenState extends State<TeleprompterScriptsScreen> {
  late final CameraEngineClient _client =
      widget._client ?? CameraEngineClient();
  late Future<List<TeleprompterScript>> _scriptsFuture;

  @override
  void initState() {
    super.initState();
    _scriptsFuture = _loadScripts();
  }

  Future<List<TeleprompterScript>> _loadScripts() async {
    final rawList = await _client.loadAllScriptsJson();
    final scripts = <TeleprompterScript>[];
    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw) as Map<String, Object?>;
        scripts.add(TeleprompterScript.fromJson(decoded));
      } catch (_) {
        // Skip malformed scripts safely.
      }
    }
    return scripts;
  }

  void _reload() {
    setState(() {
      _scriptsFuture = _loadScripts();
    });
  }

  Future<void> _openEditor({TeleprompterScript? existing}) async {
    final titleController = TextEditingController(text: existing?.title ?? '');
    final bodyController = TextEditingController(text: existing?.body ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1B20),
        title: Text(existing == null ? 'New Script' : 'Edit Script'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  hintText: 'e.g. YouTube Intro',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: bodyController,
                maxLines: 8,
                minLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Script text',
                  hintText: 'Write or paste your script here...',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true) {
      final now = DateTime.now().toUtc();
      final title = titleController.text.trim().isEmpty
          ? 'Untitled Script'
          : titleController.text.trim();
      final script = TeleprompterScript(
        id: existing?.id ?? 'scr_${now.millisecondsSinceEpoch}',
        title: title,
        body: bodyController.text,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        scrollSpeed: existing?.scrollSpeed ?? 95.0,
        fontSize: existing?.fontSize ?? 22.0,
        opacity: existing?.opacity ?? 0.65,
        mirrored: existing?.mirrored ?? false,
      );
      await _client.saveScriptJson(script.id, jsonEncode(script.toJson()));
      _reload();
    }
    titleController.dispose();
    bodyController.dispose();
  }

  Future<void> _deleteScript(TeleprompterScript script) async {
    await _client.deleteScriptJson(script.id);
    _reload();
  }

  Future<void> _duplicateScript(TeleprompterScript script) async {
    final now = DateTime.now().toUtc();
    final copy = TeleprompterScript(
      id: 'scr_${now.millisecondsSinceEpoch}',
      title: '${script.title} (Copy)',
      body: script.body,
      createdAt: now,
      updatedAt: now,
      scrollSpeed: script.scrollSpeed,
      fontSize: script.fontSize,
      opacity: script.opacity,
      mirrored: script.mirrored,
    );
    await _client.saveScriptJson(copy.id, jsonEncode(copy.toJson()));
    _reload();
  }

  Future<void> _pasteClipboardScript() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clip?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clipboard is empty.')),
      );
      return;
    }
    final now = DateTime.now().toUtc();
    final firstLine = text.split('\n').first.trim();
    final title = firstLine.length > 36
        ? '${firstLine.substring(0, 36)}...'
        : (firstLine.isEmpty ? 'Imported Script' : firstLine);
    final script = TeleprompterScript(
      id: 'scr_${now.millisecondsSinceEpoch}',
      title: title,
      body: text,
      createdAt: now,
      updatedAt: now,
      scrollSpeed: 95.0,
      fontSize: 22.0,
      opacity: 0.84,
      mirrored: false,
    );
    await _client.saveScriptJson(script.id, jsonEncode(script.toJson()));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Teleprompter Scripts'),
        actions: [
          IconButton(
            tooltip: 'Paste script from clipboard',
            icon: const Icon(Icons.content_paste),
            onPressed: _pasteClipboardScript,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('New Script'),
      ),
      body: FutureBuilder<List<TeleprompterScript>>(
        future: _scriptsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Text(
                'Failed to load scripts: ${snapshot.error}',
                style: const TextStyle(color: Colors.redAccent),
              ),
            );
          }
          final scripts = snapshot.data ?? const <TeleprompterScript>[];
          if (scripts.isEmpty) {
            return const Center(
              child: Text(
                'No scripts yet.\nTap "New Script" to write or paste one.',
                style: TextStyle(color: Colors.white70),
                textAlign: TextAlign.center,
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            itemCount: scripts.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final script = scripts[index];
              final words = tokenizeScriptWords(script.body);
              final wpm = scrollSpeedToWpm(script.scrollSpeed);
              final estMs = estimateRemainingMs(words, fromIndex: 0, wpm: wpm);
              final preview = script.body.replaceAll('\n', ' ').trim();
              return Card(
                color: const Color(0xFF1B1B20),
                child: ListTile(
                  leading: const Icon(Icons.description, color: Colors.amber),
                  title: Text(
                    script.title,
                    style: const TextStyle(color: Colors.white),
                  ),
                  subtitle: Text(
                    preview.isEmpty
                        ? '(Empty script)'
                        : '${words.length} words • ~${formatPromptDuration(estMs)} @ ${wpm.round()} WPM\n$preview',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                  onTap: () => Navigator.of(context).pop(script),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) {
                      if (action == 'edit') {
                        _openEditor(existing: script);
                      } else if (action == 'duplicate') {
                        _duplicateScript(script);
                      } else if (action == 'delete') {
                        _deleteScript(script);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text('Edit / Rename'),
                      ),
                      PopupMenuItem(
                        value: 'duplicate',
                        child: Text('Duplicate'),
                      ),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
