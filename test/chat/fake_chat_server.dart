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

  /// Answers a message read by its query, like a server that sends pages.
  List<Map<String, dynamic>> Function(Map<String, String> query)? messagePage;
  bool messagesFail = false;

  /// Replaces the default agent list when set.
  List<Map<String, dynamic>>? agents;
  final List<RequestOptions> requests = [];
  int streamFailuresLeft = 0;

  /// Answers `POST /api/agents/chat/resume`; null means 404.
  Object? Function(RequestOptions o)? onResume;
  int resumeStatus = 200;

  /// Number of upload requests to refuse before accepting.
  int uploadFailuresLeft = 0;
  int uploadCount = 0;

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
    if (p == '/api/files/images' || p == '/api/files') {
      final form = o.data as FormData;
      final file = form.files.single.value;
      final fields = Map.fromEntries(form.fields);
      if (uploadFailuresLeft > 0) {
        uploadFailuresLeft--;
        return _json({'message': 'File type is not supported'}, 400);
      }
      final name = Uri.decodeComponent(file.filename ?? 'file');
      final id = 'srv-${++uploadCount}';
      final isImage = p == '/api/files/images';
      return _json({
        'file_id': id,
        'temp_file_id': fields['file_id'],
        'filename': name,
        'type': file.contentType?.mimeType ?? 'application/octet-stream',
        'bytes': file.length,
        'filepath': '${isImage ? '/images' : '/uploads'}/user/${id}__$name',
        if (isImage) 'width': int.parse(fields['width']!),
        if (isImage) 'height': int.parse(fields['height']!),
        'llmDeliveryPath': isImage ? 'provider' : 'text',
      });
    }
    if (p.startsWith('/images/')) {
      return ResponseBody.fromBytes(
        base64Decode(_tinyPng),
        200,
        headers: {
          Headers.contentTypeHeader: ['image/png'],
        },
      );
    }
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
    if (p == '/api/agents/chat/resume') {
      final body = onResume?.call(o);
      if (body == null) return _json({'error': 'No paused generation'}, 404);
      return _json(body, resumeStatus);
    }
    if (p.startsWith('/api/agents/chat/status/')) {
      return _json({'active': active});
    }
    if (p == '/api/agents/chat/abort') return _json({'success': true});
    if (p.startsWith('/api/messages/')) {
      if (messagesFail) return _json({'message': 'Server error'}, 500);
      return _json(messagePage?.call(o.uri.queryParameters) ?? messages);
    }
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

/// A 1x1 PNG.
const _tinyPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==';
