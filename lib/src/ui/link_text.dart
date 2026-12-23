import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Web addresses and e-mail addresses inside plain text.
final RegExp _linkPattern = RegExp(
  r'(?:https?://|www\.)[^\s<>]+|[\w.+-]+@[\w-]+(?:\.[\w-]+)+',
  caseSensitive: false,
);

/// One piece of text: a plain run, or a link with the address it opens.
class LinkPiece {
  const LinkPiece(this.text, {this.href});
  final String text;
  final String? href;
}

/// Splits [text] into plain runs and links. Trailing punctuation such as the
/// full stop in "see https://example.com." stays outside the link.
List<LinkPiece> splitLinks(String text) {
  final pieces = <LinkPiece>[];
  var last = 0;
  for (final m in _linkPattern.allMatches(text)) {
    var end = m.end;
    while (end > m.start && '.,;:!?)]}\'"'.contains(text[end - 1])) {
      end--;
    }
    if (end == m.start) continue;
    if (m.start > last) pieces.add(LinkPiece(text.substring(last, m.start)));
    final shown = text.substring(m.start, end);
    final href = shown.contains('@') && !shown.contains('/')
        ? 'mailto:$shown'
        : shown.toLowerCase().startsWith('www.')
        ? 'https://$shown'
        : shown;
    pieces.add(LinkPiece(shown, href: href));
    last = end;
  }
  if (last < text.length) pieces.add(LinkPiece(text.substring(last)));
  return pieces;
}

/// Plain text whose web and mail addresses are underlined and tappable.
class LinkText extends StatefulWidget {
  const LinkText({
    super.key,
    required this.text,
    required this.style,
    required this.onOpen,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
  final void Function(String href) onOpen;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  State<LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<LinkText> {
  final List<TapGestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final linkStyle = widget.style.copyWith(
      decoration: TextDecoration.underline,
      decorationColor: widget.style.color,
      fontWeight: FontWeight.w600,
    );
    return Text.rich(
      TextSpan(
        style: widget.style,
        children: [
          for (final p in splitLinks(widget.text))
            if (p.href == null)
              TextSpan(text: p.text)
            else
              TextSpan(
                text: p.text,
                style: linkStyle,
                recognizer: (TapGestureRecognizer()
                  ..onTap = () => widget.onOpen(p.href!)),
              ),
        ],
      ),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }
}
