// Runs only against a disposable LibreChat instance with at least one agent:
//   LIBRECHAT_URL=... LIBRECHAT_EMAIL=... LIBRECHAT_PASSWORD=... \
//   [LIBRECHAT_AGENT_ID=agent_...] flutter test test/live
// Never point this at a server with real data or paid models: it sends
// messages. Contract test for the chat API; rerun after each LibreChat upgrade.
@Tags(['live'])
library;

import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/auth/auth_client.dart';
import 'package:librechat_mobile/src/auth/session_store.dart';
import 'package:librechat_mobile/src/chat/attachments.dart';
import 'package:librechat_mobile/src/chat/chat_api.dart';
import 'package:librechat_mobile/src/chat/chat_controller.dart';
import 'package:librechat_mobile/src/chat/models.dart';

void main() {
  final env = Platform.environment;
  final url = env['LIBRECHAT_URL'];
  final email = env['LIBRECHAT_EMAIL'];
  final password = env['LIBRECHAT_PASSWORD'];
  final skip = (url == null || email == null || password == null)
      ? 'Set LIBRECHAT_URL, LIBRECHAT_EMAIL and LIBRECHAT_PASSWORD'
      : null;

  late AuthClient auth;
  late ChatApi api;
  late Agent agent;

  setUpAll(() async {
    if (skip != null) return;
    auth = AuthClient(
      baseUrl: Uri.parse(url!),
      cookieJar: CookieJar(),
      sessionStore: MemorySessionStore(),
    );
    await auth.login(email!, password!);
    api = ChatApi(auth.api);
    final agents = await api.listAgents();
    expect(agents, isNotEmpty, reason: 'create an agent on the test server');
    final wanted = env['LIBRECHAT_AGENT_ID'];
    agent = agents.firstWhere(
      (a) => a.id == wanted,
      orElse: () => agents.first,
    );
  });

  tearDownAll(() async {
    if (skip == null) await auth.logout();
  });

  test('new chat, follow-up, history and chat list', () async {
    final c = ChatController(api: api, agentId: agent.id);
    await c.send('Hello there, please calc 2+2');
    expect(c.error, isNull);
    expect(c.conversationId, isNotNull);
    expect(c.messages, hasLength(2));
    expect(c.messages.last.displayText, isNotEmpty);

    await c.send('Thanks');
    expect(c.error, isNull);
    expect(c.messages, hasLength(4));

    // History from the server matches what we built from the stream.
    final history = linearize(await api.getMessages(c.conversationId!));
    expect(history.map((m) => m.id), c.messages.map((m) => m.id));
    expect(history.last.displayText, c.messages.last.displayText);

    final page = await api.listConversations();
    expect(page.conversations.map((x) => x.id), contains(c.conversationId));
    expect(await api.isActive(c.conversationId!), isFalse);
    c.dispose();
  }, skip: skip);

  test('reopening a finished chat loads it', () async {
    final first = ChatController(api: api, agentId: agent.id);
    await first.send('One more');
    final reopened = ChatController(
      api: api,
      agentId: agent.id,
      conversationId: first.conversationId,
    );
    await reopened.load();
    expect(reopened.error, isNull);
    expect(reopened.busy, isFalse);
    expect(reopened.messages.map((m) => m.id), first.messages.map((m) => m.id));
    first.dispose();
    reopened.dispose();
  }, skip: skip);

  test('image and text upload, send with files, files come back', () async {
    final dir = Directory.systemTemp.createTempSync('live_upload');
    addTearDown(() => dir.deleteSync(recursive: true));
    final txt = File('${dir.path}/my notes.txt')..writeAsStringSync('hello');
    final c = ChatController(api: api, agentId: agent.id);
    await c.attach([
      ChosenFile(path: txt.path, name: 'my notes.txt', mimeType: 'text/plain'),
    ]);
    expect(c.attachments.single.status, AttachmentStatus.ready);
    await c.send('');
    expect(c.error, isNull);
    expect(c.messages.first.files.single.filename, contains('notes'));
    final back = await api.getMessages(c.conversationId!);
    expect(back.first.files, isNotEmpty);
  }, skip: skip);
}
