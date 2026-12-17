import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/chat/attachments.dart';
import 'package:librechat_mobile/src/chat/chat_api.dart';
import 'package:librechat_mobile/src/chat/chat_controller.dart';
import 'package:librechat_mobile/src/chat/models.dart';

import 'fake_chat_server.dart';

void main() {
  late FakeChatServer server;
  late ChatApi api;

  setUp(() {
    server = FakeChatServer();
    api = ChatApi(
      Dio(BaseOptions(baseUrl: 'https://chat.example.com'))
        ..httpClientAdapter = server,
    );
  });

  ChatController controller({String? conversationId}) => ChatController(
    api: api,
    agentId: 'agent_1',
    conversationId: conversationId,
    imageSizer: (_) async => (64, 48),
    reconnectDelays: const [Duration.zero, Duration.zero],
  );

  test('send streams a reply and settles on the final message', () async {
    final c = controller();
    var sawLiveText = false;
    c.addListener(() {
      final text = c.live?.parts
          .whereType<TextPart>()
          .map((p) => p.text)
          .join();
      if (text != null && text.isNotEmpty && !c.live!.isDone) {
        sawLiveText = true;
      }
    });
    await c.send('please calc 2+2');

    expect(sawLiveText, isTrue, reason: 'UI got partial text while streaming');
    expect(c.busy, isFalse);
    expect(c.error, isNull);
    expect(c.conversationId, 'conv-1');
    expect(c.messages.map((m) => m.isUser), [true, false]);
    expect(c.messages.last.displayText, 'The calculator says 4.');

    final start = server.requests.firstWhere(
      (r) => r.path == '/api/agents/chat/agents',
    );
    final body = start.data as Map;
    expect(body['agent_id'], 'agent_1');
    expect(body['parentMessageId'], noParentId);
    expect(body.containsKey('conversationId'), isFalse);
  });

  test('follow-up sends conversationId and the last reply as parent', () async {
    final c = controller();
    await c.send('please calc 2+2');
    await c.send('again');
    final starts = server.requests
        .where((r) => r.path == '/api/agents/chat/agents')
        .toList();
    final body = starts.last.data as Map;
    expect(body['conversationId'], 'conv-1');
    expect(body['parentMessageId'], 'b468fafe-7234-45cb-a508-1cc423afa9a7');
  });

  test('reconnects with resume after a dropped stream', () async {
    server.streamFailuresLeft = 1;
    final c = controller();
    await c.send('please calc 2+2');
    final streams = server.requests
        .where((r) => r.path.startsWith('/api/agents/chat/stream/'))
        .toList();
    expect(streams, hasLength(2));
    expect(streams.last.queryParameters['resume'], true);
    expect(c.messages.last.displayText, 'The calculator says 4.');
  });

  test(
    'stream that never finishes falls back to refetching messages',
    () async {
      server.streamBody = ''; // no frames at all
      server.messages = [
        {
          'messageId': 'u',
          'parentMessageId': noParentId,
          'isCreatedByUser': true,
          'text': 'hi',
          'createdAt': '2026-12-13T10:00:00Z',
        },
        {
          'messageId': 'a',
          'parentMessageId': 'u',
          'isCreatedByUser': false,
          'text': '',
          'content': [
            {'type': 'text', 'text': 'from history'},
          ],
          'createdAt': '2026-12-13T10:00:01Z',
        },
      ];
      final c = controller();
      await c.send('hi');
      expect(c.messages.last.displayText, 'from history');
      expect(c.busy, isFalse);
    },
  );

  test('opening a chat that is still running attaches with resume', () async {
    server.active = true;
    final c = controller(conversationId: 'conv-1');
    await c.load();
    // Let the background stream finish.
    while (c.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final stream = server.requests.firstWhere(
      (r) => r.path.startsWith('/api/agents/chat/stream/'),
    );
    expect(stream.queryParameters['resume'], true);
    expect(c.messages.last.displayText, 'The calculator says 4.');
  });

  test('server errors show and leave the chat usable', () async {
    final c = ChatController(
      api: ChatApi(
        Dio(BaseOptions(baseUrl: 'https://x'))..httpClientAdapter = _Failing(),
      ),
      agentId: 'a',
    );
    await c.send('hi');
    expect(c.error, 'Too many messages.');
    expect(c.busy, isFalse);
  });

  group('paused for approval', () {
    final paused = File('test/fixtures/stream_approval_paused.sse')
        .readAsStringSync();
    final resumed = File('test/fixtures/stream_approval_resumed.sse')
        .readAsStringSync();

    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 200 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(ok(), isTrue);
    }

    test('a dropped stream keeps the approval; approving reattaches and '
        'finishes the reply', () async {
      // The stream ends right after the pause (like a phone losing signal).
      server.streamBody = paused;
      server.onResume = (o) {
        server.streamBody = resumed;
        return {
          'streamId': 'conv-1',
          'conversationId': 'conv-1',
          'status': 'resuming',
        };
      };
      final c = controller();
      await c.send('calc 2+2');
      expect(c.busy, isTrue, reason: 'still waiting for the user');
      expect(c.error, isNull, reason: 'no "open the web" banner');
      expect(c.pendingAction!.tools.single.name, 'calculator');

      await c.decideTools(approve: true);
      final body =
          server.requests
                  .lastWhere((r) => r.path == '/api/agents/chat/resume')
                  .data
              as Map;
      expect(body['actionId'], '3c443c7e-e55a-4ae1-85b2-651e323f8e5c');
      expect(body['agent_id'], 'agent_RxPucGMSyQe51KIWcxPNV');
      expect(body['endpoint'], 'agents');
      expect(body['conversationId'], '1e84e140-cd82-4e25-8ed4-8fd0237bcf33');
      expect(body['generationCreatedAt'], 1);
      expect(body['decisions'], [
        {'tool_call_id': 'call_1', 'decision': 'approve'},
      ]);

      await until(() => !c.busy);
      expect(c.error, isNull);
      expect(c.pendingAction, isNull);
      expect(c.messages.last.displayText, 'Tool said: 4');
      final streams = server.requests
          .where((r) => r.path.startsWith('/api/agents/chat/stream/'))
          .toList();
      expect(streams.last.queryParameters['resume'], true);
      c.dispose();
    });

    test('deny sends reject, and always-allow sends a session scope', () async {
      server.streamBody = paused;
      final sent = <Object?>[];
      server.onResume = (o) {
        sent.add((o.data as Map)['decisions']);
        return {'streamId': 'conv-1', 'status': 'resuming'};
      };
      final c = controller();
      await c.send('calc 2+2');
      await c.decideTools(approve: false);
      expect(sent.last, [
        {'tool_call_id': 'call_1', 'decision': 'reject'},
      ]);
      c.dispose();

      final d = controller();
      await d.send('calc 2+2');
      await d.decideTools(approve: true, always: true);
      expect(sent.last, [
        {'tool_call_id': 'call_1', 'decision': 'approve', 'scope': 'session'},
      ]);
      d.dispose();
    });

    test('an answer the server no longer wants explains why', () async {
      server.streamBody = paused;
      server.resumeStatus = 409;
      server.onResume = (o) {
        server.streamBody = resumed;
        return {'error': 'This decision targets a stale action'};
      };
      final c = controller();
      await c.send('calc 2+2');
      await c.decideTools(approve: true);
      expect(c.error, contains('no longer waiting'));
      await until(() => !c.busy);
      expect(c.pendingAction, isNull);
      c.dispose();
    });

    test('answers to batched questions go out keyed by id', () async {
      server.streamBody = File('test/fixtures/stream_question_sync.sse')
          .readAsStringSync();
      Map? body;
      server.onResume = (o) {
        body = o.data as Map;
        return {'streamId': 'conv-1', 'status': 'resuming'};
      };
      final c = controller();
      await c.send('ask me');
      expect(c.pendingAction!.questions, hasLength(2));
      await c.answerQuestion(answers: {'dates': 'yes', 'checkout': 'no'});
      expect(body!['answers'], {'dates': 'yes', 'checkout': 'no'});
      expect(body!.containsKey('answer'), isFalse);
      c.dispose();
    });

    test('stop while paused with no stream reloads the chat', () async {
      server.streamBody = paused;
      final c = controller();
      await c.send('calc 2+2');
      expect(c.busy, isTrue);
      await c.stop();
      expect(c.busy, isFalse);
      expect(c.pendingAction, isNull);
      expect(
        server.requests.map((r) => r.path),
        contains('/api/agents/chat/abort'),
      );
      c.dispose();
    });
  });

  group('follow-up after a background sub-agent', () {
    Map<String, dynamic> user() => {
      'messageId': 'u',
      'parentMessageId': noParentId,
      'isCreatedByUser': true,
      'text': 'latest news?',
      'createdAt': '2026-12-13T10:00:00Z',
    };
    Map<String, dynamic> started() => {
      'messageId': 'a1',
      'parentMessageId': 'u',
      'isCreatedByUser': false,
      'text': '',
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {'id': 't1', 'name': 'subagent', 'args': '{}'},
        },
        {'type': 'text', 'text': "I'll look that up."},
      ],
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    Map<String, dynamic> answer() => {
      'messageId': 'a2',
      'parentMessageId': 'a1',
      'isCreatedByUser': false,
      'text': '',
      'content': [
        {'type': 'text', 'text': 'Here is the news.'},
      ],
      'createdAt': '2026-12-13T10:01:00Z',
    };

    ChatController watching() => ChatController(
      api: api,
      agentId: 'agent_1',
      conversationId: 'conv-1',
      reconnectDelays: const [Duration.zero],
      followUpInterval: const Duration(milliseconds: 20),
      followUpWindow: const Duration(seconds: 5),
    );

    test('a reply that finished while the chat is open shows up', () async {
      server.messages = [user(), started()];
      final c = watching();
      await c.load();
      expect(c.messages.last.id, 'a1');

      // The sub-agent finishes and the server writes its follow-up.
      server.messages = [user(), started(), answer()];
      for (var i = 0; i < 40 && c.messages.last.id != 'a2'; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(c.messages.last.displayText, 'Here is the news.');
      c.dispose();
    });

    test('an ordinary reply does not start any checking', () async {
      server.messages = [
        user(),
        {...answer(), 'messageId': 'a1', 'parentMessageId': 'u'},
      ];
      final c = watching();
      await c.load();
      server.messages = [user(), started(), answer()];
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(c.messages.last.id, 'a1');
      c.dispose();
    });
  });

  group('writing while the agent is busy', () {
    final paused = File('test/fixtures/stream_approval_paused.sse')
        .readAsStringSync();

    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 200 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ok(), isTrue, reason: 'timed out');
    }

    test('a message sent mid-reply queues and goes out afterwards', () async {
      final c = controller();
      expect(c.canSend('x'), isTrue);
      final first = c.send('first');
      expect(c.busy, isTrue);
      expect(c.canSend('second'), isTrue, reason: 'not blocked while busy');
      await c.send('second');
      expect(c.queued.map((m) => m.text), ['second']);
      await first;
      await until(() => c.queued.isEmpty && !c.busy && c.messages.length == 4);
      final starts = server.requests
          .where((r) => r.path == '/api/agents/chat/agents')
          .toList();
      expect(starts, hasLength(2));
      expect((starts[1].data as Map)['text'], 'second');
      expect((starts[1].data as Map)['conversationId'], 'conv-1');
      c.dispose();
    });

    test('a queued message can be removed before it is sent', () async {
      server.streamBody = paused;
      final c = controller();
      await c.send('ask me');
      expect(c.busy, isTrue);
      await c.send('later');
      c.cancelQueued(c.queued.single);
      expect(c.queued, isEmpty);
      c.dispose();
    });

    test('after Stop the queue waits instead of sending by itself', () async {
      server.streamBody = paused;
      final c = controller();
      await c.send('ask me');
      await c.send('later');
      await c.stop();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(c.queued.map((m) => m.text), ['later']);
      expect(
        server.requests.where((r) => r.path == '/api/agents/chat/agents'),
        hasLength(1),
      );
      c.dispose();
    });
  });

  group('chatting while a sub-agent works', () {
    Map<String, dynamic> user() => {
      'messageId': 'u',
      'parentMessageId': noParentId,
      'isCreatedByUser': true,
      'text': 'latest news?',
      'createdAt': '2026-12-13T10:00:00Z',
    };
    Map<String, dynamic> started() => {
      'messageId': 'a1',
      'parentMessageId': 'u',
      'isCreatedByUser': false,
      'text': '',
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {'id': 't1', 'name': 'subagent', 'args': '{}'},
        },
        {'type': 'text', 'text': "I'll look that up."},
      ],
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    Map<String, dynamic> reply(String id, String parent, String text) => {
      'messageId': id,
      'parentMessageId': parent,
      'isCreatedByUser': false,
      'text': '',
      'content': [
        {'type': 'text', 'text': text},
      ],
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };

    ChatController watching() => ChatController(
      api: api,
      agentId: 'agent_1',
      conversationId: 'conv-1',
      reconnectDelays: const [Duration.zero],
      followUpInterval: const Duration(milliseconds: 20),
      followUpWindow: const Duration(seconds: 5),
    );

    test(
      'the follow-up still arrives after the user chats in between',
      () async {
        server.messages = [user(), started()];
        final c = watching();
        await c.load();
        // The user chats; the server answers it with an ordinary reply.
        await c.send('meanwhile, calc 2+2');
        expect(c.busy, isFalse);
        // Later the sub-agent finishes and the server writes its follow-up.
        server.messages = [
          user(),
          started(),
          {...user(), 'messageId': 'u2', 'parentMessageId': 'a1'},
          reply('a2', 'u2', 'The calculator says 4.'),
          reply('a3', 'a2', 'The news.'),
        ];
        for (var i = 0; i < 100 && c.messages.last.id != 'a3'; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(c.messages.last.displayText, 'The news.');
        c.dispose();
      },
    );

    test(
      'a follow-up that landed unseen is the parent of the next message',
      () async {
        server.messages = [user(), started()];
        final c = watching();
        await c.load();
        // Landed on the server just now; the app has not noticed yet.
        server.messages = [user(), started(), reply('a2', 'a1', 'The news.')];
        await c.send('thanks');
        final start = server.requests.lastWhere(
          (r) => r.path == '/api/agents/chat/agents',
        );
        expect((start.data as Map)['parentMessageId'], 'a2');
        c.dispose();
      },
    );

    test(
      'while the follow-up turn is running, a new message waits behind it',
      () async {
        server.messages = [user(), started()];
        final c = watching();
        await c.load();
        server.active = true;
        await c.send('one more thing');
        expect(c.queued.map((m) => m.text), ['one more thing']);
        expect(c.busy, isTrue, reason: 'attached to the running follow-up');
        server.active = false;
        for (var i = 0; i < 200 && (c.busy || c.queued.isNotEmpty); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(
          server.requests.where((r) => r.path == '/api/agents/chat/agents'),
          hasLength(1),
        );
        c.dispose();
      },
    );
  });

  group('attachments', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('attach_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    ChosenFile file(String name, [String body = 'hello']) {
      final f = File('${dir.path}/$name')..writeAsStringSync(body);
      return ChosenFile(path: f.path, name: name);
    }

    test(
      'images go to /images with their size, other files to /files',
      () async {
        final c = controller();
        await c.attach([file('photo.png'), file('my notes.txt')]);

        expect(c.attachments.map((a) => a.status), [
          AttachmentStatus.ready,
          AttachmentStatus.ready,
        ]);
        final uploads = server.requests
            .where((r) => r.path.startsWith('/api/files'))
            .toList();
        expect(uploads.map((r) => r.path), ['/api/files/images', '/api/files']);

        final image = uploads[0].data as FormData;
        final fields = Map.fromEntries(image.fields);
        expect(fields['endpoint'], 'agents');
        expect(fields['agent_id'], 'agent_1');
        expect(fields['message_file'], 'true');
        expect(fields['width'], '64');
        expect(fields['height'], '48');
        expect(fields.containsKey('conversationId'), isFalse);
        expect(image.files.single.value.contentType?.mimeType, 'image/png');

        final doc = Map.fromEntries((uploads[1].data as FormData).fields);
        expect(doc.containsKey('width'), isFalse);
        // The name travels URI-encoded, as the web app sends it.
        expect(
          (uploads[1].data as FormData).files.single.value.filename,
          'my%20notes.txt',
        );
        expect(c.attachments[1].ref!.filename, 'my notes.txt');
        c.dispose();
      },
    );

    test('send includes the uploaded files and clears the tray', () async {
      final c = controller();
      await c.attach([file('photo.png'), file('a.txt')]);
      expect(c.canSend(''), isTrue, reason: 'files alone are enough');
      await c.send('what is in these? calc 1+1');

      final body =
          server.requests
                  .firstWhere((r) => r.path == '/api/agents/chat/agents')
                  .data
              as Map;
      final files = (body['files'] as List).cast<Map>();
      expect(files.map((f) => f['file_id']), ['srv-1', 'srv-2']);
      expect(files[0]['type'], 'image/png');
      expect(files[0]['width'], 64);
      expect(files[0]['filepath'], '/images/user/srv-1__photo.png');
      expect(c.attachments, isEmpty);
      // The saved user message keeps the files even if the server omits them.
      expect(c.messages.first.files.map((f) => f.filename), [
        'photo.png',
        'a.txt',
      ]);
      c.dispose();
    });

    test(
      'a refused upload fails with the server message and can be retried',
      () async {
        server.uploadFailuresLeft = 1;
        final c = controller();
        await c.attach([file('bad.bin')]);
        final a = c.attachments.single;
        expect(a.status, AttachmentStatus.failed);
        expect(a.error, 'File type is not supported');

        await c.send('hi');
        expect(c.error, contains('failed to upload'));
        expect(
          server.requests.where((r) => r.path == '/api/agents/chat/agents'),
          isEmpty,
          reason: 'nothing is sent while a file is failed',
        );

        await c.retryAttachment(a);
        expect(a.status, AttachmentStatus.ready);
        c.removeAttachment(a);
        expect(c.attachments, isEmpty);
        c.dispose();
      },
    );

    test('at most ten files per message', () async {
      final c = controller();
      await c.attach([for (var i = 0; i < 12; i++) file('f$i.txt')]);
      expect(c.attachments.length, ChatController.maxAttachments);
      expect(c.error, contains('up to 10'));
      c.dispose();
    });

    test('a send that fails keeps the uploaded files for a retry', () async {
      final c = controller();
      await c.attach([file('a.txt')]);
      server.requests.clear();
      // Make the start call fail.
      final failing = ChatController(
        api: ChatApi(
          Dio(BaseOptions(baseUrl: 'https://chat.example.com'))
            ..httpClientAdapter = _FailStart(server),
        ),
        agentId: 'agent_1',
      );
      failing.attachments.addAll(c.attachments);
      await failing.send('hello');
      expect(failing.error, isNotNull);
      expect(failing.attachments.length, 1);
      expect(failing.pendingUser, isNull);
      failing.dispose();
      c.dispose();
    });
  });
}

class _Failing extends FakeChatServer {
  @override
  Future<ResponseBody> fetch(o, s, f) async => ResponseBody.fromString(
    '{"message":"Too many messages."}',
    429,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

/// Answers every chat start with a server error.
class _FailStart implements HttpClientAdapter {
  _FailStart(this.inner);
  final FakeChatServer inner;

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (o.path == '/api/agents/chat/agents') {
      return ResponseBody.fromString(
        '{"message":"Server is busy"}',
        503,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return inner.fetch(o, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
