import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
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
