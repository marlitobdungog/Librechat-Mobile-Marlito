import 'package:material_ui/material_ui.dart';

import 'link_text.dart';

/// Text that shows only [collapsedLines] lines until tapped. Text that fits
/// is shown as-is, with no toggle. Used for long user bubbles, such as the
/// instructions a schedule or automation sends.
class CollapsibleText extends StatefulWidget {
  const CollapsibleText({
    super.key,
    required this.text,
    required this.style,
    this.collapsedLines = 3,
    this.onOpenLink,
  });

  final String text;
  final TextStyle style;
  final int collapsedLines;

  /// When set, web and mail addresses in the text become tappable links.
  final void Function(String href)? onOpenLink;

  @override
  State<CollapsibleText> createState() => _CollapsibleTextState();
}

class _CollapsibleTextState extends State<CollapsibleText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: widget.collapsedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();

        Widget body({int? maxLines, TextOverflow? overflow}) {
          final open = widget.onOpenLink;
          if (open == null) {
            return Text(
              widget.text,
              style: widget.style,
              maxLines: maxLines,
              overflow: overflow,
            );
          }
          return LinkText(
            text: widget.text,
            style: widget.style,
            onOpen: open,
            maxLines: maxLines,
            overflow: overflow,
          );
        }

        if (!overflows) return body();

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _expanded = !_expanded),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              body(
                maxLines: _expanded ? null : widget.collapsedLines,
                overflow: _expanded ? TextOverflow.clip : TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Semantics(
                button: true,
                child: Text(
                  _expanded ? 'Show less' : 'Show more',
                  style: widget.style.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
