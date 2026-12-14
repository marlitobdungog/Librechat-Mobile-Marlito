// Runs only against a disposable LibreChat instance set up for approvals:
//   - librechat.yaml: endpoints.agents.toolApproval {enabled: true,
//     ask: ['calculator']} and the ask_user_question capability
//   - an agent with tools [calculator, ask_user_question] on a mock model
//     that calls `calculator` when the message says "calc" and
//     `ask_user_question` (two batched questions) when it says "ask".
//   LIBRECHAT_URL=... LIBRECHAT_EMAIL=... LIBRECHAT_PASSWORD=... \
//   LIBRECHAT_AGENT_ID=agent_... flutter test test/live/live_approval_test.dart
@Tags(['live'])
library;

import 'dart:async';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/auth/auth_client.dart';
import 'package:librechat_mobile/src/auth/session_store.dart';
import 'package:librechat_mobile/src/chat/chat_api.dart';
import 'package:librechat_mobile/src/chat/chat_controller.dart';
import 'package:librechat_mobile/src/chat/models.dart';

void main() {
  final env = Platform.environment;
  final url = env['LIBRECHAT_URL'];
  final email = env['LIBRECHAT_EMAIL'];
  final password = env['LIBRECHAT_PASSWORD'];
  final agentId = env['LIBRECHAT_AGENT_ID'];
  final skip =
      (url == null || email == null || password == null || agentId == null)
      ? 'Set LIBRECHAT_URL, LIBRECHAT_EMAIL, LIBRECHAT_PASSWORD, '
            'LIBRECHAT_AGENT_ID'
      : null;

  late AuthClient auth;
  late ChatApi api;

  setUpAll(() async {
    if (skip != null) return;
    auth = AuthClient(
      baseUrl: Uri.parse(url!),
      cookieJar: CookieJar(),
      sessionStore: MemorySessionStore(),
    );
    await auth.login(email!, password!);
    api = ChatApi(auth.api);
  });

  Future<void> until(bool Function() ok, String what) async {
    final end = DateTime.now().add(const Duration(seconds: 30));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('timed out waiting for $what');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  String lastText(ChatController c) =>
      c.messages.last.content.whereType<TextPart>().map((p) => p.text).join();

  test('approve a tool call and the reply finishes', () async {
    final c = ChatController(api: api, agentId: agentId!);
    final sent = c.send('calc 2+2');
    await until(() => c.pendingAction != null, 'approval');
    final p = c.pendingAction!;
    expect(p.isToolApproval, isTrue);
    expect(p.tools.single.name, 'calculator');
    expect(p.tools.single.arguments, contains('2+2'));
    await c.decideTools(approve: true);
    expect(c.error, isNull);
    await sent;
    expect(c.busy, isFalse);
    expect(c.error, isNull);
    expect(lastText(c), contains('Tool said: 4'));
    c.dispose();
  }, skip: skip);

  test('deny a tool call and the reply still finishes', () async {
    final c = ChatController(api: api, agentId: agentId!);
    final sent = c.send('calc 2+2');
    await until(() => c.pendingAction != null, 'approval');
    await c.decideTools(approve: false);
    await sent;
    expect(c.busy, isFalse);
    expect(c.error, isNull);
    expect(lastText(c), isNot(contains('Tool said: 4')));
    final tool = c.messages.last.content.whereType<ToolCallPart>().single;
    expect(tool.status, isNot(ToolStatus.running));
    c.dispose();
  }, skip: skip);

  test('answer batched questions', () async {
    final c = ChatController(api: api, agentId: agentId!);
    final sent = c.send('ask me');
    await until(() => c.pendingAction != null, 'question');
    final p = c.pendingAction!;
    expect(p.isQuestion, isTrue);
    expect(p.batched, isTrue);
    expect(p.questions.map((q) => q.id), ['dates', 'checkout']);
    expect(p.questions.first.options.map((o) => o.label), ['Yes', 'No']);
    await c.answerQuestion(answers: {'dates': 'yes', 'checkout': 'no, 29th'});
    await sent;
    expect(c.error, isNull);
    expect(lastText(c), contains('29th'));
    c.dispose();
  }, skip: skip);

  test('reopening a paused chat shows the question again', () async {
    final first = ChatController(api: api, agentId: agentId!);
    unawaited(first.send('ask me'));
    await until(() => first.pendingAction != null, 'question');
    final id = first.conversationId!;
    first.dispose(); // like leaving the screen

    final c = ChatController(api: api, agentId: agentId, conversationId: id);
    await c.load();
    await until(() => c.pendingAction != null, 'question after reopen');
    expect(c.pendingAction!.questions, hasLength(2));
    await c.answerQuestion(answers: {'dates': 'yes', 'checkout': 'yes'});
    await until(() => !c.busy, 'reply to finish');
    expect(c.error, isNull);
    expect(lastText(c), contains('Tool said'));
    c.dispose();
  }, skip: skip);

  test('stop while paused ends the reply', () async {
    final c = ChatController(api: api, agentId: agentId!);
    final sent = c.send('calc 2+2');
    await until(() => c.pendingAction != null, 'approval');
    await c.stop();
    await sent.timeout(const Duration(seconds: 30));
    expect(c.busy, isFalse);
    expect(c.pendingAction, isNull);
    expect(await api.isActive(c.conversationId!), isFalse);
    c.dispose();
  }, skip: skip);
}
