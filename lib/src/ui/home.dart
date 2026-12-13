import 'package:material_ui/material_ui.dart';

import '../auth/auth_models.dart';
import '../chat/chat_api.dart';
import '../chat/chat_controller.dart';
import '../chat/chat_hub.dart';
import '../chat/models.dart';
import 'agent_chats_screen.dart';
import 'agent_list_screen.dart';
import 'chat_screen.dart';

/// Signed-in shell: agents -> that agent's chats -> chat.
class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.api,
    required this.user,
    required this.onSignOut,
  });

  final ChatApi api;
  final LibreChatUser user;
  final Future<void> Function() onSignOut;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final ChatHub _hub = ChatHub(widget.api);

  @override
  void initState() {
    super.initState();
    _hub.refresh();
  }

  @override
  void dispose() {
    _hub.dispose();
    super.dispose();
  }

  void _openAgent(Agent agent) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AgentChatsScreen(
          hub: _hub,
          agent: agent,
          onOpenChat: (c) => _openChat(agent, c),
          onNewChat: () => _openChat(agent, null),
        ),
      ),
    );
  }

  /// Opens [chat], or a fresh chat with [agent] when null. The lists refresh
  /// on return so new and renamed chats show up.
  Future<void> _openChat(Agent agent, Conversation? chat) async {
    final controller = ChatController(
      api: widget.api,
      agentId: agent.id,
      conversationId: chat?.id,
      title: chat?.title,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ChatScreen(controller: controller, agentName: agent.name),
      ),
    );
    controller.dispose();
    if (mounted) _hub.refresh();
  }

  @override
  Widget build(BuildContext context) => AgentListScreen(
    hub: _hub,
    onOpenAgent: _openAgent,
    onSignOut: widget.onSignOut,
    userLabel: widget.user.name ?? widget.user.email,
  );
}
