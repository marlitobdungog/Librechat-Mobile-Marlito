/// Data shapes for LibreChat chats, agents and messages (upstream bb78404).
/// Parsing is tolerant on purpose: the server adds fields between releases.
library;

String? _str(Object? v) => v is String ? v : null;

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;

class Agent {
  const Agent({
    required this.id,
    required this.name,
    this.description,
    this.tools = const [],
    this.avatarUrl,
    this.subagentIds = const [],
  });

  factory Agent.fromJson(Map<String, dynamic> j) => Agent(
    id: (j['id'] ?? '').toString(),
    name: _str(j['name']) ?? 'Untitled agent',
    description: _str(j['description']),
    tools: (j['tools'] as List?)?.whereType<String>().toList() ?? const [],
    avatarUrl: _str((j['avatar'] as Map?)?['filepath']),
    subagentIds: _subagentIds(j['subagents']),
  );

  /// Agent ids this agent may hand work to (LibreChat "subagents"): the
  /// listed agents when enabled, plus saved teams when graphs are enabled.
  static List<String> _subagentIds(Object? raw) {
    if (raw is! Map) return const [];
    final enabled = raw['enabled'] == true;
    final graphsEnabled = raw['graphsEnabled'] is bool
        ? raw['graphsEnabled'] == true
        : enabled;
    final ids = <String>{};
    if (enabled) {
      ids.addAll((raw['agent_ids'] as List? ?? const []).whereType<String>());
    }
    if (graphsEnabled) {
      for (final g in raw['graphs'] as List? ?? const []) {
        if (g is Map) {
          ids.addAll((g['agent_ids'] as List? ?? const []).whereType<String>());
        }
      }
    }
    return ids.toList();
  }

  final String id;
  final String name;
  final String? description;
  final List<String> tools;
  final String? avatarUrl;
  final List<String> subagentIds;
}

class Conversation {
  const Conversation({
    required this.id,
    required this.title,
    this.agentId,
    this.updatedAt,
  });

  factory Conversation.fromJson(Map<String, dynamic> j) => Conversation(
    id: (j['conversationId'] ?? '').toString(),
    title: _str(j['title']) ?? 'New Chat',
    agentId: _str(j['agent_id']),
    updatedAt: _date(j['updatedAt']),
  );

  final String id;
  final String title;
  final String? agentId;
  final DateTime? updatedAt;

  Conversation copyWith({String? title, DateTime? updatedAt}) => Conversation(
    id: id,
    title: title ?? this.title,
    agentId: agentId,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

class ConversationPage {
  const ConversationPage(this.conversations, this.nextCursor);
  final List<Conversation> conversations;
  final String? nextCursor;
}

enum ToolStatus { running, done, failed, cancelled }

/// One piece of an assistant reply. Replies are rendered from `content[]`;
/// the final `text` field is empty for agent replies.
sealed class ContentPart {
  const ContentPart();

  static ContentPart? fromJson(Map<String, dynamic> j) {
    switch (j['type']) {
      case 'text':
        final t = j['text'];
        // Some versions nest {text: {value}}.
        final text = t is String ? t : _str((t as Map?)?['value']) ?? '';
        return TextPart(text);
      case 'think':
        return ThinkPart(_str(j['think']) ?? '');
      case 'tool_call':
        final tc = (j['tool_call'] as Map?)?.cast<String, dynamic>() ?? {};
        return ToolCallPart.fromJson(tc);
      default:
        return null; // images, files, unknown: skipped in v1
    }
  }
}

class TextPart extends ContentPart {
  TextPart(this.text);
  String text;
}

class ThinkPart extends ContentPart {
  ThinkPart(this.text);
  String text;
}

class ToolCallPart extends ContentPart {
  ToolCallPart({
    required this.id,
    required this.name,
    this.args = '',
    this.output,
    this.status = ToolStatus.running,
  });

  factory ToolCallPart.fromJson(Map<String, dynamic> j) {
    final args = j['args'];
    final runStatus = _str(j['runStepStatus']);
    final output = _str(j['output']);
    return ToolCallPart(
      id: (j['id'] ?? '').toString(),
      name: _str(j['name']) ?? 'tool',
      args: args is String ? args : (args == null ? '' : args.toString()),
      output: output,
      status: switch (runStatus) {
        'failed' => ToolStatus.failed,
        'cancelled' => ToolStatus.cancelled,
        _ =>
          (output != null || runStatus == 'completed')
              ? ToolStatus.done
              : ToolStatus.running,
      },
    );
  }

  final String id;
  String name;
  String args;
  String? output;
  ToolStatus status;

  /// Plumbing for background subagents (starting one, polling it). The
  /// person asked about their chat, not this, so the app hides these steps.
  bool get isInternal => name == 'subagent' || name.contains('background_task');
}

/// A file attached to a message, as the server returns it. Images carry
/// their pixel size.
class FileRef {
  const FileRef({
    required this.fileId,
    required this.filename,
    required this.type,
    this.filepath,
    this.width,
    this.height,
    this.bytes,
    this.llmDeliveryPath,
  });

  factory FileRef.fromJson(Map<String, dynamic> j) => FileRef(
    fileId: (j['file_id'] ?? '').toString(),
    filename: _str(j['filename']) ?? 'file',
    type: _str(j['type']) ?? '',
    filepath: _str(j['filepath']),
    width: (j['width'] as num?)?.toInt(),
    height: (j['height'] as num?)?.toInt(),
    bytes: (j['bytes'] as num?)?.toInt(),
    llmDeliveryPath: _str(j['llmDeliveryPath']),
  );

  final String fileId;
  final String filename;
  final String type;
  final String? filepath;
  final int? width;
  final int? height;
  final int? bytes;
  final String? llmDeliveryPath;

  bool get isImage => type.startsWith('image/');

  /// The shape the web app puts in a message's `files` when sending.
  Map<String, dynamic> toJson() => {
    'file_id': fileId,
    'filepath': ?filepath,
    'filename': filename,
    'type': type,
    'height': ?height,
    'width': ?width,
    'bytes': ?bytes,
    'llmDeliveryPath': ?llmDeliveryPath,
  };
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.parentId,
    required this.isUser,
    this.text = '',
    List<ContentPart>? content,
    this.sender,
    this.createdAt,
    this.unfinished = false,
    this.files = const [],
    this.fromSchedule = false,
    this.hasEarlier = false,
  }) : content = content ?? [];

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    id: (j['messageId'] ?? '').toString(),
    parentId: _str(j['parentMessageId']),
    isUser: j['isCreatedByUser'] == true,
    text: _str(j['text']) ?? '',
    content: ((j['content'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => ContentPart.fromJson(m.cast<String, dynamic>()))
        .whereType<ContentPart>()
        .toList(),
    sender: _str(j['sender']),
    createdAt: _date(j['createdAt']),
    unfinished: j['unfinished'] == true,
    hasEarlier: j['hasEarlier'] == true,
    fromSchedule:
        j['isUserSubmitted'] != true &&
        _isScheduleInstruction(j['trigger'], _str(j['text']) ?? ''),
    files: ((j['files'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => FileRef.fromJson(m.cast<String, dynamic>()))
        .where((f) => f.fileId.isNotEmpty)
        .toList(),
  );

  final String id;
  final String? parentId;
  final bool isUser;
  final List<FileRef> files;
  final String text;
  final List<ContentPart> content;
  final String? sender;
  final DateTime? createdAt;
  final bool unfinished;

  /// The chat has older messages on the server, before this one.
  final bool hasEarlier;

  /// True for the instruction a one-time schedule (agent-scheduler) sends when
  /// it fires. Same rule as the web client (Marlito's LibreChat fork,
  /// `thread/Message.tsx`): the server's `trigger` decides, not the text alone,
  /// so a message you typed yourself is never hidden (`isUserSubmitted`).
  final bool fromSchedule;

  static const _scheduleTextPrefix =
      'Perform this one-time scheduled check. Do not use scheduling tools.\n\n';

  static bool _isScheduleInstruction(Object? trigger, String text) {
    if (trigger is! Map) return false;
    final event = trigger['event'];
    final subject = trigger['subject'];
    if (event is! Map || subject is! Map) return false;
    if (event['type'] == 'bruno.schedule.due' && subject['kind'] == 'key') {
      return true;
    }
    return event['type'] == 'schedule.occurrence' &&
        subject['kind'] == 'schedule' &&
        text.startsWith(_scheduleTextPrefix);
  }

  /// Notes LibreChat itself writes as "user" messages, e.g. when a background
  /// subagent finishes or a schedule fires. They steer the agent, not the
  /// person, so the app hides them (they stay in the chat tree so replies keep
  /// their parent) and the agent's reply looks like it started the chat.
  bool get isInternal {
    if (!isUser) return false;
    if (fromSchedule) return true;
    final t = displayText.trimLeft();
    return _internalPrefixes.any(t.startsWith);
  }

  static const _internalPrefixes = ['A detached subagent task has completed.'];

  /// What to show as the message body: content[] text parts, else `text`.
  String get displayText {
    final parts = content.whereType<TextPart>().map((p) => p.text);
    final joined = parts.join('\n\n').trim();
    return joined.isNotEmpty ? joined : text;
  }
}

const noParentId = '00000000-0000-0000-0000-000000000000';

/// Messages come back as a flat tree (edits and regenerates branch).
/// Show one linear thread: start at the newest leaf, walk parents back.
List<ChatMessage> linearize(List<ChatMessage> all) {
  if (all.isEmpty) return const [];
  final byId = {for (final m in all) m.id: m};
  final parents = {for (final m in all) m.parentId};
  final leaves = all.where((m) => !parents.contains(m.id)).toList();
  final pool = leaves.isEmpty ? all : leaves;
  ChatMessage newest = pool.last;
  for (final m in pool) {
    final a = m.createdAt, b = newest.createdAt;
    if (a != null && (b == null || a.isAfter(b))) newest = m;
  }
  final out = <ChatMessage>[];
  final seen = <String>{};
  ChatMessage? cur = newest;
  while (cur != null && seen.add(cur.id)) {
    out.add(cur);
    cur = byId[cur.parentId];
  }
  return out.reversed.toList();
}

/// Puts an [older] page ahead of the [shown] chat, following the first shown
/// message back through its parents.
List<ChatMessage> prependEarlier(
  List<ChatMessage> older,
  List<ChatMessage> shown,
) {
  if (shown.isEmpty) return shown;
  final byId = {for (final m in older) m.id: m};
  final out = <ChatMessage>[];
  final seen = {for (final m in shown) m.id};
  var cur = byId[shown.first.parentId];
  while (cur != null && seen.add(cur.id)) {
    out.add(cur);
    cur = byId[cur.parentId];
  }
  return [...out.reversed, ...shown];
}
