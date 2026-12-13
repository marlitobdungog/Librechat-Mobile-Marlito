import 'package:material_ui/material_ui.dart';

import '../auth/auth_models.dart';
import '../chat/chat_api.dart';
import '../chat/chat_controller.dart';
import '../chat/models.dart';
import 'agent_picker_screen.dart';
import 'chat_list_screen.dart';
import 'chat_screen.dart';

/// Signed-in shell: chat list -> agent picker -> chat.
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
  Map<String, Agent> _agents = {};
  Future<List<Agent>>? _loading;
  String? _lastAgentId;

  @override
  void initState() {
    super.initState();
    _loadAgents();
  }

  Future<List<Agent>> _loadAgents() => _loading ??= widget.api
      .listAgents()
      .then((list) {
        if (mounted) setState(() => _agents = {for (final a in list) a.id: a});
        return list;
      })
      .whenComplete(() => _loading = null);

  Future<void> _openChat(ChatController controller, String agentName) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ChatScreen(controller: controller, agentName: agentName),
      ),
    );
    controller.dispose();
  }

  Future<void> _newChat() async {
    final agent = await Navigator.of(context).push<Agent>(
      MaterialPageRoute(
        builder: (_) => AgentPickerScreen(
          loadAgents: _loadAgents,
          initialAgentId: _lastAgentId,
        ),
      ),
    );
    if (agent == null || !mounted) return;
    _lastAgentId = agent.id;
    await _openChat(
      ChatController(api: widget.api, agentId: agent.id),
      agent.name,
    );
  }

  Future<void> _open(Conversation c) async {
    final agentId = c.agentId;
    if (agentId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This chat was not made with an agent. Open it on the web.',
          ),
        ),
      );
      return;
    }
    await _openChat(
      ChatController(
        api: widget.api,
        agentId: agentId,
        conversationId: c.id,
        title: c.title,
      ),
      _agents[agentId]?.name ?? 'Agent',
    );
  }

  @override
  Widget build(BuildContext context) => ChatListScreen(
    api: widget.api,
    agentName: (id) => id == null ? null : _agents[id]?.name,
    onOpen: _open,
    onNewChat: _newChat,
    onSignOut: widget.onSignOut,
    userLabel: widget.user.name ?? widget.user.email,
  );
}
