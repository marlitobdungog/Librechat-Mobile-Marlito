import 'package:material_ui/material_ui.dart';

import '../chat/chat_api.dart';
import '../chat/models.dart';
import 'avatar.dart';

/// Chats, newest first, grouped by day. Search filters loaded chats
/// (server search needs Meilisearch, which most self-hosts don't run).
class ChatListScreen extends StatefulWidget {
  const ChatListScreen({
    super.key,
    required this.api,
    required this.agentName,
    required this.onOpen,
    required this.onNewChat,
    required this.onSignOut,
    this.userLabel,
    this.clock,
  });

  final ChatApi api;
  final String? Function(String? agentId) agentName;
  final Future<void> Function(Conversation) onOpen;
  final Future<void> Function() onNewChat;
  final Future<void> Function() onSignOut;
  final String? userLabel;
  final DateTime Function()? clock;

  @override
  State<ChatListScreen> createState() => ChatListScreenState();
}

class ChatListScreenState extends State<ChatListScreen> {
  final _convos = <Conversation>[];
  final _scroll = ScrollController();
  String? _cursor;
  bool _loading = false;
  bool _done = false;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) _loadMore();
    });
    refresh();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    _cursor = null;
    _done = false;
    _convos.clear();
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _done) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.api.listConversations(cursor: _cursor);
      _convos.addAll(page.conversations);
      _cursor = page.nextCursor;
      _done = _cursor == null;
    } on Exception catch (e) {
      _error = e is ChatApiException ? e.message : 'Could not load chats.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<(String, List<Conversation>)> _groups() {
    final now = (widget.clock ?? DateTime.now)();
    final today = DateTime(now.year, now.month, now.day);
    final q = _query.trim().toLowerCase();
    final groups = <String, List<Conversation>>{};
    for (final c in _convos) {
      final agent = widget.agentName(c.agentId) ?? '';
      if (q.isNotEmpty && !'${c.title} $agent'.toLowerCase().contains(q)) {
        continue;
      }
      final u = c.updatedAt?.toLocal();
      final day = u == null ? null : DateTime(u.year, u.month, u.day);
      final diff = day == null ? 999 : today.difference(day).inDays;
      final label = switch (diff) {
        <= 0 => 'Today',
        1 => 'Yesterday',
        <= 7 => 'Previous 7 days',
        <= 30 => 'Previous 30 days',
        _ => 'Older',
      };
      (groups[label] ??= []).add(c);
    }
    return [for (final e in groups.entries) (e.key, e.value)];
  }

  String _time(DateTime? t) {
    if (t == null) return '';
    final l = t.toLocal();
    final now = (widget.clock ?? DateTime.now)();
    if (l.year == now.year && l.month == now.month && l.day == now.day) {
      return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    }
    if (now.difference(l).inDays < 7) {
      return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][l.weekday -
          1];
    }
    return '${l.month}/${l.day}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final groups = _groups();
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Chats',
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: widget.onNewChat,
        icon: const Icon(Icons.add),
        label: const Text('New chat'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search chats',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                filled: true,
                fillColor: scheme.surfaceContainerLowest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: scheme.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: scheme.outlineVariant),
                ),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: refresh,
              child: ListView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 96),
                children: [
                  for (final (label, items) in groups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
                      child: Text(
                        label.toUpperCase(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    for (final c in items) _row(context, c),
                  ],
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          TextButton(
                            onPressed: _loadMore,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    ),
                  if (!_loading && _error == null && groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        _query.isEmpty
                            ? 'No chats yet. Tap New chat to start one.'
                            : 'No chats match that search.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Conversation c) {
    final scheme = Theme.of(context).colorScheme;
    final agent = widget.agentName(c.agentId);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        await widget.onOpen(c);
        if (mounted) refresh();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            InitialsAvatar(name: agent ?? 'AI'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _time(c.updatedAt),
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (agent != null)
                    Text(
                      agent,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
    );
  }
}
