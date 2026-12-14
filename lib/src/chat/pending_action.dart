import 'dart:convert';

/// A paused reply waiting for the user: either approval to run tools, or an
/// answer to a question the agent asked (`ask_user_question`).
///
/// Mirrors `Agents.PendingAction` from librechat-data-provider (upstream
/// bb78404). The server sends it as an `on_pending_action` stream frame, and
/// again in `resumeState.pendingAction` when a client reattaches.
class PendingAction {
  PendingAction({
    required this.actionId,
    required this.streamId,
    this.conversationId,
    this.resumeAgentId,
    this.expiresAt,
    this.tools = const [],
    this.questions = const [],
  });

  final String actionId;
  final String streamId;
  final String? conversationId;

  /// The agent that paused; the resume request must name the same one.
  final String? resumeAgentId;
  final DateTime? expiresAt;

  /// Tool calls to approve or deny, when this is a tool approval.
  final List<ToolApprovalRequest> tools;

  /// Questions to answer, when the agent asked something.
  final List<AgentQuestion> questions;

  /// True for a batched question pause, answered with `answers` keyed by id.
  /// A single legacy question is answered with a plain `answer`.
  bool batched = false;

  bool get isToolApproval => tools.isNotEmpty;
  bool get isQuestion => questions.isNotEmpty;

  bool get isExpired => expiresAt != null && DateTime.now().isAfter(expiresAt!);

  /// Every call may be approved for the rest of the chat ("Always allow").
  bool get canAllowAlways =>
      tools.isNotEmpty && tools.every((t) => t.allowAlways);

  bool get canReject => tools.every((t) => t.allowed.contains('reject'));
  bool get canApprove => tools.every((t) => t.allowed.contains('approve'));

  /// Parses the server's client-safe projection. Returns null for shapes this
  /// app does not know, so a newer server degrades to the old banner.
  static PendingAction? fromJson(Object? json) {
    if (json is! Map) return null;
    final j = json.cast<String, dynamic>();
    final actionId = j['actionId'];
    final payload = j['payload'];
    if (actionId is! String || actionId.isEmpty || payload is! Map) {
      return null;
    }
    final p = payload.cast<String, dynamic>();
    final expires = (j['expiresAt'] as num?)?.toInt();
    PendingAction make({
      List<ToolApprovalRequest> tools = const [],
      List<AgentQuestion> questions = const [],
    }) => PendingAction(
      actionId: actionId,
      streamId: (j['streamId'] ?? j['conversationId'] ?? '').toString(),
      conversationId: j['conversationId'] as String?,
      resumeAgentId: j['resumeAgentId'] as String?,
      expiresAt: expires == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expires),
      tools: tools,
      questions: questions,
    );

    switch (p['type']) {
      case 'tool_approval':
        final configs = <String, Map<String, dynamic>>{};
        for (final c
            in (p['review_configs'] as List? ?? const []).whereType<Map>()) {
          final id = c['tool_call_id'];
          if (id is String) configs[id] = c.cast();
        }
        final tools = <ToolApprovalRequest>[];
        for (final r
            in (p['action_requests'] as List? ?? const []).whereType<Map>()) {
          final id = r['tool_call_id'];
          if (id is! String) continue;
          final cfg = configs[id] ?? const <String, dynamic>{};
          final allowed = (cfg['allowed_decisions'] as List?)
              ?.whereType<String>()
              .toList();
          tools.add(
            ToolApprovalRequest(
              toolCallId: id,
              name: (r['name'] ?? 'tool').toString(),
              arguments: _argsText(r['arguments']),
              description: r['description'] as String?,
              // The web app treats a missing list as approve/reject only.
              allowed: (allowed == null || allowed.isEmpty)
                  ? const ['approve', 'reject']
                  : allowed,
              allowAlways: cfg['allow_always'] == true,
            ),
          );
        }
        if (tools.isEmpty) return null;
        return make(tools: tools);
      case 'ask_user_question':
        final batch = p['questions'];
        if (batch is List && batch.isNotEmpty) {
          final qs = [
            for (final q in batch.whereType<Map>())
              if (AgentQuestion.fromJson(q.cast()) case final AgentQuestion x
                  when x.id != null)
                x,
          ];
          if (qs.isEmpty) return null;
          return make(questions: qs)..batched = true;
        }
        final q = p['question'];
        if (q is! Map) return null;
        final one = AgentQuestion.fromJson(q.cast());
        if (one == null) return null;
        return make(questions: [one]);
    }
    return null;
  }

  static String _argsText(Object? a) {
    if (a == null) return '';
    if (a is String) {
      try {
        return const JsonEncoder.withIndent('  ').convert(jsonDecode(a));
      } catch (_) {
        return a;
      }
    }
    try {
      return const JsonEncoder.withIndent('  ').convert(a);
    } catch (_) {
      return a.toString();
    }
  }
}

class ToolApprovalRequest {
  const ToolApprovalRequest({
    required this.toolCallId,
    required this.name,
    required this.arguments,
    required this.allowed,
    this.description,
    this.allowAlways = false,
  });

  final String toolCallId;
  final String name;

  /// Pretty-printed arguments, for showing the user what will run.
  final String arguments;
  final String? description;

  /// Decisions the server accepts for this call (approve, reject, edit,
  /// respond). The app offers approve and reject.
  final List<String> allowed;
  final bool allowAlways;

  /// Tool names arrive as `tool_mcp_server`; show the readable part.
  String get displayName {
    final i = name.indexOf('_mcp_');
    return i > 0 ? name.substring(0, i) : name;
  }
}

class AgentQuestion {
  const AgentQuestion({
    required this.question,
    this.id,
    this.header,
    this.description,
    this.options = const [],
    this.multiSelect = false,
  });

  /// Batch id; null for a single legacy question.
  final String? id;
  final String question;
  final String? header;
  final String? description;
  final List<QuestionOption> options;

  /// Several options may be picked; the answer is their values joined by
  /// ", " (same as the web app).
  final bool multiSelect;

  static AgentQuestion? fromJson(Map<String, dynamic> j) {
    final q = j['question'];
    if (q is! String) return null;
    return AgentQuestion(
      id: j['id'] as String?,
      question: q,
      header: j['header'] as String?,
      description: j['description'] as String?,
      multiSelect: j['multiSelect'] == true,
      options: [
        for (final o in (j['options'] as List? ?? const []).whereType<Map>())
          if (o['label'] is String || o['value'] is String)
            QuestionOption(
              label: (o['label'] ?? o['value']).toString(),
              value: (o['value'] ?? o['label']).toString(),
            ),
      ],
    );
  }
}

class QuestionOption {
  const QuestionOption({required this.label, required this.value});
  final String label;
  final String value;
}
