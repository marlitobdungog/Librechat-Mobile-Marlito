import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/chat/models.dart';
import 'package:librechat_mobile/src/chat/reply_builder.dart';
import 'package:librechat_mobile/src/chat/sse.dart';

Future<List<SseEvent>> _fixture() async {
  final bytes = File('test/fixtures/stream_tool_call.sse').readAsBytesSync();
  // Odd chunking to make sure frames split across reads still parse.
  final chunks = [
    for (var i = 0; i < bytes.length; i += 13)
      bytes.sublist(i, (i + 13).clamp(0, bytes.length)),
  ];
  return parseSse(Stream.fromIterable(chunks)).toList();
}

void main() {
  test('SSE parser reads every frame of a real stream', () async {
    final events = await _fixture();
    expect(events, hasLength(26));
    expect(events.every((e) => e.event == 'message'), isTrue);
  });

  test('SSE parser handles comments, multi-line data and named events', () async {
    const raw =
        ': keepalive\n\nevent: error\ndata: line1\ndata: line2\n\ndata: x\n\n';
    final events = await parseSse(Stream.value(raw.codeUnits)).toList();
    expect(events.map((e) => (e.event, e.data)), [
      ('error', 'line1\nline2'),
      ('message', 'x'),
    ]);
  });

  test(
    'builds tool step and text while streaming, then takes the final',
    () async {
      final events = await _fixture();
      final b = ReplyBuilder();
      final finalAt = events.indexWhere((e) => e.data.contains('"final":true'));
      for (final e in events.take(finalAt)) {
        b.apply(e.event, e.data);
      }
      // Before the final frame: built from deltas.
      expect(b.isDone, isFalse);
      expect(b.userMessage?.text, 'please calc 2+2');
      final tool = b.parts.whereType<ToolCallPart>().single;
      expect(tool.name, 'calculator');
      expect(tool.args, '{"input":"2+2"}');
      expect(tool.output, '4');
      expect(tool.status, ToolStatus.done);
      expect(
        b.parts.whereType<TextPart>().map((p) => p.text).join(),
        'The calculator says 4.',
      );

      b.apply(events[finalAt].event, events[finalAt].data);
      expect(b.isDone, isTrue);
      expect(b.finalMessage!.text, isEmpty, reason: 'server leaves text empty');
      expect(b.finalMessage!.displayText, 'The calculator says 4.');
      expect(b.finalMessage!.content.first, isA<ToolCallPart>());
    },
  );

  test('ignores unknown events and bad JSON', () {
    final b = ReplyBuilder();
    expect(
      b.apply('message', '{"event":"on_brand_new_thing","data":{}}'),
      isFalse,
    );
    expect(b.apply('message', 'not json'), isFalse);
    expect(b.isDone, isFalse);
  });

  test('named error event ends the reply with its message', () {
    final b = ReplyBuilder()..apply('error', '{"message":"Illegal request"}');
    expect(b.error, 'Illegal request');
    expect(b.isDone, isTrue);
  });

  test('sync snapshot replaces content and later deltas still land', () {
    final b = ReplyBuilder()
      ..apply('message', '''{"sync":true,"resumeState":{
        "aggregatedContent":[{"type":"text","text":"Hello"}],
        "runSteps":[{"id":"step_a","index":0}]}}''')
      ..apply(
        'message',
        '{"event":"on_message_delta","data":{"id":"step_a","delta":{"content":[{"type":"text","text":" world"}]}}}',
      );
    expect((b.parts.single as TextPart).text, 'Hello world');
  });

  group('pending actions', () {
    Future<ReplyBuilder> replay(String fixture) async {
      final b = ReplyBuilder();
      final events = await parseSse(
        Stream.value(File('test/fixtures/$fixture').readAsBytesSync()),
      ).toList();
      for (final e in events) {
        b.apply(e.event, e.data);
      }
      return b;
    }

    test('a tool approval from a real stream', () async {
      final b = await replay('stream_approval_paused.sse');
      final p = b.pending!;
      expect(b.isDone, isFalse);
      expect(p.isToolApproval, isTrue);
      expect(p.actionId, '3c443c7e-e55a-4ae1-85b2-651e323f8e5c');
      expect(p.resumeAgentId, 'agent_RxPucGMSyQe51KIWcxPNV');
      expect(p.expiresAt, isNotNull);
      final t = p.tools.single;
      expect(t.toolCallId, 'call_1');
      expect(t.name, 'calculator');
      expect(t.arguments, contains('"input": "2+2"'));
      expect(t.allowed, contains('reject'));
      expect(p.canAllowAlways, isFalse);
    });

    test('a batched question from a reattach snapshot', () async {
      final b = await replay('stream_question_sync.sse');
      final p = b.pending!;
      expect(p.isQuestion, isTrue);
      expect(p.batched, isTrue);
      expect(p.questions.map((q) => q.id), ['dates', 'checkout']);
      expect(p.questions.first.header, 'Dates');
      expect(p.questions.first.options.map((o) => o.value), ['yes', 'no']);
      expect(p.questions.last.options, isEmpty);
    });

    test('a single question, MCP tool names and allow-always', () {
      final b = ReplyBuilder()
        ..apply('message', '''{"event":"on_pending_action","data":{
          "actionId":"a1","streamId":"s",
          "payload":{"type":"ask_user_question","question":{
            "question":"Which day?","multiSelect":true,
            "options":[{"label":"Mon","value":"mon"}]}}}}''');
      expect(b.pending!.batched, isFalse);
      expect(b.pending!.questions.single.multiSelect, isTrue);

      b.apply(
        'message',
        '''{"event":"on_pending_action","data":{
        "actionId":"a2","streamId":"s",
        "payload":{"type":"tool_approval",
          "action_requests":[{"tool_call_id":"c1","name":"create_event_mcp_calendar",
            "arguments":"{\\"day\\":27}"}],
          "review_configs":[{"tool_call_id":"c1","action_name":"x",
            "allowed_decisions":["approve","reject"],"allow_always":true}]}}}''',
      );
      final t = b.pending!.tools.single;
      expect(t.displayName, 'create_event');
      expect(t.arguments, contains('"day": 27'));
      expect(b.pending!.canAllowAlways, isTrue);
    });

    test('an unknown pause shape still flags the reply', () {
      final b = ReplyBuilder()
        ..apply('message', '{"event":"on_pending_action","data":{}}');
      expect(b.needsApproval, isTrue);
      expect(b.pending, isNull);
    });

    test('a snapshot without a pause clears one answered elsewhere', () async {
      final b = await replay('stream_question_sync.sse');
      expect(b.pending, isNotNull);
      b.apply(
        'message',
        '{"sync":true,"resumeState":{"aggregatedContent":[]}}',
      );
      expect(b.pending, isNull);
      expect(b.needsApproval, isFalse);
    });
  });

  group('linearize', () {
    ChatMessage m(String id, String? parent, int minute, {bool user = false}) =>
        ChatMessage(
          id: id,
          parentId: parent,
          isUser: user,
          createdAt: DateTime.utc(2026, 1, 1, 0, minute),
        );

    test('follows the newest branch', () {
      final all = [
        m('u1', noParentId, 0, user: true),
        m('a1', 'u1', 1),
        m('a1b', 'u1', 5), // regenerated reply: newer branch
        m('u2', 'a1', 2, user: true),
        m('a2', 'u2', 3),
      ];
      expect(linearize(all).map((x) => x.id), ['u1', 'a1b']);
    });

    test('plain thread in order', () {
      final all = [m('a1', 'u1', 1), m('u1', noParentId, 0, user: true)];
      expect(linearize(all).map((x) => x.id), ['u1', 'a1']);
    });
  });

  group('isInternal', () {
    ChatMessage msg(bool user, String text) =>
        ChatMessage(id: 'm', parentId: null, isUser: user, text: text);

    test('hides the detached subagent note, only on user messages', () {
      const note =
          'A detached subagent task has completed. Continue the parent task using its durable result below. {"status":"completed"}';
      expect(msg(true, note).isInternal, isTrue);
      expect(msg(false, note).isInternal, isFalse);
      expect(msg(true, 'whats the latest news').isInternal, isFalse);
      expect(
        msg(
          true,
          'Please explain: A detached subagent task has completed.',
        ).isInternal,
        isFalse,
      );
    });

    group('scheduled trigger (same rule as web)', () {
      const prefix =
          'Perform this one-time scheduled check. Do not use scheduling tools.\n\n';
      Map<String, dynamic> json({
        bool user = true,
        bool submitted = false,
        String text = '${prefix}Check the build',
        String type = 'schedule.occurrence',
        String kind = 'schedule',
        bool withTrigger = true,
      }) => {
        'messageId': 'm1',
        'parentMessageId': null,
        'isCreatedByUser': user,
        'isUserSubmitted': submitted,
        'text': text,
        if (withTrigger)
          'trigger': {
            'event': {'type': type, 'occurredAt': '2026-12-15T23:00:00Z'},
            'subject': {'kind': kind, 'id': 'x'},
          },
      };

      test('hides schedule.occurrence with the instruction prefix', () {
        final m = ChatMessage.fromJson(json());
        expect(m.fromSchedule, isTrue);
        expect(m.isInternal, isTrue);
      });

      test('hides bruno.schedule.due with a key subject, any text', () {
        final m = ChatMessage.fromJson(
          json(type: 'bruno.schedule.due', kind: 'key', text: 'Reminder'),
        );
        expect(m.isInternal, isTrue);
      });

      test('keeps messages you typed, even with the same text', () {
        expect(ChatMessage.fromJson(json(submitted: true)).isInternal, isFalse);
        expect(
          ChatMessage.fromJson(json(withTrigger: false)).isInternal,
          isFalse,
        );
      });

      test(
        'keeps schedule triggers without the prefix, agent replies, events',
        () {
          expect(ChatMessage.fromJson(json(text: 'hello')).isInternal, isFalse);
          expect(ChatMessage.fromJson(json(user: false)).isInternal, isFalse);
          expect(
            ChatMessage.fromJson(
              json(type: 'github.check_suite.completed', kind: 'subscription'),
            ).isInternal,
            isFalse,
          );
          // bruno.schedule.due needs the key subject.
          expect(
            ChatMessage.fromJson(
              json(type: 'bruno.schedule.due', kind: 'schedule'),
            ).isInternal,
            isFalse,
          );
        },
      );
    });
  });

  group('ToolCallPart.isInternal', () {
    bool hidden(String n) => ToolCallPart(id: 'x', name: n).isInternal;

    test('hides background subagent plumbing, keeps real tools', () {
      expect(hidden('subagent'), isTrue);
      expect(hidden('check_background_task'), isTrue);
      expect(hidden('calculator'), isFalse);
      expect(hidden('web_search'), isFalse);
    });
  });

  group('Agent.subagentIds', () {
    test('reads enabled agent_ids and graph teams, ignores disabled', () {
      final a = Agent.fromJson({
        'id': 'a',
        'name': 'A',
        'subagents': {
          'enabled': true,
          'agent_ids': ['b'],
          'graphs': [
            {
              'agent_ids': ['c', 'd'],
            },
          ],
        },
      });
      expect(a.subagentIds, unorderedEquals(['b', 'c', 'd']));

      final off = Agent.fromJson({
        'id': 'a',
        'name': 'A',
        'subagents': {
          'enabled': false,
          'agent_ids': ['b'],
        },
      });
      expect(off.subagentIds, isEmpty);
      expect(Agent.fromJson({'id': 'a', 'name': 'A'}).subagentIds, isEmpty);
    });
  });
}
