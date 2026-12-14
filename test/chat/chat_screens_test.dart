import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/auth/auth_models.dart';
import 'package:librechat_mobile/src/chat/attachments.dart';
import 'package:librechat_mobile/src/chat/chat_api.dart';
import 'package:librechat_mobile/src/chat/chat_controller.dart';
import 'package:librechat_mobile/src/chat/models.dart';
import 'package:librechat_mobile/src/ui/chat_screen.dart';
import 'package:librechat_mobile/src/ui/home.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fake_chat_server.dart';

void main() {
  late FakeChatServer server;
  late ChatApi api;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    server = FakeChatServer();
    api = ChatApi(
      Dio(BaseOptions(baseUrl: 'https://chat.example.com'))
        ..httpClientAdapter = server,
    );
  });

  testWidgets('chat screen hides tool calls and shows the markdown reply', (
    tester,
  ) async {
    final c = ChatController(api: api, agentId: 'agent_1');
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(controller: c, agentName: 'Calc Helper'),
      ),
    );
    await tester.enterText(find.byType(TextField), 'please calc 2+2');
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Send'));
      while (!c.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      while (c.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();

    expect(find.text('please calc 2+2'), findsWidgets);
    expect(find.textContaining('calculator'), findsOneWidget); // reply text
    expect(find.textContaining('· done'), findsNothing);
    expect(find.textContaining('The calculator says 4.'), findsOneWidget);
    c.dispose();
  });

  Future<void> sendAndWaitForPause(
    WidgetTester tester,
    ChatController c,
    String text,
  ) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Send'));
      while (c.pendingAction == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
  }

  testWidgets('tool approval: Approve and Deny replace the web banner', (
    tester,
  ) async {
    server.streamBody = File('test/fixtures/stream_approval_paused.sse')
        .readAsStringSync();
    final resumed = File('test/fixtures/stream_approval_resumed.sse')
        .readAsStringSync();
    Map? body;
    server.onResume = (o) {
      body = o.data as Map;
      server.streamBody = resumed;
      return {'streamId': 'conv-1', 'status': 'resuming'};
    };
    final c = ChatController(
      api: api,
      agentId: 'agent_1',
      reconnectDelays: const [Duration.zero],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(controller: c, agentName: 'Helper'),
      ),
    );
    await sendAndWaitForPause(tester, c, 'calc 2+2');

    expect(find.text('Helper wants to use a tool'), findsOneWidget);
    expect(find.textContaining('calculator · '), findsNothing);
    expect(find.text('Waiting for you…'), findsOneWidget);
    expect(find.text('Deny'), findsOneWidget);
    expect(find.textContaining('Open the chat on the web'), findsNothing);
    // Arguments are one tap away.
    await tester.tap(find.text('Details'));
    await tester.pump();
    expect(find.textContaining('"input": "2+2"'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('Approve'));
      while (c.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    expect((body!['decisions'] as List).single['decision'], 'approve');
    expect(find.text('Approve'), findsNothing);
    expect(find.textContaining('Tool said: 4'), findsOneWidget);
    c.dispose();
  });

  testWidgets('questions: tap an option, then type the next answer', (
    tester,
  ) async {
    server.streamBody = File('test/fixtures/stream_question_sync.sse')
        .readAsStringSync();
    Map? body;
    server.onResume = (o) {
      body = o.data as Map;
      return {'streamId': 'conv-1', 'status': 'resuming'};
    };
    final c = ChatController(
      api: api,
      agentId: 'agent_1',
      reconnectDelays: const [Duration.zero],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(controller: c, agentName: 'Helper'),
      ),
    );
    await sendAndWaitForPause(tester, c, 'ask me');

    expect(find.text('Dates · 1 of 2'), findsOneWidget);
    expect(find.text('Is this for December 27-28, 2026?'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, 'Yes'));
    await tester.pump();

    expect(find.text('Question · 2 of 2'), findsOneWidget);
    expect(find.text('Type your answer below.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'No, the 29th');
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Send'));
      while (body == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pump();
    expect(body!['answers'], {'dates': 'yes', 'checkout': 'No, the 29th'});
    c.dispose();
  });

  testWidgets('attach a file, send it, and see it in the bubble', (
    tester,
  ) async {
    final c = ChatController(api: api, agentId: 'agent_1');
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          controller: c,
          agentName: 'Calc Helper',
          pickFiles: (_) async => [
            ChosenFile(path: '/tmp/notes.txt', name: 'notes.txt'),
          ],
        ),
      ),
    );
    expect(find.byTooltip('Attach'), findsOneWidget);
    c.attachments.add(
      Attachment(
          id: 'a',
          name: 'notes.txt',
          mimeType: 'text/plain',
          path: '/tmp/notes.txt',
          size: 5,
        )
        ..status = AttachmentStatus.ready
        ..ref = const FileRef(
          fileId: 'srv-1',
          filename: 'notes.txt',
          type: 'text/plain',
          filepath: '/uploads/u/srv-1__notes.txt',
          bytes: 5,
        ),
    );
    c.notifyListeners();
    await tester.pump();
    expect(find.text('notes.txt'), findsOneWidget);
    c.dispose();
  });

  testWidgets('home lists agents; tapping one opens its latest chat', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Home(
            api: api,
            user: const LibreChatUser(id: 'u', email: 'me@example.com'),
            onSignOut: () async {},
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    // Agents with a chat come first, latest chat title shown under the name.
    expect(find.text('Agents'), findsOneWidget);
    expect(find.text('Calc Helper'), findsOneWidget);
    expect(find.text('Math help'), findsOneWidget);
    expect(find.text('Trip Planner'), findsOneWidget);
    expect(find.text('No chats yet'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Calc Helper')).dy,
      lessThan(tester.getTopLeft(find.text('Trip Planner')).dy),
    );

    // Search filters agents.
    await tester.enterText(find.byType(TextField), 'trip');
    await tester.pump();
    expect(find.text('Calc Helper'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    // Tap an agent: its latest chat opens straight away (not a list).
    server.messages = [
      {
        'messageId': 'm1',
        'parentMessageId': noParentId,
        'isCreatedByUser': true,
        'text': 'what is 2+2',
        'createdAt': '2026-12-13T10:00:00.000Z',
      },
    ];
    await tester.tap(find.text('Calc Helper'));
    await tester.pumpAndSettle();
    expect(find.text('what is 2+2'), findsWidgets);
    expect(find.byTooltip('New chat'), findsOneWidget);
    expect(find.byTooltip('History'), findsOneWidget);

    // New chat: blank. History: back to the older chat.
    await tester.tap(find.byTooltip('New chat'));
    await tester.pumpAndSettle();
    expect(find.text('Say hello to Calc Helper.'), findsOneWidget);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Trip Planner'), findsNothing);
    await tester.tap(find.text('Math help'));
    await tester.pumpAndSettle();
    expect(find.text('what is 2+2'), findsWidgets);

    // An agent with no chats opens a blank chat.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trip Planner'));
    await tester.pumpAndSettle();
    expect(find.text('Say hello to Trip Planner.'), findsOneWidget);

    // Its History is empty and offers a new chat.
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No chats with Trip Planner yet'),
      findsOneWidget,
    );
  });

  testWidgets('sub-agents are hidden; long-press hides and shows agents', (
    tester,
  ) async {
    server.agents = [
      {
        'id': 'main',
        'name': 'Bruno',
        'subagents': {
          'enabled': true,
          'agent_ids': ['helper'],
        },
      },
      {'id': 'helper', 'name': 'Researcher'},
      {'id': 'other', 'name': 'Casey'},
    ];
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Home(
            api: api,
            user: const LibreChatUser(id: 'u', email: 'me@example.com'),
            onSignOut: () async {},
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    // The agent Bruno delegates to is not listed.
    expect(find.text('Bruno'), findsOneWidget);
    expect(find.text('Casey'), findsOneWidget);
    expect(find.text('Researcher'), findsNothing);
    expect(find.text('Show hidden agents (1)'), findsOneWidget);

    // Show hidden: it appears, marked Hidden.
    await tester.tap(find.text('Show hidden agents (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Researcher'), findsOneWidget);
    expect(find.text('Hidden'), findsOneWidget);

    // Long-press it: Show in list makes it permanent.
    await tester.longPress(find.text('Researcher'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show in list'));
    await tester.pumpAndSettle();
    expect(find.text('Hidden'), findsNothing);
    expect(find.textContaining('Show hidden agents'), findsNothing);
    expect(find.text('Researcher'), findsOneWidget);

    // Long-press Casey: Hide from list removes it.
    await tester.longPress(find.text('Casey'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide from list'));
    await tester.pumpAndSettle();
    expect(find.text('Casey'), findsNothing);
    expect(find.text('Show hidden agents (1)'), findsOneWidget);
  });
}
