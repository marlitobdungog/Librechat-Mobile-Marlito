import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/artifacts.dart';
import '../chat/attachments.dart';
import '../chat/citations.dart';
import '../chat/chat_api.dart';
import '../chat/chat_controller.dart';
import '../chat/models.dart';
import '../chat/pending_action.dart';
import '../chat/reply_builder.dart';
import 'artifact_card.dart';
import 'attachment_picker.dart';
import 'attachment_widgets.dart';
import 'avatar.dart';
import 'pending_action_panel.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.controller,
    required this.agentName,
    this.avatarUrl,
    this.onNewChat,
    this.onHistory,
    this.pickFiles = pickAttachments,
  });

  final ChatController controller;
  final String agentName;

  /// The agent's picture path or URL from the server, if it has one.
  final String? avatarUrl;

  /// Header buttons; omitted when null.
  final VoidCallback? onNewChat;
  final VoidCallback? onHistory;

  /// Opens the phone's pickers; replaceable in tests.
  final AttachmentPickerFn pickFiles;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  ChatController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onChange);
    c.load();
  }

  @override
  void dispose() {
    c.removeListener(_onChange);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChange() {
    setState(() {});
    // Keep the newest text in view while streaming. The list is reversed,
    // so offset 0 is the bottom.
    if (_scroll.hasClients && _scroll.offset < 80) _scroll.jumpTo(0);
  }

  /// Answers collected so far for a batch of questions, by question id.
  final Map<String, String> _batch = {};
  int _batchStep = 0;
  String? _batchAction;

  /// The question on screen, when the agent is waiting for an answer.
  AgentQuestion? get _question {
    final p = c.pendingAction;
    if (p == null || !p.isQuestion) return null;
    if (_batchAction != p.actionId) {
      _batchAction = p.actionId;
      _batch.clear();
      _batchStep = 0;
    }
    return p.questions[_batchStep.clamp(0, p.questions.length - 1)];
  }

  void _answer(String text) {
    final p = c.pendingAction;
    final value = text.trim();
    if (p == null || !p.isQuestion || value.isEmpty || c.answering) return;
    if (!p.batched) {
      c.answerQuestion(answer: value);
      return;
    }
    _batch[p.questions[_batchStep].id!] = value;
    if (_batchStep + 1 < p.questions.length) {
      setState(() => _batchStep++);
    } else {
      c.answerQuestion(answers: Map.of(_batch));
    }
  }

  void _send() {
    final text = _input.text;
    if (_question != null) {
      if (text.trim().isEmpty) return;
      _input.clear();
      _answer(text);
      return;
    }
    if (!c.canSend(text)) return;
    _input.clear();
    c.send(text);
  }

  Future<void> _attach() async {
    final source = await chooseAttachSource(context);
    if (source == null || !mounted) return;
    try {
      final picked = await widget.pickFiles(source);
      if (picked.isNotEmpty) await c.attach(picked);
    } on Exception catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(pickerErrorMessage(e))));
    }
  }

  String get _title {
    if (c.title != 'New Chat' && c.title != 'New chat') return c.title;
    final first = c.items
        .where((m) => m.isUser && !m.isInternal)
        .firstOrNull
        ?.displayText;
    return (first == null || first.isEmpty) ? 'New chat' : first;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final question = _question;
    // Newest first for a reversed list.
    final rows = <Widget>[
      if (c.live != null)
        _AssistantReply(
          name: widget.agentName,
          api: c.api,
          avatarUrl: widget.avatarUrl,
          live: c.live,
        ),
      for (final m in c.items.reversed.where((m) => !m.isInternal))
        m.isUser
            ? _UserBubble(api: c.api, text: m.displayText, files: m.files)
            : _AssistantReply(
                name: widget.agentName,
                api: c.api,
                avatarUrl: widget.avatarUrl,
                message: m,
              ),
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        actions: [
          if (widget.onNewChat != null)
            IconButton(
              tooltip: 'New chat',
              icon: const Icon(Icons.edit_square),
              onPressed: widget.onNewChat,
            ),
          if (widget.onHistory != null)
            IconButton(
              tooltip: 'History',
              icon: const Icon(Icons.history),
              onPressed: widget.onHistory,
            ),
        ],
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            Row(
              children: [
                AgentAvatar(
                  name: widget.agentName,
                  api: widget.controller.api,
                  avatarUrl: widget.avatarUrl,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Text(
                  widget.agentName,
                  style: TextStyle(fontSize: 13, color: scheme.primary),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: c.loading
                ? const Center(child: CircularProgressIndicator())
                : rows.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'Say hello to ${widget.agentName}.',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  )
                : ListView.separated(
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 18),
                    itemBuilder: (_, i) => rows[i],
                  ),
          ),
          if (c.error != null)
            Container(
              width: double.infinity,
              color: scheme.errorContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(
                c.error!,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
          if (c.pendingAction case final p? when p.isToolApproval)
            ToolApprovalPanel(
              action: p,
              agentName: widget.agentName,
              busy: c.answering,
              onDecide: c.decideTools,
            ),
          if (question != null)
            QuestionPanel(
              question: question,
              busy: c.answering,
              onAnswer: _answer,
              step: _batchStep + 1,
              steps: c.pendingAction!.questions.length,
            ),
          _Composer(
            controller: _input,
            // While a question waits, the composer sends the answer.
            busy: c.busy && question == null,
            attachments: c.attachments,
            onAttach: c.busy ? null : _attach,
            onRemoveAttachment: c.removeAttachment,
            onRetryAttachment: c.retryAttachment,
            canSend: question != null
                ? !c.answering && _input.text.trim().isNotEmpty
                : c.canSend(_input.text),
            hint: question != null
                ? 'Type your answer'
                : 'Message ${widget.agentName}',
            onSend: _send,
            onStop: c.stop,
          ),
        ],
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.api, required this.text, this.files});
  final ChatApi api;
  final String text;
  final List<FileRef>? files;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasFiles = files != null && files!.isNotEmpty;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (hasFiles) MessageFiles(api: api, files: files!),
            if (hasFiles && text.isNotEmpty) const SizedBox(height: 6),
            if (text.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(4),
                  ),
                ),
                child: Text(
                  text,
                  style: TextStyle(
                    color: scheme.onPrimary,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// An assistant reply: tool steps, then text. Either a settled [message] or
/// a [live] one still streaming.
class _AssistantReply extends StatelessWidget {
  const _AssistantReply({
    required this.name,
    required this.api,
    this.avatarUrl,
    this.message,
    this.live,
  });

  final String name;
  final ChatApi api;
  final String? avatarUrl;
  final ChatMessage? message;
  final ReplyBuilder? live;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final parts = live?.parts ?? message!.content;
    final streaming = live != null && !live!.isDone;
    final waiting = streaming && live!.pending != null;
    final tools = parts
        .whereType<ToolCallPart>()
        .where((t) => !t.isInternal)
        .toList();
    final thinks = parts.whereType<ThinkPart>().where((p) => p.text.isNotEmpty);
    var text = parts
        .whereType<TextPart>()
        .map((p) => p.text)
        .join('\n\n')
        .trim();
    if (text.isEmpty && message != null) text = message!.text;
    text = stripCitations(text, streaming: streaming).trim();
    final stopped = (live?.aborted ?? false) || (message?.unfinished ?? false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            AgentAvatar(name: name, api: api, avatarUrl: avatarUrl, size: 26),
            const SizedBox(width: 8),
            Text(
              name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (tools.isNotEmpty) ...[
          _ToolSteps(tools: tools, streaming: streaming, waiting: waiting),
          const SizedBox(height: 10),
        ],
        for (final t in thinks)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _Thinking(text: t.text),
          ),
        if (text.isEmpty && streaming)
          Text(
            waiting ? 'Waiting for you…' : 'Working…',
            style: TextStyle(color: scheme.onSurfaceVariant),
          )
        else if (text.isNotEmpty)
          _Reply(text: text, streaming: streaming),
        if (stopped)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Stopped',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
        if (!streaming && text.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              tooltip: 'Copy reply',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.copy_outlined,
                size: 17,
                color: scheme.onSurfaceVariant,
              ),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Copied')));
              },
            ),
          ),
      ],
    );
  }
}

/// Markdown with artifact blocks shown as cards.
class _Reply extends StatelessWidget {
  const _Reply({required this.text, required this.streaming});
  final String text;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    final parts = splitArtifacts(text, finished: !streaming);
    if (parts.length == 1 && parts.first is TextSegment) {
      return _Markdown(text: text, streaming: streaming);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < parts.length; i++)
          switch (parts[i]) {
            TextSegment(:final text) => _Markdown(
              text: text,
              streaming: streaming && i == parts.length - 1,
            ),
            final ArtifactSegment a => ArtifactCard(artifact: a),
          },
      ],
    );
  }
}

class _Markdown extends StatelessWidget {
  const _Markdown({required this.text, required this.streaming});
  final String text;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = TextStyle(fontSize: 15, height: 1.5, color: scheme.onSurface);
    final mono = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13,
      color: scheme.onSurface,
      backgroundColor: scheme.surfaceContainerHigh,
    );
    // flutter_markdown_plus reads the legacy Material theme, so the style
    // sheet is spelled out from our scheme instead of `fromTheme`.
    return MarkdownBody(
      data: streaming ? '$text ▍' : text,
      styleSheet: MarkdownStyleSheet(
        p: body,
        a: body.copyWith(color: scheme.primary),
        strong: body.copyWith(fontWeight: FontWeight.w700),
        em: body.copyWith(fontStyle: FontStyle.italic),
        listBullet: body,
        h1: body.copyWith(fontSize: 22, fontWeight: FontWeight.w700),
        h2: body.copyWith(fontSize: 19, fontWeight: FontWeight.w700),
        h3: body.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
        code: mono,
        codeblockPadding: const EdgeInsets.all(12),
        codeblockDecoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
        ),
        blockquote: body.copyWith(color: scheme.onSurfaceVariant),
        blockquoteDecoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(6),
        ),
        tableBody: body,
        tableHead: body.copyWith(fontWeight: FontWeight.w600),
        tableBorder: TableBorder.all(color: scheme.outlineVariant),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
      ),
    );
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      dense: true,
      title: Text(
        'Thinking',
        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
      ),
      children: [
        Text(
          text,
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _ToolSteps extends StatelessWidget {
  const _ToolSteps({
    required this.tools,
    required this.streaming,
    this.waiting = false,
  });
  final List<ToolCallPart> tools;
  final bool streaming;

  /// The reply is paused for the user; unfinished steps are waiting.
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < tools.length; i++) ...[
            if (i > 0) Divider(height: 1, color: scheme.outlineVariant),
            _ToolStep(tool: tools[i], streaming: streaming, waiting: waiting),
          ],
        ],
      ),
    );
  }
}

class _ToolStep extends StatefulWidget {
  const _ToolStep({
    required this.tool,
    required this.streaming,
    this.waiting = false,
  });
  final ToolCallPart tool;
  final bool streaming;
  final bool waiting;

  @override
  State<_ToolStep> createState() => _ToolStepState();
}

class _ToolStepState extends State<_ToolStep> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = widget.tool;
    // A step still "running" after the reply ended was cut off.
    final status = (t.status == ToolStatus.running && !widget.streaming)
        ? ToolStatus.cancelled
        : t.status;
    final (Widget icon, String label) = switch (status) {
      ToolStatus.running when widget.waiting => (
        Icon(Icons.pause_circle_outline, size: 18, color: scheme.primary),
        'waiting for you',
      ),
      ToolStatus.running => (
        SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: scheme.primary,
          ),
        ),
        'running…',
      ),
      ToolStatus.done => (
        const Icon(Icons.check, size: 18, color: Color(0xFF15803D)),
        'done',
      ),
      ToolStatus.failed => (
        Icon(Icons.close, size: 18, color: scheme.error),
        'failed',
      ),
      ToolStatus.cancelled => (
        Icon(Icons.close, size: 18, color: scheme.onSurfaceVariant),
        'stopped',
      ),
    };
    final detail = [
      if (t.args.isNotEmpty) t.args,
      if (t.output != null && t.output!.isNotEmpty) '→ ${t.output}',
    ].join('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: detail.isEmpty ? null : () => setState(() => _open = !_open),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  icon,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${t.name} · $label',
                      style: const TextStyle(
                        fontSize: 13,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  if (detail.isNotEmpty)
                    Icon(
                      _open ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                ],
              ),
            ),
          ),
        ),
        if (_open)
          Container(
            margin: const EdgeInsets.fromLTRB(40, 0, 12, 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              detail,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
      ],
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.busy,
    required this.attachments,
    required this.onAttach,
    required this.onRemoveAttachment,
    required this.onRetryAttachment,
    required this.canSend,
    required this.hint,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController controller;
  final bool busy;
  final List<Attachment> attachments;
  final VoidCallback? onAttach;
  final void Function(Attachment) onRemoveAttachment;
  final void Function(Attachment) onRetryAttachment;
  final bool canSend;
  final String hint;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AttachmentTray(
              attachments: attachments,
              onRemove: onRemoveAttachment,
              onRetry: onRetryAttachment,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Attach',
                    onPressed: onAttach,
                    icon: const Icon(Icons.attach_file),
                  ),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      minLines: 1,
                      maxLines: 6,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        hintText: hint,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(23),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  busy
                      ? IconButton.filled(
                          tooltip: 'Stop generating',
                          style: IconButton.styleFrom(
                            backgroundColor: scheme.onSurface,
                            foregroundColor: scheme.surface,
                            fixedSize: const Size(46, 46),
                          ),
                          onPressed: onStop,
                          icon: const Icon(Icons.stop_rounded),
                        )
                      : IconButton.filled(
                          tooltip: 'Send',
                          style: IconButton.styleFrom(
                            fixedSize: const Size(46, 46),
                          ),
                          onPressed: onSend,
                          icon: const Icon(Icons.arrow_upward),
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
