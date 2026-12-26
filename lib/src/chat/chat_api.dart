import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'models.dart';
import 'sse.dart';

class ChatApiException implements Exception {
  const ChatApiException(this.message, {this.statusCode, this.code});
  final String message;
  final int? statusCode;
  final String? code;
  @override
  String toString() => 'ChatApiException($statusCode, $code): $message';
}

class StartResult {
  const StartResult({
    required this.streamId,
    required this.conversationId,
    required this.status,
    this.responseMessageId,
    this.generationCreatedAt,
  });
  final String streamId;
  final String conversationId;
  final String status;
  final String? responseMessageId;
  final int? generationCreatedAt;
}

/// LibreChat web API calls for chats and agents. Uses [AuthClient.api], so
/// bearer auth, token refresh and the browser User-Agent are handled.
class ChatApi {
  ChatApi(this._dio);
  final Dio _dio;

  Future<ConversationPage> listConversations({
    String? cursor,
    int limit = 25,
  }) async {
    final res = await _get('/api/convos', {
      'limit': limit,
      'isArchived': false,
      'cursor': ?cursor,
    });
    final list = (res['conversations'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => Conversation.fromJson(m.cast()))
        .where((c) => c.id.isNotEmpty)
        .toList();
    return ConversationPage(list, res['nextCursor'] as String?);
  }

  Future<Conversation> getConversation(String id) async =>
      Conversation.fromJson(await _get('/api/convos/$id'));

  /// All agents the user can use (follows `has_more` pages, max 5).
  Future<List<Agent>> listAgents() async {
    final out = <Agent>[];
    String? after;
    for (var page = 0; page < 5; page++) {
      final res = await _get('/api/agents', {
        'requiredPermission': 1,
        'limit': 100,
        'cursor': ?after,
      });
      out.addAll(
        (res['data'] as List? ?? const []).whereType<Map>().map(
          (m) => Agent.fromJson(m.cast()),
        ),
      );
      if (res['has_more'] != true || res['after'] == null) break;
      after = res['after'].toString();
    }
    return out;
  }

  /// Reads a chat's messages. A server with main threads on answers with the
  /// newest page and marks its first message [ChatMessage.hasEarlier]; any
  /// other server sends the whole chat. [from] keeps the messages already on
  /// screen in a reload; [before] reads only what comes before that message.
  Future<List<ChatMessage>> getMessages(
    String conversationId, {
    String? from,
    String? before,
  }) async {
    final res = await _request(
      () => _dio.get<dynamic>(
        '/api/messages/$conversationId',
        queryParameters: {'window': '1', 'from': ?from, 'before': ?before},
      ),
    );
    if (res is! List) return const [];
    return res
        .whereType<Map>()
        .map((m) => ChatMessage.fromJson(m.cast()))
        .toList();
  }

  /// Starts a turn. For a new chat leave [conversationId] and
  /// [parentMessageId] null; for a follow-up pass the last reply's id.
  Future<StartResult> start({
    required String agentId,
    required String text,
    String? conversationId,
    String? parentMessageId,
    List<FileRef> files = const [],
  }) async {
    final res = await _request(
      () => _dio.post<dynamic>(
        '/api/agents/chat/agents',
        data: {
          'text': text,
          'endpoint': 'agents',
          'agent_id': agentId,
          'conversationId': ?conversationId,
          'parentMessageId': parentMessageId ?? noParentId,
          'isContinued': false,
          'isTemporary': false,
          if (files.isNotEmpty) 'files': [for (final f in files) f.toJson()],
        },
      ),
    );
    if (res is! Map || res['streamId'] == null) {
      throw const ChatApiException('The server did not start the reply.');
    }
    return StartResult(
      streamId: res['streamId'].toString(),
      conversationId: (res['conversationId'] ?? res['streamId']).toString(),
      status: (res['status'] ?? 'started').toString(),
      responseMessageId: res['responseMessageId'] as String?,
      generationCreatedAt: (res['generationCreatedAt'] as num?)?.toInt(),
    );
  }

  /// Uploads one file the way the web app does. Images (a known pixel size)
  /// go to `/api/files/images`, everything else to `/api/files`. The server
  /// answers with its own `file_id`; [FileRef] carries that one.
  Future<FileRef> uploadFile({
    required String path,
    required String name,
    required String mimeType,
    required String fileId,
    required String agentId,
    String? conversationId,
    int? width,
    int? height,
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final isImage = width != null && height != null;
    try {
      final res = await _dio.post<dynamic>(
        isImage ? '/api/files/images' : '/api/files',
        data: FormData.fromMap({
          'endpoint': 'agents',
          'endpointType': '',
          'file': await MultipartFile.fromFile(
            path,
            // The web app sends the name URI-encoded; the server decodes it.
            filename: Uri.encodeComponent(name),
            contentType: DioMediaType.parse(mimeType),
          ),
          'file_id': fileId,
          'conversationId': ?conversationId,
          if (isImage) 'width': width.toString(),
          if (isImage) 'height': height.toString(),
          'message_file': 'true',
          'agent_id': agentId,
        }),
        cancelToken: cancelToken,
        onSendProgress: (sent, total) {
          if (total > 0) onProgress?.call(sent / total);
        },
      );
      final data = res.data;
      if (data is! Map || (data['file_id'] ?? '').toString().isEmpty) {
        throw const ChatApiException('The server did not accept the file.');
      }
      return FileRef.fromJson(data.cast<String, dynamic>());
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  /// Downloads a file the server stores for this user (e.g. an image
  /// `filepath`). These routes need the bearer token, so they can't be read
  /// with a plain image URL.
  Future<Uint8List> fetchBytes(String path) async {
    try {
      // An absolute URL on another host (an avatar on S3 or a CDN) must not
      // receive our bearer token, so it goes through a plain client.
      final uri = Uri.tryParse(path);
      final foreign =
          uri != null &&
          uri.hasScheme &&
          uri.host != Uri.parse(_dio.options.baseUrl).host;
      final res = await (foreign ? Dio() : _dio).get<List<int>>(
        path,
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(res.data ?? const []);
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  /// Streams a running turn. [resume] replays what was missed: the first
  /// frame is then a `sync` snapshot.
  Stream<SseEvent> stream(String streamId, {bool resume = false}) async* {
    final Response<ResponseBody> res;
    try {
      res = await _dio.get<ResponseBody>(
        '/api/agents/chat/stream/$streamId',
        queryParameters: {if (resume) 'resume': true},
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Accept': 'text/event-stream'},
          // Server sends keepalive comments; allow long tool runs.
          receiveTimeout: const Duration(minutes: 5),
        ),
      );
    } on DioException catch (e) {
      throw _wrap(e);
    }
    yield* parseSse(res.data!.stream);
  }

  Future<void> abort({
    required String conversationId,
    required String streamId,
    int? generationCreatedAt,
  }) async {
    await _request(
      () => _dio.post<dynamic>(
        '/api/agents/chat/abort',
        data: {
          'conversationId': conversationId,
          'streamId': streamId,
          'generationCreatedAt': ?generationCreatedAt,
        },
      ),
    );
  }

  /// Answers a paused reply, the way the web app does
  /// (`POST /api/agents/chat/resume`). Send either tool [decisions] or a
  /// question [answer] / batched [answers]. The rest of the reply then
  /// streams on the same stream id. The server checks that the agent and
  /// endpoint match the paused run, so they must be the original ones.
  Future<StartResult> resume({
    required String conversationId,
    required String actionId,
    required String agentId,
    int? generationCreatedAt,
    List<Map<String, dynamic>>? decisions,
    String? answer,
    Map<String, String>? answers,
  }) async {
    final res = await _request(
      () => _dio.post<dynamic>(
        '/api/agents/chat/resume',
        data: {
          'conversationId': conversationId,
          'endpoint': 'agents',
          'agent_id': agentId,
          'actionId': actionId,
          'generationCreatedAt': ?generationCreatedAt,
          'isTemporary': false,
          'decisions': ?decisions,
          'answer': ?answer,
          'answers': ?answers,
        },
      ),
    );
    final m = res is Map ? res : const {};
    return StartResult(
      streamId: (m['streamId'] ?? conversationId).toString(),
      conversationId: (m['conversationId'] ?? conversationId).toString(),
      status: (m['status'] ?? 'resuming').toString(),
      generationCreatedAt: generationCreatedAt,
    );
  }

  /// Whether a reply is still being generated for [conversationId].
  Future<bool> isActive(String conversationId) async {
    final res = await _get('/api/agents/chat/status/$conversationId');
    return res['active'] == true;
  }

  Future<Map<String, dynamic>> _get(
    String path, [
    Map<String, dynamic>? query,
  ]) async {
    final res = await _request(
      () => _dio.get<dynamic>(path, queryParameters: query),
    );
    if (res is Map) return res.cast<String, dynamic>();
    throw ChatApiException('Unexpected response from $path');
  }

  Future<Object?> _request(Future<Response<dynamic>> Function() call) async {
    try {
      final res = await call();
      final data = res.data;
      // /api/agents/* answers a rejected User-Agent with HTTP 200 and an SSE
      // error body. Surface it instead of failing to parse.
      if (data is String && data.contains('Illegal request')) {
        throw const ChatApiException(
          'The server refused this app (Illegal request).',
        );
      }
      return data;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  static Exception _wrap(DioException e) {
    final inner = e.error;
    if (inner is Exception && inner is! DioException) return inner;
    final data = e.response?.data;
    final msg = data is Map && data['message'] is String
        ? data['message'] as String
        : data is Map && data['error'] is String
        ? data['error'] as String
        : (e.response == null
              ? 'Could not reach the server.'
              : 'Request failed (${e.response?.statusCode}).');
    return ChatApiException(
      msg,
      statusCode: e.response?.statusCode,
      code: data is Map ? data['code']?.toString() : null,
    );
  }
}
