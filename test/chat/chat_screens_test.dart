import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/auth/auth_models.dart';
import 'package:librechat_mobile/src/chat/chat_api.dart';
import 'package:librechat_mobile/src/chat/chat_controller.dart';
import 'package:librechat_mobile/src/ui/chat_screen.dart';
import 'package:librechat_mobile/src/ui/home.dart';
import 'package:material_ui/material_ui.dart';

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

  testWidgets('chat screen shows tool step and markdown reply', (tester) async {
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
    expect(find.text('calculator · done'), findsOneWidget);
    expect(find.textContaining('The calculator says 4.'), findsOneWidget);

    await tester.tap(find.text('calculator · done'));
    await tester.pump();
    expect(find.textContaining('→ 4'), findsOneWidget);
    c.dispose();
  });

  testWidgets('home lists agents; tapping one shows its chats and opens them', (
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

    // Tap an agent: its chats, not other agents'.
    await tester.tap(find.text('Calc Helper'));
    await tester.pumpAndSettle();
    expect(find.text('Math help'), findsOneWidget);
    expect(find.text('Trip Planner'), findsNothing);
    expect(find.text('New chat'), findsOneWidget);

    // Back, then an agent with no chats offers to start one.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trip Planner'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No chats with Trip Planner yet'),
      findsOneWidget,
    );
    await tester.tap(find.text('New chat'));
    await tester.pumpAndSettle();
    expect(find.text('Say hello to Trip Planner.'), findsOneWidget);
  });
}
