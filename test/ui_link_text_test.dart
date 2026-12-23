import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/ui/link_text.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('splits web and mail addresses out of plain text', () {
    final p = splitLinks(
      'See https://example.com/a?b=1. Mail me@x.io or www.y.org!',
    );
    expect(
      p.map((e) => e.text).join(),
      'See https://example.com/a?b=1. Mail me@x.io or www.y.org!',
    );
    expect(p.where((e) => e.href != null).map((e) => e.href), [
      'https://example.com/a?b=1',
      'mailto:me@x.io',
      'https://www.y.org',
    ]);
  });

  test('text without addresses stays one plain piece', () {
    final p = splitLinks('no links here');
    expect(p.length, 1);
    expect(p.single.href, isNull);
  });

  testWidgets('tapping a link opens it', (tester) async {
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LinkText(
            text: 'go to https://example.com now',
            style: const TextStyle(fontSize: 16),
            onOpen: (h) => opened = h,
          ),
        ),
      ),
    );
    final box = tester.getTopLeft(find.byType(LinkText));
    await tester.tapAt(box + const Offset(110, 8));
    expect(opened, 'https://example.com');
  });
}
