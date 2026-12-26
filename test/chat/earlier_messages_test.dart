import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/chat/chat_api.dart';
import 'package:librechat_mobile/src/chat/chat_controller.dart';
import 'package:librechat_mobile/src/chat/models.dart';
import 'package:librechat_mobile/src/ui/chat_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_chat_server.dart';

/// A server holding [total] messages, answering in pages of [size].
void servePages(FakeChatServer server, {int total = 100, int size = 40}) {
  Map<String, dynamic> message(int i, int start) => {
    'messageId': 'm$i',
    'parentMessageId': i == 0 ? noParentId : 'm${i - 1}',
    'isCreatedByUser': i.isEven,
    'text': 'Message $i',
    'createdAt': DateTime.utc(2026, 1, 1, 0, i).toIso8601String(),
    if (i == start && start > 0) 'hasEarlier': true,
  };
  server.messagePage = (query) {
    int at(String key) => int.parse(query[key]!.substring(1));
    final end = query.containsKey('before') ? at('before') : total;
    var start = end - size;
    if (query.containsKey('from') && at('from') < start) start = at('from');
    if (start < 0) start = 0;
    return [for (var i = start; i < end; i++) message(i, start)];
  };
}

void main() {
  late FakeChatServer server;
  late ChatController c;

  setUp(() {
    server = FakeChatServer();
    c = ChatController(
      api: ChatApi(
        Dio(BaseOptions(baseUrl: 'https://chat.example.com'))
          ..httpClientAdapter = server,
      ),
      agentId: 'agent_1',
      conversationId: 'conv-1',
    );
  });

  test(
    'opens on the newest page and reads back to the first message',
    () async {
      servePages(server);
      await c.load();
      expect(c.messages.first.id, 'm60');
      expect(c.hasEarlier, isTrue);

      await c.loadEarlier();
      expect(c.messages.first.id, 'm20');
      expect(c.messages, hasLength(80));

      await c.load();
      expect(
        c.messages.first.id,
        'm20',
        reason: 'a reload keeps what is shown',
      );

      await c.loadEarlier();
      expect(c.messages.map((m) => m.id), [
        for (var i = 0; i < 100; i++) 'm$i',
      ]);
      expect(c.hasEarlier, isFalse);
    },
  );

  test('a server that sends the whole chat has nothing earlier', () async {
    server.messages = [
      {'messageId': 'a', 'parentMessageId': noParentId, 'text': 'hi'},
    ];
    await c.load();
    expect(c.hasEarlier, isFalse);
    await c.loadEarlier();
    expect(
      server.requests.where((r) => r.path.contains('/messages/')),
      hasLength(1),
    );
  });

  test('a failed page can be tried again', () async {
    servePages(server);
    await c.load();
    server.messagesFail = true;
    await c.loadEarlier();
    expect(c.earlierFailed, isTrue);
    expect(c.messages, hasLength(40));
    server.messagesFail = false;
    await c.loadEarlier();
    expect(c.earlierFailed, isFalse);
    expect(c.messages, hasLength(80));
  });

  test('stops asking when the server finds nothing before a message', () async {
    servePages(server);
    await c.load();
    server.messagePage = (_) => [];
    await c.loadEarlier();
    expect(c.hasEarlier, isFalse);
  });

  testWidgets('scrolling up loads earlier messages without a jump', (
    tester,
  ) async {
    servePages(server);
    Future<void> settle() => tester.runAsync(() async {
      while (c.loading || c.loadingEarlier) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.runAsync(
      () => tester.pumpWidget(
        MaterialApp(
          home: ChatScreen(controller: c, agentName: 'Calc Helper'),
        ),
      ),
    );
    await settle();
    await tester.pump();
    expect(find.text('Message 99'), findsOneWidget);
    expect(c.messages, hasLength(40));

    final list = find.byType(ListView);
    for (var i = 0; i < 40 && !c.loadingEarlier; i++) {
      await tester.drag(list, const Offset(0, 300));
      await tester.runAsync(() => tester.pump());
    }
    expect(c.loadingEarlier, isTrue);
    final reading = find.text('Message 62');
    final before = tester.getTopLeft(reading);
    await settle();
    await tester.pump();
    expect(c.messages, hasLength(80));
    expect(tester.getTopLeft(reading), before);
    c.dispose();
  });
}
