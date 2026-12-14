/// LibreChat marks web-search sources inside the reply text with invisible
/// private-use characters (U+E200 to U+E206) followed by ids such as
/// `turn0search0`. The web app turns them into source badges; here they would
/// show up as raw ids, so they are removed. (The markers can also arrive as
/// the literal text `\ue202`, so both forms are handled.)
///
///  - `\ue200 ... \ue201`  a group of sources: removed.
///  - `\ue202turn0search0` one source: removed.
///  - `\ue203 text \ue204` highlighted text: kept, markers removed.
String stripCitations(String text, {bool streaming = false}) {
  final hasMarkers = RegExp(
    r'[\ue200-\ue206]|\\ue20[0-6]|\bturn\d+(?:search|image|news|video|ref|file)\d+',
  ).hasMatch(text);
  if (!hasMarkers) return text;
  var t = text;
  // A group that has not finished streaming yet: hide it until it closes.
  if (streaming) {
    final open = RegExp(r'(?:\\ue200|\ue200)(?:(?!\\ue201|\ue201)[\s\S])*$');
    t = t.replaceFirst(open, '');
    t = t.replaceFirst(RegExp(r'(?:\\ue20\w?|\\ue2|\\u|\\)$'), '');
  }
  t = t.replaceAll(RegExp(r'(?:\\ue200|\ue200)[\s\S]*?(?:\\ue201|\ue201)'), '');
  t = t.replaceAll(
    RegExp(
      r'[ \t]*(?:\\ue202|\ue202)turn\d+(?:search|image|news|video|ref|file)\d+',
    ),
    '',
  );
  if (streaming) {
    t = t.replaceFirst(RegExp(r'(?:\\ue202|\ue202)t?u?r?n?\d*\w*$'), '');
  }
  t = t.replaceAllMapped(
    RegExp(r'(?:\\ue203|\ue203)([\s\S]*?)(?:\\ue204|\ue204)'),
    (m) => m.group(1)!,
  );
  // Ids left without their invisible markers, e.g. "turn0search0, turn0search1".
  const ref = r'turn\d+(?:search|image|news|video|ref|file)\d+';
  t = t.replaceAll(RegExp('[ \\t]*\\b$ref(?:[ \\t]*,?[ \\t]*$ref)*'), '');
  return t.replaceAll(RegExp(r'\\ue20[0-6]|[\ue200-\ue206]'), '');
}
