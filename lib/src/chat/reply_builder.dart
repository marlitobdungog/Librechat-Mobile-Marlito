import 'dart:collection';
import 'dart:convert';

import 'models.dart';
import 'pending_action.dart';

/// Builds an assistant reply from LibreChat stream frames.
///
/// Every frame is an unnamed SSE event whose JSON has no type tag; it is
/// told apart by key (`final`, `created`, `sync`, `event`). Content parts are
/// placed by content index (`on_run_step.data.index`); later deltas and
/// results refer to the step id. Unknown events are ignored, since the
/// server adds new ones between releases.
class ReplyBuilder {
  final SplayTreeMap<int, ContentPart> _parts = SplayTreeMap();
  final Map<String, int> _stepIndex = {};
  final Map<String, List<ToolCallPart>> _stepTools = {};

  /// User message saved by the server (from the `created` frame).
  ChatMessage? userMessage;

  /// The finished reply (from the `final` frame), once it arrives.
  ChatMessage? finalMessage;

  String? title;
  String? error;
  bool aborted = false;

  /// Set when the server paused the reply for the user (tool approval or a
  /// question). [needsApproval] stays true even for a shape the app cannot
  /// show, so the screen can still say why the reply stopped.
  PendingAction? pending;
  bool needsApproval = false;

  /// True after a `final` frame or an error.
  bool get isDone => finalMessage != null || error != null;

  List<ContentPart> get parts =>
      finalMessage?.content ?? List.unmodifiable(_parts.values);

  /// Applies one SSE event. Returns false for frames it did not use.
  bool apply(String eventName, String data) {
    if (eventName == 'error') {
      error = _errorText(data);
      return true;
    }
    final Object? json;
    try {
      json = jsonDecode(data);
    } catch (_) {
      return false;
    }
    if (json is! Map) return false;
    final f = json.cast<String, dynamic>();

    if (f['final'] == true) return _final(f);
    if (f['created'] == true) {
      final m = f['message'];
      if (m is Map) userMessage = ChatMessage.fromJson(m.cast());
      return true;
    }
    if (f['sync'] == true) return _sync(f);
    if (f['error'] != null && f['event'] == null) {
      error = _errorText(f['error']);
      return true;
    }
    final event = f['event'];
    final d = f['data'];
    if (event is! String || d is! Map) return false;
    final data2 = d.cast<String, dynamic>();
    switch (event) {
      case 'on_run_step':
        return _runStep(data2);
      case 'on_message_delta':
        return _textDelta(data2, think: false);
      case 'on_reasoning_delta':
        return _textDelta(data2, think: true);
      case 'on_run_step_delta':
        return _toolDelta(data2);
      case 'on_run_step_completed':
        return _toolCompleted(data2);
      case 'on_run_step_closed':
        return _stepClosed(data2);
      case 'on_pending_action':
        _pause(data2);
        return true;
      case 'title':
        title = data2['title'] as String?;
        return true;
    }
    return false;
  }

  bool _runStep(Map<String, dynamic> d) {
    final id = d['id'] as String?;
    final index = (d['index'] as num?)?.toInt();
    if (id == null || index == null) return false;
    _stepIndex[id] = index;
    final details = (d['stepDetails'] as Map?)?.cast<String, dynamic>() ?? {};
    if (details['type'] == 'tool_calls') {
      final calls = (details['tool_calls'] as List?) ?? const [];
      final tools = <ToolCallPart>[];
      for (var i = 0; i < calls.length; i++) {
        final c = (calls[i] as Map).cast<String, dynamic>();
        final part = ToolCallPart(
          id: (c['id'] ?? '').toString(),
          name: (c['name'] as String?) ?? 'tool',
          args: c['args'] is String ? c['args'] as String : '',
        );
        tools.add(part);
        _parts[index + i] = part;
      }
      _stepTools[id] = tools;
    }
    return true;
  }

  bool _textDelta(Map<String, dynamic> d, {required bool think}) {
    final index = _stepIndex[d['id']];
    if (index == null) return false;
    final content = ((d['delta'] as Map?)?['content'] as List?) ?? const [];
    for (final c in content.whereType<Map>()) {
      final chunk = think ? c['think'] : c['text'];
      if (chunk is! String) continue;
      final existing = _parts[index];
      if (think) {
        if (existing is ThinkPart) {
          existing.text += chunk;
        } else {
          _parts[index] = ThinkPart(chunk);
        }
      } else {
        if (existing is TextPart) {
          existing.text += chunk;
        } else {
          _parts[index] = TextPart(chunk);
        }
      }
    }
    return true;
  }

  bool _toolDelta(Map<String, dynamic> d) {
    final tools = _stepTools[d['id']];
    final delta = (d['delta'] as Map?)?.cast<String, dynamic>();
    if (tools == null || delta == null) return false;
    for (final c
        in ((delta['tool_calls'] as List?) ?? const []).whereType<Map>()) {
      final i = (c['index'] as num?)?.toInt() ?? 0;
      if (i >= tools.length) continue;
      final t = tools[i];
      if (c['name'] is String && (c['name'] as String).isNotEmpty) {
        t.name = c['name'] as String;
      }
      if (c['args'] is String) t.args += c['args'] as String;
    }
    return true;
  }

  bool _toolCompleted(Map<String, dynamic> d) {
    final r = (d['result'] as Map?)?.cast<String, dynamic>();
    if (r == null) return false;
    final tools = _stepTools[r['id']];
    final tc = (r['tool_call'] as Map?)?.cast<String, dynamic>() ?? {};
    if (tools == null) return false;
    var t = tools.where((x) => x.id == tc['id']).firstOrNull;
    final i = (r['index'] as num?)?.toInt() ?? 0;
    t ??= i < tools.length ? tools[i] : null;
    if (t == null) return false;
    if (tc['args'] is String) t.args = tc['args'] as String;
    if (tc['name'] is String) t.name = tc['name'] as String;
    t.output = tc['output']?.toString();
    t.status = ToolStatus.done;
    return true;
  }

  bool _stepClosed(Map<String, dynamic> d) {
    final tools = _stepTools[d['id']];
    if (tools == null) return true;
    final status = switch (d['status']) {
      'failed' => ToolStatus.failed,
      'cancelled' => ToolStatus.cancelled,
      _ => null,
    };
    if (status != null) {
      for (final t in tools.where((t) => t.status == ToolStatus.running)) {
        t.status = status;
      }
    }
    return true;
  }

  bool _sync(Map<String, dynamic> f) {
    final rs = (f['resumeState'] as Map?)?.cast<String, dynamic>();
    final agg = rs?['aggregatedContent'];
    if (agg is List) {
      _parts.clear();
      _stepIndex.clear();
      _stepTools.clear();
      for (var i = 0; i < agg.length; i++) {
        final p = agg[i];
        if (p is! Map) continue;
        final part = ContentPart.fromJson(p.cast());
        if (part != null) _parts[i] = part;
      }
      // Map step ids so live deltas after the snapshot land correctly.
      for (final s
          in ((rs?['runSteps'] as List?) ?? const []).whereType<Map>()) {
        final id = s['id'] as String?;
        final index = (s['index'] as num?)?.toInt();
        if (id == null || index == null) continue;
        _stepIndex[id] = index;
        final p = _parts[index];
        if (p is ToolCallPart) _stepTools[id] = [p];
      }
    }
    // A snapshot names the live pause, if any; a pause answered elsewhere
    // (on the web) is gone from it. A pause can also follow as its own frame.
    final pa = rs?['pendingAction'];
    if (pa is Map) {
      _pause(pa.cast());
    } else if (rs != null) {
      clearPause();
    }
    final um = rs?['userMessage'];
    if (um is Map) userMessage ??= ChatMessage.fromJson(um.cast());
    return true;
  }

  void _pause(Map<String, dynamic> d) {
    needsApproval = true;
    pending = PendingAction.fromJson(d);
  }

  /// Forgets the pause once the user's decision was accepted; the rest of
  /// the reply then streams in as usual.
  void clearPause() {
    pending = null;
    needsApproval = false;
  }

  bool _final(Map<String, dynamic> f) {
    aborted = f['aborted'] == true;
    final conv = f['conversation'];
    title =
        (f['title'] as String?) ??
        (conv is Map ? conv['title'] as String? : null) ??
        title;
    final rm = f['responseMessage'];
    final rq = f['requestMessage'];
    if (rq is Map) userMessage = ChatMessage.fromJson(rq.cast());
    if (rm is Map) {
      finalMessage = ChatMessage.fromJson(rm.cast());
    } else {
      // `reconcile: true` frames carry no payload: caller should refetch.
      finalMessage = ChatMessage(
        id: '',
        parentId: userMessage?.id,
        isUser: false,
        content: List.of(_parts.values),
      );
    }
    if (f['error'] != null && f['error'] != false) {
      error = _errorText(f['error']);
    }
    return true;
  }

  static String _errorText(Object? e) {
    if (e is String) {
      try {
        final j = jsonDecode(e);
        if (j is Map && j['message'] is String) return j['message'] as String;
      } catch (_) {}
      return e.isEmpty ? 'Something went wrong.' : e;
    }
    if (e is Map && e['message'] is String) return e['message'] as String;
    return 'Something went wrong.';
  }
}
