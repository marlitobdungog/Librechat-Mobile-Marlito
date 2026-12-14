import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/chat/artifacts.dart';

void main() {
  const block =
      ':::artifact{identifier="p" type="image/svg+xml" title="The Next Step"}\n'
      '```svg\n<svg>\n  <title>x</title>\n</svg>\n```\n:::';

  test('plain text is one segment', () {
    expect(splitArtifacts('hello'), hasLength(1));
  });

  test('artifact between text is split out', () {
    final s = splitArtifacts('I chose this.\n\n$block\n\nEnjoy!');
    expect(s, hasLength(3));
    final a = s[1] as ArtifactSegment;
    expect(a.title, 'The Next Step');
    expect(a.isSvg, isTrue);
    expect(a.complete, isTrue);
    expect(a.code, '<svg>\n  <title>x</title>\n</svg>');
    expect((s[2] as TextSegment).text.trim(), 'Enjoy!');
  });

  test('unfinished artifact while streaming is incomplete', () {
    final s = splitArtifacts(
      ':::artifact{identifier="p" type="text/html" title="Page"}\n```html\n<p>hi',
    );
    final a = s.single as ArtifactSegment;
    expect(a.complete, isFalse);
    expect(a.isHtml, isTrue);
  });

  test('missing closing marker counts as complete once the reply finished', () {
    const t =
        ':::artifact{identifier="p" type="text/html" title="Page"}\n```html\n<p>hi</p>\n```';
    expect((splitArtifacts(t).single as ArtifactSegment).complete, isFalse);
    final done = splitArtifacts(t, finished: true).single as ArtifactSegment;
    expect(done.complete, isTrue);
    expect(done.code, '<p>hi</p>');
  });
}
