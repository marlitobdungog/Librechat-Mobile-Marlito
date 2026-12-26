import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';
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
import 'bruno_banner.dart';
import 'collapsible_text.dart';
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

  /// The top of a partly loaded chat. The list builds it only once the reader
  /// is close, which is the moment to read the messages before it.
  Widget _earlier() {
    if (c.earlierFailed) {
      return Center(
        child: TextButton(
          onPressed: c.loadEarlier,
          child: const Text("Couldn't load earlier messages. Try again"),
        ),
      );
    }
    if (!c.loadingEarlier) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) c.loadEarlier();
      });
    }
    return const Center(
      child: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          semanticsLabel: 'Loading earlier messages',
        ),
      ),
    );
  }

  String get _title {
    if (c.title != 'New Chat' && c.title != 'New chat') return c.title;
    // The first message, which would name the chat, is not loaded yet.
    if (c.hasEarlier) return widget.agentName;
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
            child: Stack(
              children: [
                Positioned.fill(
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
                          itemCount: rows.length + (c.hasEarlier ? 1 : 0),
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 18),
                          itemBuilder: (_, i) =>
                              i < rows.length ? rows[i] : _earlier(),
                        ),
                ),
                if (isBruno(widget.agentName))
                  Positioned(
                    top: 4,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: BrunoFloat(
                        pose: brunoPose(
                          working: c.busy && c.pendingAction == null,
                          emptyChat: rows.isEmpty && !c.loading,
                        ),
                        // Smaller and fainter while the keyboard is up or
                        // the screen is short, but never gone.
                        compact:
                            MediaQuery.viewInsetsOf(context).bottom > 0 ||
                            MediaQuery.sizeOf(context).height < 600,
                      ),
                    ),
                  ),
              ],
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
          if (c.queued.isNotEmpty)
            _QueuedMessages(items: c.queued, onCancel: c.cancelQueued),
          // Rebuilds as the user types, so Stop turns into Send mid-reply.
          ListenableBuilder(
            listenable: _input,
            builder: (context, _) => _Composer(
              controller: _input,
              // While a question waits, the composer sends the answer. While a
              // reply streams, typing turns Stop into Send (the message queues).
              busy: c.busy && question == null && !c.canSend(_input.text),
              attachments: c.attachments,
              onAttach: _attach,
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
                  horizontal: 18,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: CollapsibleText(
                  text: text,
                  style: TextStyle(
                    color: scheme.onPrimaryContainer,
                    fontSize: 16,
                    height: 1.45,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// An assistant reply: thinking, then text. Either a settled [message] or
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
    // Tool calls are not shown: the app stays a plain conversation. The
    // reply only says it is still working while a tool runs.
    final toolRunning = parts.whereType<ToolCallPart>().any(
      (t) => t.status == ToolStatus.running,
    );
    final thinks = parts.whereType<ThinkPart>().where((p) => p.text.isNotEmpty);
    var text = parts
        .whereType<TextPart>()
        .map((p) => p.text)
        .join('\n\n')
        .trim();
    if (text.isEmpty && message != null) text = message!.text;
    text = stripCitations(text, streaming: streaming).trim();
    final stopped = (live?.aborted ?? false) || (message?.unfinished ?? false);

    final bubble = Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
          if (streaming && text.isNotEmpty && (toolRunning || waiting))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                waiting ? 'Waiting for you…' : 'Working…',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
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
      ),
    );
    return Padding(padding: const EdgeInsets.only(right: 24), child: bubble);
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

/// Opens a tapped chat link in the browser. Only web and mail links.
Future<void> openLink(String? href) async {
  final uri = href == null ? null : Uri.tryParse(href.trim());
  if (uri == null || !{'http', 'https', 'mailto'}.contains(uri.scheme)) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

class _Markdown extends StatelessWidget {
  const _Markdown({required this.text, required this.streaming});
  final String text;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = TextStyle(fontSize: 16, height: 1.45, color: scheme.onSurface);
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
      // GitHub-flavoured so bare URLs ("see https://…") become links too.
      extensionSet: md.ExtensionSet.gitHubFlavored,
      onTapLink: (_, href, _) => openLink(href),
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

/// Messages written while the agent was still replying; they go out one by
/// one when it finishes.
class _QueuedMessages extends StatelessWidget {
  const _QueuedMessages({required this.items, required this.onCancel});

  final List<QueuedMessage> items;
  final void Function(QueuedMessage) onCancel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surface,
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final m in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.schedule,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      m.text.isEmpty ? 'Attachment' : m.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove queued message',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: () => onCancel(m),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
        ],
      ),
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
      decoration: BoxDecoration(color: scheme.surface),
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
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Container(
                padding: const EdgeInsets.fromLTRB(4, 6, 6, 6),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Attach',
                      onPressed: onAttach,
                      icon: const Icon(Icons.add, size: 28),
                    ),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        minLines: 1,
                        maxLines: 6,
                        style: const TextStyle(fontSize: 16, height: 1.4),
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: hint,
                          isDense: true,
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 12,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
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
                              fixedSize: const Size(44, 44),
                            ),
                            onPressed: onStop,
                            icon: const Icon(Icons.stop_rounded),
                          )
                        : IconButton.filled(
                            tooltip: 'Send',
                            style: IconButton.styleFrom(
                              backgroundColor: scheme.onSurface,
                              foregroundColor: scheme.surface,
                              fixedSize: const Size(44, 44),
                            ),
                            onPressed: onSend,
                            icon: const Icon(Icons.arrow_upward),
                          ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
