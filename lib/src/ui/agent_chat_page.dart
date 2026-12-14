import 'package:material_ui/material_ui.dart';

import '../chat/chat_api.dart';
import '../chat/chat_controller.dart';
import '../chat/chat_hub.dart';
import '../chat/models.dart';
import 'agent_chats_screen.dart';
import 'chat_screen.dart';

/// One continuous chat per agent. Opens the agent's most recent chat (or a
/// blank one). The header's New chat starts fresh and History goes back to
/// older chats; both swap the chat shown here without leaving the page.
class AgentChatPage extends StatefulWidget {
  const AgentChatPage({
    super.key,
    required this.api,
    required this.hub,
    required this.agent,
    this.initial,
  });

  final ChatApi api;
  final ChatHub hub;
  final Agent agent;

  /// The chat to open; null starts a blank one.
  final Conversation? initial;

  @override
  State<AgentChatPage> createState() => _AgentChatPageState();
}

class _AgentChatPageState extends State<AgentChatPage> {
  late ChatController _c = _make(widget.initial);

  ChatController _make(Conversation? chat) => ChatController(
    api: widget.api,
    agentId: widget.agent.id,
    conversationId: chat?.id,
    title: chat?.title,
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _switchTo(Conversation? chat) {
    final old = _c;
    setState(() => _c = _make(chat));
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _newChat() {
    // Already on a blank chat: nothing to start.
    if (_c.conversationId == null && _c.items.isEmpty) return;
    widget.hub.refresh();
    _switchTo(null);
  }

  Future<void> _history() async {
    widget.hub.refresh();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => AgentChatsScreen(
          hub: widget.hub,
          agent: widget.agent,
          onOpenChat: (chat) {
            Navigator.of(ctx).pop();
            if (chat.id != _c.conversationId) _switchTo(chat);
          },
          onNewChat: () {
            Navigator.of(ctx).pop();
            _newChat();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ChatScreen(
    key: ObjectKey(_c),
    controller: _c,
    agentName: widget.agent.name,
    avatarUrl: widget.agent.avatarUrl,
    onNewChat: _newChat,
    onHistory: _history,
  );
}
