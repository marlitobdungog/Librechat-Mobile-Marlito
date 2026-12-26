import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'attachments.dart';
import 'chat_api.dart';
import 'models.dart';
import 'pending_action.dart';
import 'reply_builder.dart';

/// State for one chat screen: history, the reply being streamed, send/stop.
class ChatController extends ChangeNotifier {
  ChatController({
    required this.api,
    required this.agentId,
    this.conversationId,
    String? title,
    ImageSizer? imageSizer,
    this.reconnectDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
    ],
    this.followUpInterval = const Duration(seconds: 3),
    this.followUpWindow = const Duration(minutes: 10),
  }) : title = title ?? 'New chat',
       _imageSizer =
           imageSizer ??
           ((path) => decodeImageSize(path, (p) => File(p).readAsBytes()));

  final ChatApi api;
  final String agentId;
  final List<Duration> reconnectDelays;

  /// After a reply that handed work to a background sub-agent, the server
  /// starts another reply by itself once that work finishes. The app checks
  /// this often, for this long, to pick it up.
  final Duration followUpInterval;
  final Duration followUpWindow;
  final ImageSizer _imageSizer;

  /// Same default as the web app (`fileLimit` for agents).
  static const maxAttachments = 10;

  String? conversationId;
  String title;

  /// Settled messages, oldest first.
  List<ChatMessage> messages = [];

  /// The user message waiting on a reply, before the server saves it.
  ChatMessage? pendingUser;

  /// The reply being streamed, if any.
  ReplyBuilder? live;

  /// Files chosen for the next message, uploading or uploaded.
  final List<Attachment> attachments = [];

  bool loading = false;

  /// Reading the page before the loaded messages, and whether that failed.
  bool loadingEarlier = false;
  bool earlierFailed = false;

  /// The message nothing older was found for, so it is not asked for again.
  String? _earlierDoneAt;
  String? error;

  StartResult? _turn;
  StreamSubscription<void>? _sub;
  Timer? _watch;
  DateTime? _watchUntil;
  int _ticks = 0;
  bool _ticking = false;
  bool _disposed = false;

  /// Messages written while a reply was still streaming. They are sent one
  /// after another when the reply ends, like the web app's queue.
  final List<QueuedMessage> queued = [];
  bool _preparing = false;
  bool _stoppedByUser = false;

  bool get busy => live != null;

  /// The reply is paused until the user approves tools or answers a
  /// question. Null when nothing is waiting, or the shape is unknown.
  PendingAction? get pendingAction => live?.pending;

  /// True while the user's decision is being sent.
  bool answering = false;

  /// Whether the reply's stream is still open. A paused reply may outlive
  /// its stream (dropped connection); answering then reattaches.
  bool _attached = false;

  bool get hasUploading =>
      attachments.any((a) => a.status == AttachmentStatus.uploading);

  /// What the send button needs: nothing still uploading and something to
  /// send. A message written mid-reply is queued, not refused.
  bool canSend(String text) =>
      !hasUploading &&
      (text.trim().isNotEmpty ||
          attachments.any((a) => a.status == AttachmentStatus.ready));

  /// Messages to render, oldest first, including the in-flight turn.
  List<ChatMessage> get items => [...messages, ?pendingUser];

  /// Load history; if the server is still generating, attach to it.
  Future<void> load() async {
    final id = conversationId;
    if (id == null) return;
    loading = true;
    error = null;
    _notify();
    try {
      messages = await _fetch(id);
      _maybeWatch(recentOnly: true);
      if (await api.isActive(id)) {
        // streamId equals conversationId on bb78404.
        _turn = StartResult(
          streamId: id,
          conversationId: id,
          status: 'resumed',
        );
        live = ReplyBuilder();
        unawaited(_consume(resume: true));
      }
    } on Exception catch (e) {
      error = _message(e);
    } finally {
      loading = false;
      _notify();
    }
  }

  /// Reads the chat again, reaching back as far as what is already shown.
  Future<List<ChatMessage>> _fetch(String id) async =>
      linearize(await api.getMessages(id, from: messages.firstOrNull?.id));

  /// Whether the chat has messages older than the ones loaded.
  bool get hasEarlier {
    final first = messages.firstOrNull;
    return first != null && first.hasEarlier && first.id != _earlierDoneAt;
  }

  Future<void> loadEarlier() async {
    final id = conversationId;
    final first = messages.firstOrNull;
    if (id == null || first == null || !hasEarlier || loadingEarlier) return;
    loadingEarlier = true;
    earlierFailed = false;
    _notify();
    try {
      final page = await api.getMessages(id, before: first.id);
      // A reload that landed meanwhile decides where the chat starts.
      if (messages.firstOrNull?.id == first.id) {
        messages = prependEarlier(page, messages);
        if (messages.first.id == first.id) _earlierDoneAt = first.id;
      }
    } on Exception {
      earlierFailed = true;
    } finally {
      loadingEarlier = false;
      _notify();
    }
  }

  Future<void> send(String text) async {
    final body = text.trim();
    if (hasUploading) {
      error = 'Wait for the files to finish uploading.';
      _notify();
      return;
    }
    if (attachments.any((a) => a.status == AttachmentStatus.failed)) {
      error = 'A file failed to upload. Retry it or remove it first.';
      _notify();
      return;
    }
    final sending = List<Attachment>.of(attachments);
    final refs = [for (final a in sending) ?a.ref];
    if (body.isEmpty && refs.isEmpty) return;
    if (busy || _preparing) {
      _enqueue(body, refs, sending);
      return;
    }
    if (conversationId != null && _watchUntil != null) {
      // Still owed a sub-agent's follow-up: look first, so this message
      // continues from the newest reply (or waits behind a running one).
      _pauseWatching();
      _preparing = true;
      try {
        if (await _catchUp()) {
          _enqueue(body, refs, sending);
          return;
        }
      } finally {
        _preparing = false;
      }
      if (_disposed) return;
    }
    attachments.clear();
    await _start(body, refs, restore: sending);
  }

  void _enqueue(String body, List<FileRef> refs, List<Attachment> sending) {
    error = null;
    queued.add(
      QueuedMessage(
        id: 'queued-${DateTime.now().microsecondsSinceEpoch}',
        text: body,
        files: refs,
      ),
    );
    attachments.removeWhere(sending.contains);
    _notify();
  }

  /// Drops a message that is still waiting its turn.
  void cancelQueued(QueuedMessage m) {
    if (queued.remove(m)) _notify();
  }

  /// Starts one turn now. [restore] are uploaded files to put back in the tray
  /// if the start fails; [from] is the queued message being sent, kept at the
  /// front of the queue on failure.
  Future<void> _start(
    String body,
    List<FileRef> refs, {
    List<Attachment> restore = const [],
    QueuedMessage? from,
  }) async {
    error = null;
    _stoppedByUser = false;
    final parent = messages.isEmpty ? null : messages.last.id;
    pendingUser = ChatMessage(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      parentId: parent,
      isUser: true,
      text: body,
      files: refs,
    );
    live = ReplyBuilder();
    _notify();
    try {
      _turn = await api.start(
        agentId: agentId,
        text: body,
        conversationId: conversationId,
        parentMessageId: parent,
        files: refs,
      );
      conversationId = _turn!.conversationId;
      await _consume(resume: false);
    } on Exception catch (e) {
      error = _message(e);
      // The files are already uploaded; put them back so a retry works.
      attachments.addAll(restore);
      if (from != null) queued.insert(0, from);
      pendingUser = null;
      live = null;
      _notify();
      _maybeWatch();
    }
  }

  /// Before sending, checks whether the server has moved on without us (a
  /// sub-agent's follow-up turn). Returns true when that turn is running and
  /// has been attached, so the new message should wait behind it.
  Future<bool> _catchUp() async {
    final id = conversationId;
    if (id == null || _watchUntil == null) return false;
    try {
      if (await api.isActive(id)) {
        if (_disposed) return false;
        if (busy) return true;
        _stopWatching();
        _attachRunning(id);
        return true;
      }
      final fresh = await _fetch(id);
      if (_disposed) return false;
      if (fresh.isNotEmpty &&
          (messages.isEmpty || fresh.last.id != messages.last.id)) {
        // The follow-up already landed; the next message must continue it.
        messages = fresh;
        _stopWatching();
        _notify();
        _maybeWatch();
      }
    } on Exception {
      // Offline: send anyway, the server decides.
    }
    return false;
  }

  void _attachRunning(String id) {
    // streamId equals conversationId on bb78404.
    _turn = StartResult(streamId: id, conversationId: id, status: 'resumed');
    live = ReplyBuilder();
    _notify();
    unawaited(_consume(resume: true));
  }

  void _drainQueue({required bool held}) {
    if (_disposed || held || busy || _preparing || queued.isEmpty) return;
    final next = queued.removeAt(0);
    _notify();
    unawaited(_start(next.text, next.files, from: next));
  }

  /// Adds chosen files and uploads them one after another. Images are
  /// measured first because the server routes them by pixel size.
  Future<void> attach(List<ChosenFile> picked) async {
    if (picked.isEmpty) return;
    final room = maxAttachments - attachments.length;
    if (room <= 0) {
      error = 'You can attach up to $maxAttachments files to one message.';
      _notify();
      return;
    }
    if (picked.length > room) {
      error = 'You can attach up to $maxAttachments files to one message.';
    } else {
      error = null;
    }
    final added = <Attachment>[];
    for (final f in picked.take(room)) {
      final a = Attachment(
        id: newFileId(),
        name: f.name,
        mimeType: mimeTypeFor(f),
        path: f.path,
      );
      try {
        a.size = await File(f.path).length();
      } on Exception {
        // Size is only for display.
      }
      attachments.add(a);
      added.add(a);
    }
    _notify();
    for (final a in added) {
      if (_disposed) return;
      // The user may have removed it while an earlier one was uploading.
      if (attachments.contains(a)) await _upload(a);
    }
  }

  Future<void> retryAttachment(Attachment a) async {
    if (!attachments.contains(a) || a.status != AttachmentStatus.failed) return;
    await _upload(a);
  }

  void removeAttachment(Attachment a) {
    a.cancel?.cancel();
    attachments.remove(a);
    if (attachments.every((x) => x.status != AttachmentStatus.failed) &&
        error != null &&
        error!.startsWith('A file failed')) {
      error = null;
    }
    _notify();
  }

  Future<void> _upload(Attachment a) async {
    a
      ..status = AttachmentStatus.uploading
      ..progress = 0
      ..error = null
      ..cancel = CancelToken();
    _notify();
    try {
      if (a.isImage && a.width == null) {
        final size = await _imageSizer(a.path);
        if (size != null) {
          a
            ..width = size.$1
            ..height = size.$2;
        }
      }
      final ref = await api.uploadFile(
        path: a.path,
        name: a.name,
        mimeType: a.mimeType,
        fileId: a.id,
        agentId: agentId,
        conversationId: conversationId,
        width: a.width,
        height: a.height,
        cancelToken: a.cancel,
        onProgress: (p) {
          a.progress = p;
          _notify();
        },
      );
      a
        ..ref = ref
        ..status = AttachmentStatus.ready
        ..progress = 1;
    } on Exception catch (e) {
      if (a.cancel?.isCancelled ?? false) return;
      a
        ..status = AttachmentStatus.failed
        ..error = _message(e);
    }
    _notify();
  }

  Future<void> stop() async {
    final t = _turn;
    if (t == null || !busy) return;
    _stoppedByUser = true;
    try {
      await api.abort(
        conversationId: t.conversationId,
        streamId: t.streamId,
        generationCreatedAt: t.generationCreatedAt,
      );
    } on Exception catch (e) {
      error = _message(e);
      _notify();
    }
    // The stream then ends with a `final` frame marked aborted. A paused
    // reply may have no stream left, so reload it from the server instead.
    final b = live;
    if (b != null && !_attached && b.pending != null) {
      b.clearPause();
      await _settle(b);
    }
  }

  Future<void> _consume({required bool resume}) async {
    final t = _turn!;
    final builder = live!;
    var attempt = 0;
    var isResume = resume;
    _attached = true;
    while (!_disposed) {
      try {
        final done = Completer<void>();
        _sub = api
            .stream(t.streamId, resume: isResume)
            .listen(
              (e) {
                if (builder.apply(e.event, e.data)) _notify();
                if (builder.isDone) _sub?.cancel().whenComplete(done.complete);
              },
              onError: done.completeError,
              onDone: () {
                if (!done.isCompleted) done.complete();
              },
              cancelOnError: true,
            );
        await done.future;
      } on ChatApiException catch (e) {
        // 404: stream finished or expired. Fall through to a refetch.
        if (e.statusCode == 404) break;
        if (e.statusCode != null && e.statusCode! < 500) {
          builder.error = e.message;
          break;
        }
      } on Exception {
        // Network drop: reconnect below.
      }
      if (builder.isDone || attempt >= reconnectDelays.length) break;
      await Future<void>.delayed(reconnectDelays[attempt++]);
      isResume = true;
    }
    _attached = false;
    // A paused reply stays on screen, waiting for the user, even without a
    // stream: answering reattaches. Stale objects (an older turn) are ignored.
    if (!_disposed &&
        identical(live, builder) &&
        builder.pending != null &&
        !builder.isDone) {
      _notify();
      return;
    }
    await _settle(builder);
  }

  /// Approves or denies every tool call in the pending approval. With
  /// [always], the same tools run without asking for the rest of the chat
  /// (only offered when the server allows it).
  Future<void> decideTools({required bool approve, bool always = false}) {
    final p = pendingAction;
    if (p == null || !p.isToolApproval) return Future.value();
    return _answer(
      p,
      decisions: [
        for (final t in p.tools)
          {
            'tool_call_id': t.toolCallId,
            'decision': approve ? 'approve' : 'reject',
            if (approve && always) 'scope': 'session',
          },
      ],
    );
  }

  /// Answers the agent's question(s). For one question pass [answer]; for a
  /// batch pass [answers] keyed by question id.
  Future<void> answerQuestion({String? answer, Map<String, String>? answers}) {
    final p = pendingAction;
    if (p == null || !p.isQuestion) return Future.value();
    if (p.batched) {
      final all =
          answers ?? (answer == null ? null : {p.questions.first.id!: answer});
      if (all == null) return Future.value();
      return _answer(p, answers: all);
    }
    final a = answer ?? answers?.values.firstOrNull;
    if (a == null || a.trim().isEmpty) return Future.value();
    return _answer(p, answer: a.trim());
  }

  Future<void> _answer(
    PendingAction p, {
    List<Map<String, dynamic>>? decisions,
    String? answer,
    Map<String, String>? answers,
  }) async {
    final builder = live;
    final t = _turn;
    if (answering || builder == null || t == null) return;
    answering = true;
    error = null;
    _notify();
    try {
      await api.resume(
        conversationId: p.conversationId ?? t.conversationId,
        actionId: p.actionId,
        agentId: p.resumeAgentId ?? agentId,
        generationCreatedAt: t.generationCreatedAt,
        decisions: decisions,
        answer: answer,
        answers: answers,
      );
      if (!identical(live, builder)) return;
      builder.clearPause();
      // The rest of the reply arrives on the open stream, or on a new one.
      if (!_attached) unawaited(_consume(resume: true));
    } on ChatApiException catch (e) {
      if (!identical(live, builder)) return;
      error = e.statusCode == 409
          ? 'That request is no longer waiting (it expired or was answered elsewhere).'
          : e.message;
      if (e.statusCode == 409) {
        // Find out what the server has now.
        builder.clearPause();
        if (!_attached) unawaited(_consume(resume: true));
      }
    } on Exception catch (e) {
      error = _message(e);
    } finally {
      answering = false;
      _notify();
    }
  }

  Future<void> _settle(ReplyBuilder b) async {
    if (_disposed) return;
    if (b.title != null && b.title!.isNotEmpty) title = b.title!;
    final finalMsg = b.finalMessage;
    if (finalMsg != null && finalMsg.id.isNotEmpty && b.userMessage != null) {
      var user = b.userMessage!;
      // Keep the attachments on screen if the server's copy omits them.
      final sent = pendingUser?.files ?? const <FileRef>[];
      if (user.files.isEmpty && sent.isNotEmpty) {
        user = ChatMessage(
          id: user.id,
          parentId: user.parentId,
          isUser: true,
          text: user.text,
          content: user.content,
          sender: user.sender,
          createdAt: user.createdAt,
          files: sent,
        );
      }
      messages = [...messages, user, finalMsg];
    } else if (conversationId != null) {
      // No usable final frame (reconcile, lost stream): trust the server.
      try {
        messages = await _fetch(conversationId!);
      } on Exception catch (e) {
        error ??= _message(e);
      }
    }
    if (b.error != null) error = b.error;
    if (b.needsApproval) {
      // Only for a pause this app cannot show (a newer server shape).
      error = 'This agent is waiting for your approval. Open the chat on the web to continue.';
    }
    pendingUser = null;
    live = null;
    _turn = null;
    _notify();
    _maybeWatch();
    // After a stop or an error the queue waits for the user instead.
    _drainQueue(held: _stoppedByUser || b.aborted || b.error != null);
  }

  /// True when the newest reply handed work to a background sub-agent.
  bool get _awaitingBackgroundWork {
    if (messages.isEmpty) return false;
    final last = messages.last;
    return !last.isUser &&
        last.content.whereType<ToolCallPart>().any((t) => t.isInternal);
  }

  void _maybeWatch({bool recentOnly = false}) {
    if (_disposed) return;
    if (_awaitingBackgroundWork) {
      final at = messages.last.createdAt;
      // A chat reopened long after the fact is not waiting on anything.
      if (recentOnly &&
          at != null &&
          DateTime.now().difference(at) > followUpWindow) {
        return;
      }
      _watchUntil = DateTime.now().add(followUpWindow);
      _ticks = 0;
    } else if (_watchUntil == null || DateTime.now().isAfter(_watchUntil!)) {
      // Not waiting on a sub-agent. (A wait that began earlier survives the
      // user's own messages in between, until its window runs out.)
      return;
    }
    _watch ??= Timer.periodic(followUpInterval, (_) => _tick());
  }

  /// Stops the timer but remembers that a follow-up is still owed.
  void _pauseWatching() {
    _watch?.cancel();
    _watch = null;
  }

  void _stopWatching() {
    _pauseWatching();
    _watchUntil = null;
  }

  Future<void> _tick() async {
    final id = conversationId;
    if (_disposed ||
        id == null ||
        busy ||
        _ticking ||
        _watchUntil == null ||
        DateTime.now().isAfter(_watchUntil!)) {
      if (_watchUntil != null && DateTime.now().isAfter(_watchUntil!)) {
        _stopWatching();
      }
      return;
    }
    _ticking = true;
    try {
      if (await api.isActive(id)) {
        if (_disposed || busy) return;
        _stopWatching();
        _attachRunning(id);
        return;
      }
      // The follow-up may have finished between two checks; look for it.
      if (++_ticks % 4 == 0) {
        final fresh = await _fetch(id);
        if (_disposed || busy) return;
        if (fresh.isNotEmpty && fresh.last.id != messages.last.id) {
          messages = fresh;
          _stopWatching();
          _notify();
          _maybeWatch();
        }
      }
    } on Exception {
      // Offline or a server hiccup: try again on the next tick.
    } finally {
      _ticking = false;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static String _message(Exception e) => switch (e) {
    ChatApiException(:final message) => message,
    _ => e.toString().replaceFirst(RegExp(r'^\w+Exception\(?\d*\)?: ?'), ''),
  };

  @override
  void dispose() {
    _disposed = true;
    _watch?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}

/// A message written while a reply was streaming, waiting to be sent.
class QueuedMessage {
  const QueuedMessage({
    required this.id,
    required this.text,
    this.files = const [],
  });

  final String id;
  final String text;
  final List<FileRef> files;
}
