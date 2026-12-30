import 'dart:async';
import 'dart:convert';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../../app/app_providers.dart';
import '../teleprompter/teleprompter_scripts_screen.dart';
import 'caption_editor_screen.dart';
import 'creator_api_client.dart';

/// Milestone G AI Studio:
/// - Real backend health check (shows exact DB / Redis / AI key status; zero fake states)
/// - AI Script & Hook Writer powered by NestJS Gemini/OpenAI endpoint -> sends straight to Teleprompter
/// - Captions & SRT Studio (Whisper cloud transcription + 100% offline SRT editing/burn-in)
class AiStudioScreen extends ConsumerStatefulWidget {
  const AiStudioScreen({super.key});

  @override
  ConsumerState<AiStudioScreen> createState() => _AiStudioScreenState();
}

class _AiStudioScreenState extends ConsumerState<AiStudioScreen> {
  final TextEditingController _topicController = TextEditingController();
  final CameraEngineClient _cameraClient = CameraEngineClient();

  String _tone = 'Educational';
  String _language = 'hinglish';
  int _durationSec = 60;

  BackendHealthReport? _health;
  bool _checkingHealth = false;
  bool _generating = false;
  AiGeneratedScriptResult? _scriptResult;
  String? _scriptError;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshHealth());
  }

  @override
  void dispose() {
    _topicController.dispose();
    super.dispose();
  }

  CreatorApiClient _api() {
    final cfg = ref.read(backendSettingsProvider);
    return CreatorApiClient(
      baseUrl: cfg.baseUrl,
      bearerToken: cfg.bearerToken,
      devUserId: cfg.devUserId,
    );
  }

  Future<void> _refreshHealth() async {
    setState(() => _checkingHealth = true);
    final report = await _api().checkHealth();
    if (!mounted) return;
    setState(() {
      _health = report;
      _checkingHealth = false;
    });
  }

  Future<void> _generateScript() async {
    final topic = _topicController.text.trim();
    if (topic.isEmpty) {
      setState(() => _scriptError = 'Enter a video topic first.');
      return;
    }
    setState(() {
      _generating = true;
      _scriptError = null;
    });

    try {
      final result = await _api().generateScript(
        topic: topic,
        tone: _tone,
        language: _language,
        durationSeconds: _durationSec,
      );
      if (!mounted) return;
      setState(() {
        _generating = false;
        _scriptResult = result;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _scriptError = '$e';
      });
    }
  }

  Future<void> _sendToTeleprompter(AiGeneratedScriptResult result) async {
    final now = DateTime.now().toUtc();
    final topic = _topicController.text.trim();
    final script = TeleprompterScript(
      id: 'ai_${now.millisecondsSinceEpoch}',
      title: topic.isEmpty ? 'AI Script' : topic,
      body: result.script,
      createdAt: now,
      updatedAt: now,
      scrollSpeed: 95.0,
      fontSize: 22.0,
      opacity: 0.84,
    );
    await _cameraClient.saveScriptJson(script.id, jsonEncode(script.toJson()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saved "${script.title}" to Teleprompter Scripts.'),
        action: SnackBarAction(
          label: 'View Scripts',
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TeleprompterScriptsScreen(),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openServerDialog() async {
    final cfg = ref.read(backendSettingsProvider);
    final urlCtrl = TextEditingController(text: cfg.baseUrl);
    final tokenCtrl = TextEditingController(text: cfg.bearerToken);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Backend Server'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: 'NestJS API Base URL',
                hintText: 'http://127.0.0.1:3000/api/v1',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: tokenCtrl,
              decoration: const InputDecoration(
                labelText: 'Firebase Bearer Token (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true && mounted) {
      ref.read(backendSettingsProvider.notifier).state = cfg.copyWith(
        baseUrl: urlCtrl.text.trim(),
        bearerToken: tokenCtrl.text.trim(),
      );
      unawaited(_refreshHealth());
    }
    urlCtrl.dispose();
    tokenCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final health = _health;
    final isOnline = health?.reachable == true;
    final serverUrl = ref.watch(backendSettingsProvider).baseUrl;

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Studio'),
        actions: [
          IconButton(
            tooltip: 'Configure Backend Server',
            icon: const Icon(Icons.settings_ethernet),
            onPressed: _openServerDialog,
          ),
          IconButton(
            tooltip: 'Check Backend Health',
            icon: const Icon(Icons.refresh),
            onPressed: _checkingHealth ? null : _refreshHealth,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    isOnline ? Icons.cloud_done : Icons.cloud_off,
                    color: isOnline
                        ? Colors.greenAccent
                        : const Color(0xFFFFB300),
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isOnline
                              ? 'Backend Online'
                              : 'Backend Unreachable (Offline Ready)',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isOnline
                              ? 'DB: ${health!.database ? "up" : "down"} • '
                                  'Redis: ${health.redis ? "up" : "down"} • '
                                  'Scripts: ${health.aiScriptConfigured ? "ready" : "needs API key"} • '
                                  'Whisper: ${health.aiCaptionsConfigured ? "ready" : "needs key"}'
                              : 'Server: $serverUrl\nOffline SRT captions & Teleprompter Scripts remain available.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CaptionEditorScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.closed_caption),
                  label: const Text('Captions & SRT'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TeleprompterScriptsScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.subtitles),
                  label: const Text('Saved Scripts'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'AI Script & Hook Writer',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _topicController,
            maxLines: 2,
            minLines: 1,
            decoration: const InputDecoration(
              labelText: 'Video Topic / Idea',
              hintText: 'e.g. Dual camera BTS setup under budget',
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tone in const [
                'Educational',
                'Storytelling',
                'Tech Review',
                'Fast Hook',
              ])
                ChoiceChip(
                  label: Text(tone),
                  selected: _tone == tone,
                  onSelected: (_) => setState(() => _tone = tone),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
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
              for (final sec in const [30, 60, 90])
                ChoiceChip(
                  label: Text('${sec}s'),
                  selected: _durationSec == sec,
                  onSelected: (_) => setState(() => _durationSec = sec),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _generating ? null : _generateScript,
            icon: _generating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            label: const Text('Generate Script & Hooks'),
          ),
          if (_scriptError != null) ...[
            const SizedBox(height: 12),
            Card(
              color: const Color(0xFF2B1717),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _scriptError!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ),
            ),
          ],
          if (_scriptResult != null) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Generated (${_scriptResult!.provider})',
                          style: const TextStyle(
                            color: Color(0xFFFFB300),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Copy script',
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: _scriptResult!.script),
                            );
                          },
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              unawaited(_sendToTeleprompter(_scriptResult!)),
                          icon: const Icon(Icons.subtitles, size: 16),
                          label: const Text('Teleprompter'),
                        ),
                      ],
                    ),
                    if (_scriptResult!.hooks.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Hooks:',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      for (final hook in _scriptResult!.hooks)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('• $hook'),
                        ),
                    ],
                    const SizedBox(height: 10),
                    const Text(
                      'Script:',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(_scriptResult!.script),
                    if (_scriptResult!.hashtags.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        _scriptResult!.hashtags.join(' '),
                        style: const TextStyle(
                          color: Colors.lightBlueAccent,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
