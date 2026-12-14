import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_hub.dart';
import 'models.dart';

/// Remembers, per agent, how recent the chat was when you last looked, so the
/// list can mark agents with something new (for example a chat the agent
/// started itself). Stored on this phone only. Times come from the server's
/// own chat times, so the phone's clock does not matter.
class UnreadTracker extends ChangeNotifier {
  UnreadTracker({SharedPreferencesAsync? prefs})
    : _prefs = prefs ?? SharedPreferencesAsync();

  static const _key = 'seen_chat_times';

  final SharedPreferencesAsync _prefs;
  final _seen = <String, int>{}; // agent id -> millis
  bool _disposed = false;

  Future<void> load() async {
    try {
      for (final line in await _prefs.getStringList(_key) ?? const <String>[]) {
        final i = line.lastIndexOf('|');
        final ms = i > 0 ? int.tryParse(line.substring(i + 1)) : null;
        if (ms != null) _seen[line.substring(0, i)] = ms;
      }
    } on Exception {
      // No storage: nothing is marked unread this session.
    }
    if (!_disposed) notifyListeners();
  }

  /// True when the agent's latest chat is newer than when you last looked.
  /// Agents we have never recorded are not unread (no dots on first launch).
  bool isUnread(String agentId, Conversation? latest) {
    final seen = _seen[agentId];
    final t = latest?.updatedAt;
    return seen != null && t != null && t.millisecondsSinceEpoch > seen;
  }

  /// First run for an agent: treat everything that exists now as seen.
  void baseline(ChatHub hub) {
    var changed = false;
    for (final a in hub.agents) {
      if (_seen.containsKey(a.id)) continue;
      _seen[a.id] = hub.latestFor(a.id)?.updatedAt?.millisecondsSinceEpoch ?? 0;
      changed = true;
    }
    if (changed) _save();
  }

  void markSeen(String agentId, Conversation? latest) {
    final t = latest?.updatedAt?.millisecondsSinceEpoch;
    if (t == null || t <= (_seen[agentId] ?? -1)) return;
    _seen[agentId] = t;
    _save();
  }

  Future<void> _save() async {
    if (!_disposed) notifyListeners();
    try {
      await _prefs.setStringList(_key, [
        for (final e in _seen.entries) '${e.key}|${e.value}',
      ]);
    } on Exception {
      // Keep the in-memory state for this session.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
