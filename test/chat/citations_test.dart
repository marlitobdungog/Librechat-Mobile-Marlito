import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/chat/citations.dart';

void main() {
  test('plain text is untouched', () {
    expect(stripCitations('Nothing to see here.'), 'Nothing to see here.');
    expect(
      stripCitations('We turn left at turn 2.'),
      'We turn left at turn 2.',
    );
  });

  test('single and grouped sources are removed (real characters)', () {
    const t =
        'Rates rose.\ue202turn0search0 More news.\ue200cite\ue202turn0search1\ue202turn0search2\ue201 Done.';
    expect(stripCitations(t), 'Rates rose. More news. Done.');
  });

  test('literal backslash forms are removed too', () {
    const t =
        r'Rates rose.\ue202turn0search0 More.\ue200cite\ue202turn0search1\ue201';
    expect(stripCitations(t), 'Rates rose. More.');
  });

  test('highlighted text keeps its words', () {
    expect(
      stripCitations('See \ue203the key point\ue204\ue202turn0search0 here.'),
      'See the key point here.',
    );
  });

  test('a group still streaming is hidden until it closes', () {
    expect(
      stripCitations('Good news.\ue200cite\ue202turn0sea', streaming: true),
      'Good news.',
    );
    expect(
      stripCitations('Good news.\ue202turn0sea', streaming: true),
      'Good news.',
    );
  });

  test('ids that lost their invisible markers are removed too', () {
    expect(
      stripCitations(
        'Markets fell. turn0search0, turn0search1, turn0search2\nNext.',
      ),
      'Markets fell.\nNext.',
    );
  });
}
