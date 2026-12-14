import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/chat/chat_api.dart';
import 'package:librechat_mobile/src/ui/avatar.dart';
import 'package:material_ui/material_ui.dart';

import 'chat/fake_chat_server.dart';

void main() {
  late ChatApi api;
  setUp(() {
    api = ChatApi(
      Dio(BaseOptions(baseUrl: 'https://chat.example.com'))
        ..httpClientAdapter = FakeChatServer(),
    );
  });

  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('no picture shows initials', (tester) async {
    await tester.pumpWidget(host(AgentAvatar(name: 'Calc Helper', api: api)));
    expect(find.text('CH'), findsOneWidget);
  });

  testWidgets('a server picture is shown instead of initials', (tester) async {
    await tester.runAsync(
      () => tester.pumpWidget(
        host(
          AgentAvatar(
            name: 'Calc Helper',
            api: api,
            avatarUrl: '/images/u1/avatar.png',
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('CH'), findsNothing);
  });
}
