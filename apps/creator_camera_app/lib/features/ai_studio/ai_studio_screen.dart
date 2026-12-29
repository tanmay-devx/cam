import 'package:material_ui/material_ui.dart';

import '../teleprompter/teleprompter_scripts_screen.dart';

/// Milestone C honest AI Studio shell.
///
/// Clearly communicates that AI Script Writer, Hinglish Captions, and Hook
/// generation require the Milestone G/H backend (no fake AI responses shown),
/// while offering offline access to local Teleprompter Scripts.
class AiStudioScreen extends StatelessWidget {
  const AiStudioScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI Studio')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(
                    Icons.cloud_off,
                    color: Color(0xFFFFB300),
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Offline Mode Active',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Cloud AI transcription and script generation connect in Milestone G/H. Recording and editing remain 100% available offline.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Upcoming AI Tools (Milestone G)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          const _RoadmapToolCard(
            icon: Icons.closed_caption,
            title: 'AI Captions (Hindi / English / Hinglish)',
            description:
                'Speech-to-text subtitles with editable timing, SRT export, and burned-in captions.',
          ),
          const SizedBox(height: 8),
          const _RoadmapToolCard(
            icon: Icons.edit_note,
            title: 'AI Script & Hook Generator',
            description:
                'Short-form hooks, educational scripts, descriptions, and hashtags sent straight to Teleprompter.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TeleprompterScriptsScreen(),
                ),
              );
            },
            icon: const Icon(Icons.subtitles),
            label: const Text('Open Offline Teleprompter Scripts'),
          ),
        ],
      ),
    );
  }
}

class _RoadmapToolCard extends StatelessWidget {
  const _RoadmapToolCard({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFFFFB300)),
        title: Text(title),
        subtitle: Text(
          description,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        trailing: const Chip(label: Text('Milestone G')),
      ),
    );
  }
}
