import 'dart:async';
import 'dart:convert';

/// One Server-Sent Event.
class SseEvent {
  const SseEvent({required this.event, required this.data});
  final String event; // "message" when unnamed
  final String data;
}

/// Parses a byte stream into SSE events (WHATWG rules: `event:`, multi-line
/// `data:`, `:` comments for keepalive, blank line dispatches).
Stream<SseEvent> parseSse(Stream<List<int>> bytes) async* {
  var event = '';
  final data = StringBuffer();
  var hasData = false;
  await for (final line
      in bytes
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    if (line.isEmpty) {
      if (hasData) {
        yield SseEvent(
          event: event.isEmpty ? 'message' : event,
          data: data.toString(),
        );
      }
      event = '';
      data.clear();
      hasData = false;
      continue;
    }
    if (line.startsWith(':')) continue;
    final i = line.indexOf(':');
    final field = i < 0 ? line : line.substring(0, i);
    var value = i < 0 ? '' : line.substring(i + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    switch (field) {
      case 'event':
        event = value;
      case 'data':
        if (hasData) data.write('\n');
        data.write(value);
        hasData = true;
    }
  }
  if (hasData) {
    yield SseEvent(
      event: event.isEmpty ? 'message' : event,
      data: data.toString(),
    );
  }
}
