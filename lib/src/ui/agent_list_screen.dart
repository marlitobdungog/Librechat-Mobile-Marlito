import 'package:material_ui/material_ui.dart';

import '../chat/agent_visibility.dart';
import '../chat/chat_hub.dart';
import '../chat/models.dart';
import '../chat/unread_tracker.dart';
import 'avatar.dart';
import 'chat_format.dart';

/// First page: your agents, like a messenger inbox. The agent you talked to
/// most recently is on top and shows its latest chat title under the name.
class AgentListScreen extends StatefulWidget {
  const AgentListScreen({
    super.key,
    required this.hub,
    required this.visibility,
    this.unread,
    required this.onOpenAgent,
    required this.onSignOut,
    this.userLabel,
    this.clock,
  });

  final ChatHub hub;
  final AgentVisibility visibility;

  /// Marks agents with something new; no marks when null.
  final UnreadTracker? unread;
  final void Function(Agent) onOpenAgent;
  final Future<void> Function() onSignOut;
  final String? userLabel;
  final DateTime Function()? clock;

  @override
  State<AgentListScreen> createState() => _AgentListScreenState();
}

class _AgentListScreenState extends State<AgentListScreen> {
  String _query = '';
  bool _showHidden = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Agents',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Account',
            icon: const Icon(Icons.person_outline),
            onSelected: (_) => widget.onSignOut(),
            itemBuilder: (_) => [
              if (widget.userLabel != null)
                PopupMenuItem(enabled: false, child: Text(widget.userLabel!)),
              const PopupMenuItem(value: 'out', child: Text('Sign out')),
            ],
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.hub,
          widget.visibility,
          ?widget.unread,
        ]),
        builder: (context, _) {
          final hub = widget.hub;
          if (!hub.loaded) {
            if (hub.error != null) {
              return _Message(
                text: hub.error!,
                action: 'Try again',
                onAction: hub.refresh,
              );
            }
            return const Center(child: CircularProgressIndicator());
          }
          final now = (widget.clock ?? DateTime.now)();
          final q = _query.trim().toLowerCase();
          final auto = hub.subagentIds;
          bool hidden(Agent a) => widget.visibility.isHidden(a.id, auto);
          final all = hub.agentsByActivity();
          final hiddenCount = all.where(hidden).length;
          final agents = [
            for (final a in all)
              if (((_showHidden && hiddenCount > 0) || !hidden(a)) &&
                  (q.isEmpty || a.name.toLowerCase().contains(q)))
                a,
          ];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Search agents',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: scheme.surfaceContainerHigh,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: hub.refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      for (final a in agents)
                        _row(context, a, now, hidden(a), auto.contains(a.id)),
                      if (hub.error != null)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            hub.error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: scheme.error),
                          ),
                        ),
                      if (hiddenCount > 0)
                        Center(
                          child: TextButton(
                            onPressed: () =>
                                setState(() => _showHidden = !_showHidden),
                            child: Text(
                              _showHidden
                                  ? 'Hide hidden agents'
                                  : 'Show hidden agents ($hiddenCount)',
                            ),
                          ),
                        ),
                      if (agents.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            hub.agents.isEmpty
                                ? 'No agents yet. Create one in LibreChat on the web, then pull down to refresh.'
                                : q.isNotEmpty
                                ? 'No agents match that search.'
                                : 'All your agents are hidden.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _menu(Agent a, bool hidden, bool isSubagent) async {
    final choice = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                a.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: isSubagent
                  ? const Text('Another agent delegates work to this one.')
                  : null,
            ),
            ListTile(
              leading: Icon(
                hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              title: Text(hidden ? 'Show in list' : 'Hide from list'),
              onTap: () => Navigator.of(ctx).pop(!hidden),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    if (choice) {
      // Collapse so the agent visibly disappears.
      if (mounted) setState(() => _showHidden = false);
      await widget.visibility.hide(a.id);
    } else {
      await widget.visibility.show(a.id);
    }
  }

  Widget _row(
    BuildContext context,
    Agent a,
    DateTime now,
    bool hidden,
    bool isSubagent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final latest = widget.hub.latestFor(a.id);
    final subtitle = latest?.title ?? 'No chats yet';
    final isNew = widget.unread?.isUnread(a.id, latest) ?? false;
    return InkWell(
      onTap: () => widget.onOpenAgent(a),
      onLongPress: () => _menu(a, hidden, isSubagent),
      child: Opacity(
        opacity: hidden ? 0.55 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              AgentAvatar(
                name: a.name,
                api: widget.hub.api,
                avatarUrl: a.avatarUrl,
                size: 56,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        color: isNew
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                        fontWeight: isNew ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              if (isNew && !hidden) ...[
                const SizedBox(width: 8),
                Container(
                  key: const ValueKey('unread-dot'),
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
              if (hidden) ...[
                const SizedBox(width: 8),
                Text(
                  'Hidden',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ] else if (latest != null) ...[
                const SizedBox(width: 8),
                Text(
                  shortTime(latest.updatedAt, now),
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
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
