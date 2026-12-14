import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Serves recorded LibreChat chat responses. The stream fixture was captured
/// from upstream bb78404 with a mock model calling the calculator tool.
class FakeChatServer implements HttpClientAdapter {
  FakeChatServer({String? streamFixture})
    : streamBody =
          streamFixture ??
          File('test/fixtures/stream_tool_call.sse').readAsStringSync();

  String streamBody;
  bool active = false;
  List<Map<String, dynamic>> messages = [];

  /// Replaces the default agent list when set.
  List<Map<String, dynamic>>? agents;
  final List<RequestOptions> requests = [];
  int streamFailuresLeft = 0;

  /// Splits the stream into small chunks to exercise the SSE parser.
  int chunkSize = 37;

  ResponseBody _json(Object body, [int status = 200]) =>
      ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(o);
    final p = o.path;
    if (p == '/api/agents/chat/agents') {
      return _json({
        'streamId': 'conv-1',
        'conversationId': 'conv-1',
        'generationCreatedAt': 1,
        'responseMessageId': 'resp-1',
        'status': 'started',
      });
    }
    if (p.startsWith('/api/agents/chat/stream/')) {
      if (streamFailuresLeft > 0) {
        streamFailuresLeft--;
        throw DioException.connectionError(
          requestOptions: o,
          reason: 'simulated drop',
        );
      }
      final bytes = utf8.encode(streamBody);
      final chunks = <Uint8List>[
        for (var i = 0; i < bytes.length; i += chunkSize)
          Uint8List.fromList(
            bytes.sublist(i, (i + chunkSize).clamp(0, bytes.length)),
          ),
      ];
      return ResponseBody(
        Stream.fromIterable(chunks),
        200,
        headers: {
          Headers.contentTypeHeader: ['text/event-stream'],
        },
      );
    }
    if (p.startsWith('/api/agents/chat/status/')) {
      return _json({'active': active});
    }
    if (p == '/api/agents/chat/abort') return _json({'success': true});
    if (p.startsWith('/api/messages/')) return _json(messages);
    if (p == '/api/convos') {
      return _json({
        'conversations': [
          {
            'conversationId': 'conv-1',
            'title': 'Math help',
            'agent_id': 'agent_1',
            'updatedAt': '2026-12-13T10:00:00.000Z',
          },
        ],
        'nextCursor': null,
      });
    }
    if (p == '/api/agents') {
      return _json({
        'object': 'list',
        'data':
            agents ??
            [
              {
                'id': 'agent_1',
                'name': 'Calc Helper',
                'description': 'Does math.',
                'tools': ['calculator'],
              },
              {'id': 'agent_2', 'name': 'Trip Planner', 'tools': <String>[]},
            ],
        'has_more': false,
      });
    }
    return _json({'message': 'not found'}, 404);
  }

  @override
  void close({bool force = false}) {}
}
