import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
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

  test('every layer Bruno is drawn from is bundled', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final n in [
      'body',
      'head',
      'neck',
      'eyes_open',
      'eyes_happy',
      'mouth',
      'arm_left',
      'arm_right_upper',
      'arm_right_fore',
      'arm_right_cap',
    ]) {
      final data = await rootBundle.loadString('assets/bruno/layers/$n.svg');
      expect(data, contains('viewBox="0 0 300 380"'), reason: n);
    }
  });

  double eyes(WidgetTester tester, String which) =>
      tester.widget<Opacity>(find.byKey(ValueKey('bruno-eyes-$which'))).opacity;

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
    // Waving means the happy eyes are showing.
    expect(eyes(tester, 'happy'), 1);
    expect(eyes(tester, 'open'), 0);
  });

  testWidgets('other agents keep the plain header', (tester) async {
    await open(tester, 'Calc Helper');
    expect(find.byType(BrunoFloat), findsNothing);
    expect(find.byType(BrunoFigure), findsNothing);
  });

  double brunoHeight(WidgetTester tester) =>
      tester.getSize(find.byType(BrunoFigure)).height;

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
        // The thinking dots are circles; nothing else may paint a box.
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              (w.decoration as BoxDecoration).shape != BoxShape.circle,
        ),
      ),
      findsNothing,
    );
  });

  testWidgets('Bruno stays on a short screen, just smaller', (tester) async {
    await open(tester, 'Bruno', size: const Size(360, 520));
    expect(find.byType(BrunoFigure), findsOneWidget);
    expect(brunoHeight(tester), 56);
  });

  testWidgets('Bruno stays visible, smaller, when the keyboard is up', (
    tester,
  ) async {
    await open(tester, 'Bruno', keyboard: 300);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(BrunoFigure), findsOneWidget);
    expect(brunoHeight(tester), 56);
  });

  Future<void> pumpFloat(
    WidgetTester tester,
    BrunoPose pose, {
    bool reduceMotion = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Center(child: BrunoFloat(pose: pose)),
      ),
    ),
  );

  double dot(WidgetTester tester, int i) => tester
      .widget<Opacity>(
        find.ancestor(
          of: find.byKey(ValueKey('bruno-dot-$i')),
          matching: find.byType(Opacity),
        ),
      )
      .opacity;

  double dotsShown(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(find.byKey(const ValueKey('bruno-dots')))
      .opacity;

  testWidgets('thinking dots pulse in turn while thinking, hidden otherwise', (
    tester,
  ) async {
    await pumpFloat(tester, BrunoPose.idle);
    expect(dotsShown(tester), 0);
    await pumpFloat(tester, BrunoPose.thinking);
    await tester.pump(const Duration(milliseconds: 400));
    expect(dotsShown(tester), 1);
    final before = [for (var i = 0; i < 3; i++) dot(tester, i)];
    await tester.pump(const Duration(milliseconds: 300));
    final after = [for (var i = 0; i < 3; i++) dot(tester, i)];
    expect(after, isNot(before));
    expect(after[0], isNot(after[1]));
    await pumpFloat(tester, BrunoPose.idle);
    await tester.pump(const Duration(milliseconds: 400));
    expect(dotsShown(tester), 0);
  });

  testWidgets('reduced motion: thinking dots sit still', (tester) async {
    await pumpFloat(tester, BrunoPose.thinking, reduceMotion: true);
    await tester.pumpAndSettle();
    expect(dotsShown(tester), 1);
    expect(dot(tester, 0), dot(tester, 1));
  });

  Matrix4 eyeScale(WidgetTester tester) => tester
      .widget<Transform>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('bruno-eyes-open')),
              matching: find.byType(Transform),
            )
            .first,
      )
      .transform;

  testWidgets('Bruno blinks now and then', (tester) async {
    await pumpFloat(tester, BrunoPose.idle);
    expect(eyeScale(tester).storage[5], 1);
    await tester.pump(const Duration(milliseconds: 4080));
    expect(eyeScale(tester).storage[5], lessThan(0.5));
    await tester.pump(const Duration(milliseconds: 400));
    expect(eyeScale(tester).storage[5], 1);
  });

  testWidgets('poses glide: eyes change smoothly rather than jump', (
    tester,
  ) async {
    await pumpFloat(tester, BrunoPose.idle);
    expect(eyes(tester, 'happy'), 0);
    await pumpFloat(tester, BrunoPose.wave);
    await tester.pump(const Duration(milliseconds: 200));
    final mid = eyes(tester, 'happy');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(eyes(tester, 'happy'), 1);
  });

  testWidgets('Bruno nods (smiles) when a reply finishes', (tester) async {
    await pumpFloat(tester, BrunoPose.thinking);
    await tester.pump(const Duration(milliseconds: 600));
    expect(eyes(tester, 'happy'), 0);
    await pumpFloat(tester, BrunoPose.idle);
    await tester.pump(const Duration(milliseconds: 400));
    expect(eyes(tester, 'happy'), greaterThan(0.5));
    await tester.pump(const Duration(milliseconds: 900));
    expect(eyes(tester, 'happy'), closeTo(0, 0.001));
  });

  testWidgets('reduced motion: no blink, no nod, poses switch at once', (
    tester,
  ) async {
    await pumpFloat(tester, BrunoPose.thinking, reduceMotion: true);
    await pumpFloat(tester, BrunoPose.idle, reduceMotion: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(eyes(tester, 'happy'), 0);
    await tester.pump(const Duration(milliseconds: 4100));
    expect(eyeScale(tester).storage[5], 1);
    await pumpFloat(tester, BrunoPose.wave, reduceMotion: true);
    expect(eyes(tester, 'happy'), 1);
  });

  testWidgets('reduced motion: no floating loop is left running', (
    tester,
  ) async {
    await open(tester, 'Bruno', reduceMotion: true);
    // Would time out if a repeating animation were still scheduled.
    await tester.pumpAndSettle();
  });
}
