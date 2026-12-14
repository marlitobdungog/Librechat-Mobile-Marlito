import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/ui/save_file.dart';

void main() {
  test('safeName makes a tidy file name', () {
    expect(safeName('The Next Step!'), 'the-next-step');
    expect(safeName('???'), 'artifact');
  });
}
