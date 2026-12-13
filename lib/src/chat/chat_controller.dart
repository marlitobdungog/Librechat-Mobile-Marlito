import 'dart:async';

import 'package:flutter/foundation.dart';

import 'chat_api.dart';
import 'models.dart';
import 'reply_builder.dart';

/// State for one chat screen: history, the reply being streamed, send/stop.
class ChatController extends ChangeNotifier {
  ChatController({
    required this.api,
    required this.agentId,
    this.conversationId,
    String? title,
    this.reconnectDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
    ],
  }) : title = title ?? 'New chat';

  final ChatApi api;
  final String agentId;
  final List<Duration> reconnectDelays;

  String? conversationId;
  String title;

  /// Settled messages, oldest first.
  List<ChatMessage> messages = [];

  /// The user message waiting on a reply, before the server saves it.
  ChatMessage? pendingUser;

  /// The reply being streamed, if any.
  ReplyBuilder? live;

  bool loading = false;
  String? error;

  StartResult? _turn;
  StreamSubscription<void>? _sub;
  bool _disposed = false;

  bool get busy => live != null;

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
      messages = linearize(await api.getMessages(id));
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

  Future<void> send(String text) async {
    final body = text.trim();
    if (body.isEmpty || busy) return;
    error = null;
    final parent = messages.isEmpty ? null : messages.last.id;
    pendingUser = ChatMessage(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      parentId: parent,
      isUser: true,
      text: body,
    );
    live = ReplyBuilder();
    _notify();
    try {
      _turn = await api.start(
        agentId: agentId,
        text: body,
        conversationId: conversationId,
        parentMessageId: parent,
      );
      conversationId = _turn!.conversationId;
      await _consume(resume: false);
    } on Exception catch (e) {
      error = _message(e);
      live = null;
      _notify();
    }
  }

  Future<void> stop() async {
    final t = _turn;
    if (t == null || !busy) return;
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
    // The stream then ends with a `final` frame marked aborted.
  }

  Future<void> _consume({required bool resume}) async {
    final t = _turn!;
    final builder = live!;
    var attempt = 0;
    var isResume = resume;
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
    await _settle(builder);
  }

  Future<void> _settle(ReplyBuilder b) async {
    if (_disposed) return;
    if (b.title != null && b.title!.isNotEmpty) title = b.title!;
    final finalMsg = b.finalMessage;
    if (finalMsg != null && finalMsg.id.isNotEmpty && b.userMessage != null) {
      messages = [...messages, b.userMessage!, finalMsg];
    } else if (conversationId != null) {
      // No usable final frame (reconcile, lost stream): trust the server.
      try {
        messages = linearize(await api.getMessages(conversationId!));
      } on Exception catch (e) {
        error ??= _message(e);
      }
    }
    if (b.error != null) error = b.error;
    if (b.needsApproval) {
      error = 'This agent is waiting for your approval. Open the chat on the web to continue.';
    }
    pendingUser = null;
    live = null;
    _turn = null;
    _notify();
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
    _sub?.cancel();
    super.dispose();
  }
}
