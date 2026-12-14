import 'package:dio/dio.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/chat/chat_api.dart';
import 'package:librechat_mobile/src/chat/chat_controller.dart';
import 'package:librechat_mobile/src/ui/bruno_banner.dart';
import 'package:librechat_mobile/src/ui/chat_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'chat/fake_chat_server.dart';

void main() {
  late ChatApi api;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    api = ChatApi(
      Dio(BaseOptions(baseUrl: 'https://chat.example.com'))
        ..httpClientAdapter = FakeChatServer(),
    );
  });

  test('only the agent named Bruno gets the mascot', () {
    expect(isBruno('Bruno'), isTrue);
    expect(isBruno('  bruno '), isTrue);
    expect(isBruno('Calc Helper'), isFalse);
    expect(isBruno('Bruno 2'), isFalse);
  });

  test('pose: thinking while working, wave on empty chat, else idle', () {
    expect(brunoPose(working: true, emptyChat: true), BrunoPose.thinking);
    expect(brunoPose(working: false, emptyChat: true), BrunoPose.wave);
    expect(brunoPose(working: false, emptyChat: false), BrunoPose.idle);
  });

  test('every pose has a bundled asset', () {
    for (final p in BrunoPose.values) {
      expect(p.asset, startsWith('assets/bruno/'));
    }
  });

  Future<ChatController> open(
    WidgetTester tester,
    String name, {
    Size size = const Size(400, 800),
    bool reduceMotion = false,
    double keyboard = 0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ChatController(api: api, agentId: 'agent_1');
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            disableAnimations: reduceMotion,
            viewInsets: EdgeInsets.only(bottom: keyboard),
          ),
          child: ChatScreen(controller: c, agentName: name),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    return c;
  }

  testWidgets('Bruno chat shows the waving mascot on an empty chat', (
    tester,
  ) async {
    await open(tester, 'Bruno');
    expect(find.byType(BrunoFloat), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);
    final svg = tester.widget<SvgPicture>(find.byType(SvgPicture));
    expect((svg.bytesLoader as SvgAssetLoader).assetName, BrunoPose.wave.asset);
  });

  testWidgets('other agents keep the plain header', (tester) async {
    await open(tester, 'Calc Helper');
    expect(find.byType(BrunoFloat), findsNothing);
    expect(find.byType(SvgPicture), findsNothing);
  });

  double brunoHeight(WidgetTester tester) =>
      tester.getSize(find.byType(SvgPicture)).height;

  testWidgets('Bruno floats over the messages without taking layout space', (
    tester,
  ) async {
    await open(tester, 'Bruno');
    final stack = find.ancestor(
      of: find.byType(BrunoFloat),
      matching: find.byType(Stack),
    );
    expect(stack, findsWidgets);
    expect(
      find.descendant(
        of: find.byType(BrunoFloat),
        matching: find.byType(IgnorePointer),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: find.byType(BrunoFloat),
        matching: find.byType(DecoratedBox),
      ),
      findsNothing,
    );
  });

  testWidgets('Bruno stays on a short screen, just smaller', (tester) async {
    await open(tester, 'Bruno', size: const Size(360, 520));
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(brunoHeight(tester), 56);
  });

  testWidgets('Bruno stays visible, smaller, when the keyboard is up', (
    tester,
  ) async {
    await open(tester, 'Bruno', keyboard: 300);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(brunoHeight(tester), 56);
  });

  testWidgets('reduced motion: no floating loop is left running', (
    tester,
  ) async {
    await open(tester, 'Bruno', reduceMotion: true);
    // Would time out if a repeating animation were still scheduled.
    await tester.pumpAndSettle();
  });
}
