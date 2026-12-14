import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_saver/file_saver.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the phone's "save as" dialog so the user picks where the file goes.
Future<void> saveBytes(
  BuildContext context, {
  required String name,
  required String ext,
  required String mime,
  required Uint8List bytes,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final path = await FileSaver.instance.saveAs(
      name: name,
      bytes: bytes,
      fileExtension: ext,
      mimeType: MimeType.custom,
      customMimeType: mime,
    );
    if (path != null) {
      messenger.showSnackBar(const SnackBar(content: Text('Saved')));
    }
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not save the file')),
    );
  }
}

/// Draws SVG markup to PNG bytes, [width] pixels wide.
Future<Uint8List> svgToPng(String svg, {double width = 1600}) async {
  final info = await vg.loadPicture(SvgStringLoader(svg), null);
  final scale = width / info.size.width;
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec)..scale(scale);
  canvas.drawPicture(info.picture);
  final img = await rec.endRecording().toImage(
    width.round(),
    (info.size.height * scale).round(),
  );
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  info.picture.dispose();
  return data!.buffer.asUint8List();
}

/// "The Next Step!" becomes "the-next-step".
String safeName(String title) {
  final s = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return s.isEmpty ? 'artifact' : s;
}
