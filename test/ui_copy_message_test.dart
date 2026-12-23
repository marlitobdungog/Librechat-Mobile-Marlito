import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/ui/chat_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('copyMessage puts the text on the clipboard and confirms', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => GestureDetector(
              onLongPress: () => copyMessage(context, 'hello https://x.io'),
              child: const Text('bubble'),
            ),
          ),
        ),
      ),
    );
    await tester.longPress(find.text('bubble'));
    await tester.pump();
    expect(copied, 'hello https://x.io');
    expect(find.text('Message copied'), findsOneWidget);
  });
}
