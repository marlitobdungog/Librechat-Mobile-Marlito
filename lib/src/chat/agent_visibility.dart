import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which agents the list hides. Kept on this phone only (nothing is written
/// to the server). Two lists of agent ids:
/// - hidden: the person chose "Hide from list".
/// - shown: the person chose "Show in list" for an agent the app would
///   otherwise hide automatically because it is a subagent.
class AgentVisibility extends ChangeNotifier {
  AgentVisibility({SharedPreferencesAsync? prefs})
    : _prefs = prefs ?? SharedPreferencesAsync();

  static const _hiddenKey = 'hidden_agent_ids';
  static const _shownKey = 'shown_agent_ids';

  final SharedPreferencesAsync _prefs;
  final _hidden = <String>{};
  final _shown = <String>{};
  bool _disposed = false;

  Future<void> load() async {
    try {
      _hidden
        ..clear()
        ..addAll(await _prefs.getStringList(_hiddenKey) ?? const []);
      _shown
        ..clear()
        ..addAll(await _prefs.getStringList(_shownKey) ?? const []);
    } on Exception {
      // Storage trouble should never block the agent list; show everything.
    }
    if (!_disposed) notifyListeners();
  }

  /// [subagentIds] are the agents the app would hide on its own.
  bool isHidden(String id, Set<String> subagentIds) =>
      _hidden.contains(id) ||
      (subagentIds.contains(id) && !_shown.contains(id));

  Future<void> hide(String id) async {
    _hidden.add(id);
    _shown.remove(id);
    await _save();
  }

  Future<void> show(String id) async {
    _hidden.remove(id);
    _shown.add(id);
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      await _prefs.setStringList(_hiddenKey, _hidden.toList());
      await _prefs.setStringList(_shownKey, _shown.toList());
    } on Exception {
      // Keep the in-memory choice for this session.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
