import 'package:material_ui/material_ui.dart';

import '../chat/models.dart';
import 'avatar.dart';

/// "Start a chat with…": pick an agent. Pops with the chosen [Agent].
class AgentPickerScreen extends StatefulWidget {
  const AgentPickerScreen({
    super.key,
    required this.loadAgents,
    this.initialAgentId,
  });

  final Future<List<Agent>> Function() loadAgents;
  final String? initialAgentId;

  @override
  State<AgentPickerScreen> createState() => _AgentPickerScreenState();
}

class _AgentPickerScreenState extends State<AgentPickerScreen> {
  late Future<List<Agent>> _agents = widget.loadAgents();
  String? _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialAgentId;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Start a chat with…')),
      body: FutureBuilder<List<Agent>>(
        future: _agents,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return _Message(
              text: 'Could not load agents.',
              action: 'Try again',
              onAction: () => setState(() => _agents = widget.loadAgents()),
            );
          }
          final agents = snap.data!;
          if (agents.isEmpty) {
            return const _Message(
              text: 'No agents yet. Create one in LibreChat on the web, then come back.',
            );
          }
          _selected ??= agents.first.id;
          final chosen = agents.where((a) => a.id == _selected).firstOrNull;
          return Column(
            children: [
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: agents.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final a = agents[i];
                    final selected = a.id == _selected;
                    return Material(
                      color: scheme.surfaceContainerLowest,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: selected
                              ? scheme.primary
                              : scheme.outlineVariant,
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() => _selected = a.id),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              InitialsAvatar(name: a.name, size: 44),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      a.name,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (a.description?.isNotEmpty ?? false)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Text(
                                          a.description!,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    if (a.tools.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            for (final t in a.tools.take(4))
                                              _Chip(label: _toolLabel(t)),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (selected)
                                Icon(
                                  Icons.check,
                                  color: scheme.primary,
                                  semanticLabel: 'Selected',
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      onPressed: chosen == null
                          ? null
                          : () => Navigator.of(context).pop(chosen),
                      child: Text('Start chat with ${chosen?.name ?? '…'}'),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static String _toolLabel(String t) {
    final base = t.split('_mcp_').first.replaceAll('_', ' ');
    return base.isEmpty ? t : base[0].toUpperCase() + base.substring(1);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(label, style: const TextStyle(fontSize: 11)),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (action != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: TextButton(onPressed: onAction, child: Text(action!)),
            ),
        ],
      ),
    ),
  );
}
