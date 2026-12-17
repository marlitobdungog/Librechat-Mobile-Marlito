import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/ui/collapsible_text.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(String text) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: SizedBox(
        width: 300,
        child: CollapsibleText(
          text: text,
          style: const TextStyle(fontSize: 16),
        ),
      ),
    ),
  ),
);

void main() {
  final long = List.generate(
    20,
    (i) => 'Check my Google Tasks item $i.',
  ).join('\n');

  testWidgets('short text is shown whole with no toggle', (tester) async {
    await tester.pumpWidget(_host('Hello there'));
    expect(find.text('Hello there'), findsOneWidget);
    expect(find.text('Show more'), findsNothing);
  });

  testWidgets('long text collapses to 3 lines and toggles on tap', (
    tester,
  ) async {
    await tester.pumpWidget(_host(long));
    expect(tester.widget<Text>(find.text(long)).maxLines, 3);
    expect(find.text('Show more'), findsOneWidget);

    await tester.tap(find.text('Show more'));
    await tester.pump();
    expect(tester.widget<Text>(find.text(long)).maxLines, isNull);
    expect(find.text('Show less'), findsOneWidget);

    await tester.tap(find.text(long));
    await tester.pump();
    expect(tester.widget<Text>(find.text(long)).maxLines, 3);
    expect(find.text('Show more'), findsOneWidget);
  });
}
