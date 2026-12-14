import 'package:material_ui/material_ui.dart';

import '../auth/auth_models.dart';
import '../chat/agent_visibility.dart';
import '../chat/chat_api.dart';
import '../chat/chat_hub.dart';
import '../chat/models.dart';
import 'agent_chat_page.dart';
import 'agent_list_screen.dart';

/// Signed-in shell: agents -> that agent's chat (History for older ones).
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
  final _visibility = AgentVisibility();

  @override
  void initState() {
    super.initState();
    _hub.refresh();
    _visibility.load();
  }

  @override
  void dispose() {
    _visibility.dispose();
    _hub.dispose();
    super.dispose();
  }

  /// Opens the agent's most recent chat (blank if it has none). The lists
  /// refresh on return so new and renamed chats show up.
  Future<void> _openAgent(Agent agent) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AgentChatPage(
          api: widget.api,
          hub: _hub,
          agent: agent,
          initial: _hub.latestFor(agent.id),
        ),
      ),
    );
    if (mounted) _hub.refresh();
  }

  @override
  Widget build(BuildContext context) => AgentListScreen(
    hub: _hub,
    visibility: _visibility,
    onOpenAgent: _openAgent,
    onSignOut: widget.onSignOut,
    userLabel: widget.user.name ?? widget.user.email,
  );
}
