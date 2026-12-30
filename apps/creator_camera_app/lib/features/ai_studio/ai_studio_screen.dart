import 'dart:async';
import 'dart:convert';

import 'package:camera_engine/camera_engine.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:project_model/project_model.dart';

import '../teleprompter/teleprompter_scripts_screen.dart';
import '../teleprompter/teleprompter_timing.dart';
import 'caption_editor_screen.dart';

/// 100% On-Device Creator Tools Studio (Tab 3):
/// - Zero login, zero server, zero internet dependency
/// - Offline Script Template Builder (tailored to target WPM & seconds)
/// - On-device Android mic speech dictation -> Teleprompter
/// - Offline Captions & SRT Subtitle Studio + Media3 burn-in
class AiStudioScreen extends StatefulWidget {
  const AiStudioScreen({super.key});

  @override
  State<AiStudioScreen> createState() => _AiStudioScreenState();
}

class _AiStudioScreenState extends State<AiStudioScreen> {
  final TextEditingController _topicCtrl = TextEditingController();
  final TextEditingController _scriptCtrl = TextEditingController();
  final CameraEngineClient _cameraClient = CameraEngineClient();

  String _tone = 'Tutorial';
  String _language = 'hinglish';
  int _durationSec = 60;
  List<String> _hooks = const [];
  bool _isDictating = false;
  String? _status;

  @override
  void dispose() {
    _topicCtrl.dispose();
    _scriptCtrl.dispose();
    super.dispose();
  }

  void _buildOfflineOutline() {
    final topic = _topicCtrl.text.trim().isEmpty
        ? 'my creator setup'
        : _topicCtrl.text.trim();
    final isHinglish = _language == 'hinglish';

    final hooks = switch (_tone) {
      'Fast Hook' => isHinglish
          ? [
              'Agar aap $topic try kar rahe ho, toh yeh galti bilkul mat karna!',
              '30 seconds mein $topic ka real breakdown dekho.',
              'Sab log $topic ke baare mein yeh baat miss kar dete hain:',
            ]
          : [
              'Stop scrolling if you are working on $topic — watch this mistake first.',
              'The 30-second breakdown of $topic nobody talks about.',
              'Here is why $topic changes everything:',
            ],
      'Product Review' => isHinglish
          ? [
              '$topic worth it hai ya sirf hype? Honest test result dekho.',
              'Maine $topic real daily use mein test kiya — yeh raha verdict.',
              '$topic lene se pehle yeh 3 points zaroor check karo:',
            ]
          : [
              'Is $topic actually worth your money? Real-world test results.',
              'Three things I noticed after testing $topic:',
              'Honest pros and cons of $topic in $_durationSec seconds:',
            ],
      'Storytelling' => isHinglish
          ? [
              'Jab maine pehli baar $topic start kiya, mujhe lagta tha yeh impossible hai.',
              'Yeh choti si kahani batati hai $topic mein sabse bada twist kya tha.',
              'Aaj dikhata hoon $topic ke peeche ki real behind-the-scenes story.',
            ]
          : [
              'When I first started with $topic, everything went wrong.',
              'Here is the real story behind $topic:',
              'Let me show you what actually happened during $topic.',
            ],
      _ => isHinglish
          ? [
              'Aaj seekhte hain $topic bilkul step-by-step aur aasaan bhasha mein.',
              '$topic master karne ke 3 practical steps:',
              'Beginner ho ya pro — $topic ka yeh tareeka time bachayega:',
            ]
          : [
              'Here is a fast step-by-step guide to $topic.',
              '3 practical steps to nail $topic today:',
              'Learn $topic in $_durationSec seconds without guesswork:',
            ],
    };

    final body = isHinglish
        ? '${hooks.first}\n\n'
            'Point 1: $topic shuru karne se pehle apna main angle clear rakho.\n\n'
            'Point 2: Lighting, framing aur audio clear rakho taaki viewer end tak ruke.\n\n'
            'Point 3: Short aur crisp points mein apna final result dikhao — '
            'agar helpful laga toh save aur share zaroor karna!'
        : '${hooks.first}\n\n'
            'Step 1: Start with a clear visual of $topic in the first 3 seconds.\n\n'
            'Step 2: Walk through the key detail and show a close-up reaction.\n\n'
            'Step 3: Wrap up with one clear takeaway so viewers know what to do next.';

    setState(() {
      _hooks = hooks;
      _scriptCtrl.text = body;
      _status = 'Generated offline template outline (~$_durationSec s @ 95 WPM).';
    });
  }

  Future<void> _dictateScript() async {
    if (_isDictating) return;
    setState(() {
      _isDictating = true;
      _status = 'Listening with on-device speech recognizer... Speak now.';
    });
    try {
      final spoken = await _cameraClient.dictateSpeechOnce(
        localeTag: _language == 'hi' ? 'hi-IN' : 'en-IN',
      );
      if (!mounted) return;
      if (spoken.trim().isNotEmpty) {
        final current = _scriptCtrl.text.trim();
        _scriptCtrl.text =
            current.isEmpty ? spoken.trim() : '$current\n${spoken.trim()}';
      }
      setState(() {
        _isDictating = false;
        _status = spoken.trim().isEmpty
            ? 'No speech captured.'
            : 'Appended dictated speech offline.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDictating = false;
        _status = '$e';
      });
    }
  }

  Future<void> _saveToTeleprompter() async {
    final text = _scriptCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _status = 'Write, dictate, or generate an outline first.');
      return;
    }
    final now = DateTime.now().toUtc();
    final title = _topicCtrl.text.trim().isEmpty
        ? 'Studio Script'
        : _topicCtrl.text.trim();
    final script = TeleprompterScript(
      id: 'scr_${now.millisecondsSinceEpoch}',
      title: title,
      body: text,
      createdAt: now,
      updatedAt: now,
      scrollSpeed: 95.0,
      fontSize: 22.0,
      opacity: 0.84,
    );
    await _cameraClient.saveScriptJson(script.id, jsonEncode(script.toJson()));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Saved "${script.title}" to Teleprompter Scripts.'),
          action: SnackBarAction(
            label: 'Open',
            onPressed: () {
              unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const TeleprompterScriptsScreen(),
                  ),
                ),
              );
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final words = tokenizeScriptWords(_scriptCtrl.text);
    final estMs = estimateRemainingMs(words, fromIndex: 0, wpm: 95.0);

    return Scaffold(
      appBar: AppBar(title: const Text('Creator Studio')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            child: ListTile(
              leading: Icon(Icons.offline_bolt, color: Color(0xFFFFB300)),
              title: Text('100% On-Device Studio'),
              subtitle: Text(
                'Zero login, zero internet, zero cloud servers. Scripts & SRT captions run locally on your phone.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () {
                    unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const CaptionEditorScreen(),
                        ),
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
                    unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const TeleprompterScriptsScreen(),
                        ),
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
            'Offline Script & Hook Builder',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _topicCtrl,
            decoration: const InputDecoration(
              labelText: 'Video Topic',
              hintText: 'e.g. Dual camera BTS vlog tips',
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tone in const [
                'Tutorial',
                'Fast Hook',
                'Product Review',
                'Storytelling',
              ])
                ChoiceChip(
                  label: Text(tone),
                  selected: _tone == tone,
                  onSelected: (_) => setState(() => _tone = tone),
                ),
            ],
          ),
          const SizedBox(height: 6),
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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _buildOfflineOutline,
                icon: const Icon(Icons.edit_note),
                label: const Text('Build Template Outline'),
              ),
              OutlinedButton.icon(
                onPressed: _isDictating ? null : _dictateScript,
                icon: Icon(_isDictating ? Icons.mic : Icons.mic_none),
                label: Text(_isDictating ? 'Listening...' : 'Dictate (Mic)'),
              ),
            ],
          ),
          if (_status != null) ...[
            const SizedBox(height: 8),
            Text(
              _status!,
              style: const TextStyle(color: Colors.amber, fontSize: 12),
            ),
          ],
          if (_hooks.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Tap a hook to copy:',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 4),
            for (final hook in _hooks)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  title: Text(hook),
                  trailing: const Icon(Icons.copy, size: 16),
                  onTap: () {
                    unawaited(Clipboard.setData(ClipboardData(text: hook)));
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(content: Text('Hook copied.')),
                      );
                  },
                ),
              ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _scriptCtrl,
            maxLines: 7,
            minLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Script Draft',
              helperText:
                  '${words.length} words • ~${formatPromptDuration(estMs)} @ 95 WPM',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _saveToTeleprompter,
                  icon: const Icon(Icons.subtitles),
                  label: const Text('Save to Teleprompter'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Copy script',
                onPressed: _scriptCtrl.text.trim().isEmpty
                    ? null
                    : () => unawaited(
                          Clipboard.setData(
                            ClipboardData(text: _scriptCtrl.text.trim()),
                          ),
                        ),
                icon: const Icon(Icons.copy),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
