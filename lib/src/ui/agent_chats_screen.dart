import 'package:material_ui/material_ui.dart';

import '../chat/chat_hub.dart';
import '../chat/models.dart';
import 'avatar.dart';
import 'chat_format.dart';

/// History: one agent's past chats, newest first, grouped by day. Tap a chat
/// to go back to it, or start a new one.
class AgentChatsScreen extends StatelessWidget {
  const AgentChatsScreen({
    super.key,
    required this.hub,
    required this.agent,
    required this.onOpenChat,
    required this.onNewChat,
    this.clock,
  });

  final ChatHub hub;
  final Agent agent;
  final void Function(Conversation) onOpenChat;
  final VoidCallback onNewChat;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            AgentAvatar(
              name: agent.name,
              api: hub.api,
              avatarUrl: agent.avatarUrl,
              size: 36,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    agent.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'History',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: onNewChat,
        icon: const Icon(Icons.add),
        label: const Text('New chat'),
      ),
      body: ListenableBuilder(
        listenable: hub,
        builder: (context, _) {
          final now = (clock ?? DateTime.now)();
          final chats = hub.chatsFor(agent.id);
          final groups = <String, List<Conversation>>{};
          for (final c in chats) {
            (groups[dayLabel(c.updatedAt, now)] ??= []).add(c);
          }
          return RefreshIndicator(
            onRefresh: hub.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                for (final e in groups.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Text(
                      e.key.toUpperCase(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  for (final c in e.value)
                    InkWell(
                      onTap: () => onOpenChat(c),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              shortTime(c.updatedAt, now),
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                if (chats.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'No chats with ${agent.name} yet. Tap New chat to start one.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
