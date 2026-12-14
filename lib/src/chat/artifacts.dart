/// Splits a reply into plain markdown and LibreChat "artifact" blocks:
///
///     :::artifact{identifier="x" type="image/svg+xml" title="T"}
///     ```svg
///     ...code...
///     ```
///     :::
sealed class ReplySegment {
  const ReplySegment();
}

class TextSegment extends ReplySegment {
  const TextSegment(this.text);
  final String text;
}

class ArtifactSegment extends ReplySegment {
  const ArtifactSegment({
    required this.title,
    required this.type,
    required this.code,
    required this.complete,
  });
  final String title;
  final String type;
  final String code;

  /// False while the closing `:::` has not streamed in yet.
  final bool complete;

  bool get isSvg => type.contains('svg');
  bool get isHtml => type.contains('html');
  bool get canPreview => isSvg || isHtml;

  String get kind {
    if (isSvg) return 'SVG image';
    if (isHtml) return 'Web page';
    if (type.contains('mermaid')) return 'Diagram';
    if (type.contains('react')) return 'React component';
    if (type.contains('markdown')) return 'Document';
    return 'Code';
  }
}

final _open = RegExp(r'^[ \t]*:::artifact\{([^}\n]*)\}[ \t]*$');
final _attr = RegExp(r'(\w+)="([^"]*)"');

/// [finished] is true once the reply is no longer streaming: an artifact
/// without a closing `:::` is then treated as complete, as the web does.
List<ReplySegment> splitArtifacts(String text, {bool finished = false}) {
  if (!text.contains(':::artifact')) return [TextSegment(text)];
  final lines = text.split('\n');
  final out = <ReplySegment>[];
  final buf = <String>[];
  void flush() {
    final t = buf.join('\n');
    if (t.trim().isNotEmpty) out.add(TextSegment(t));
    buf.clear();
  }

  var i = 0;
  while (i < lines.length) {
    final m = _open.firstMatch(lines[i]);
    if (m == null) {
      buf.add(lines[i++]);
      continue;
    }
    flush();
    final attrs = {
      for (final a in _attr.allMatches(m.group(1)!)) a.group(1)!: a.group(2)!,
    };
    i++;
    final code = <String>[];
    var inFence = false;
    var complete = false;
    while (i < lines.length) {
      final l = lines[i++];
      final t = l.trim();
      if (!inFence && t.startsWith('```')) {
        inFence = true;
        continue;
      }
      if (inFence && t == '```') {
        inFence = false;
        continue;
      }
      if (!inFence && t == ':::') {
        complete = true;
        break;
      }
      if (t.endsWith(':::') && !t.contains('<')) {
        // closing marker glued to the end of a line, e.g. "```:::"
        final before = t.substring(0, t.length - 3).trim();
        if (before.isEmpty || before == '```') {
          complete = true;
          break;
        }
      }
      code.add(l);
    }
    out.add(
      ArtifactSegment(
        title: attrs['title'] ?? 'Artifact',
        type: attrs['type'] ?? '',
        code: code.join('\n').trim(),
        complete: complete || finished,
      ),
    );
  }
  flush();
  return out;
}
