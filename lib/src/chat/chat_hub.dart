import 'package:flutter/foundation.dart';

import 'chat_api.dart';
import 'models.dart';

/// Agents plus all recent chats, loaded once and shared by the agent list and
/// the per-agent chat list. The server can't filter chats by agent, so chats
/// are loaded in pages and grouped here.
class ChatHub extends ChangeNotifier {
  ChatHub(this.api);

  final ChatApi api;

  List<Agent> agents = const [];
  List<Conversation> conversations = const [];
  bool loading = false;
  bool loaded = false;
  String? error;
  bool _disposed = false;

  static const _pageSize = 50;
  static const _maxPages = 8;

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    error = null;
    _notify();
    try {
      final results = await Future.wait<Object>([
        api.listAgents(),
        _allConversations(),
      ]);
      agents = results[0] as List<Agent>;
      conversations = results[1] as List<Conversation>;
      loaded = true;
    } on Exception catch (e) {
      error = e is ChatApiException ? e.message : 'Could not load your chats.';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<List<Conversation>> _allConversations() async {
    final out = <Conversation>[];
    String? cursor;
    for (var i = 0; i < _maxPages; i++) {
      final page = await api.listConversations(
        cursor: cursor,
        limit: _pageSize,
      );
      out.addAll(page.conversations);
      cursor = page.nextCursor;
      if (cursor == null) break;
    }
    return out;
  }

  /// Agents that another agent lists as a subagent. They are built to be
  /// delegated to, not chatted with, so the app hides them by default. If that
  /// would hide every agent (agents that name each other), hide none.
  Set<String> get subagentIds {
    final ids = <String>{};
    for (final a in agents) {
      for (final id in a.subagentIds) {
        if (id != a.id) ids.add(id);
      }
    }
    ids.removeWhere((id) => !agents.any((a) => a.id == id));
    return ids.length >= agents.length ? <String>{} : ids;
  }

  /// This agent's chats, newest first.
  List<Conversation> chatsFor(String agentId) {
    final list = conversations.where((c) => c.agentId == agentId).toList()
      ..sort(_newestFirst);
    return list;
  }

  Conversation? latestFor(String agentId) => chatsFor(agentId).firstOrNull;

  /// Agents with the most recent chat first; agents never chatted with follow,
  /// by name.
  List<Agent> agentsByActivity() {
    final latest = <String, DateTime?>{};
    for (final c in conversations) {
      final id = c.agentId;
      if (id == null) continue;
      final t = c.updatedAt;
      final prev = latest[id];
      if (!latest.containsKey(id) ||
          (t != null && (prev == null || t.isAfter(prev)))) {
        latest[id] = t;
      }
    }
    final list = [...agents];
    list.sort((a, b) {
      final ta = latest[a.id];
      final tb = latest[b.id];
      if (ta != null && tb != null) return tb.compareTo(ta);
      if (ta != null) return -1;
      if (tb != null) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  static int _newestFirst(Conversation a, Conversation b) {
    final ta = a.updatedAt;
    final tb = b.updatedAt;
    if (ta == null && tb == null) return 0;
    if (ta == null) return 1;
    if (tb == null) return -1;
    return tb.compareTo(ta);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
