import 'dart:math';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:mime/mime.dart';

import 'models.dart';

/// A file chosen on the phone, before it is uploaded.
class ChosenFile {
  const ChosenFile({required this.path, required this.name, this.mimeType});
  final String path;
  final String name;
  final String? mimeType;
}

enum AttachmentStatus { uploading, ready, failed }

/// A file in the composer: being uploaded, uploaded, or failed.
class Attachment {
  Attachment({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.path,
    this.size,
    this.width,
    this.height,
  });

  /// Local id, also sent as `file_id` (the server answers with its own).
  final String id;
  final String name;
  final String mimeType;
  final String path;
  int? size;
  int? width;
  int? height;

  AttachmentStatus status = AttachmentStatus.uploading;
  double progress = 0;
  String? error;
  FileRef? ref;
  CancelToken? cancel;

  bool get isImage => mimeType.startsWith('image/');
}

/// Reads an image's pixel size; null if it can't be decoded. The web app
/// sends the size, and the server uses it to route the file as an image.
typedef ImageSizer = Future<(int, int)?> Function(String path);

typedef ImageBytesReader = Future<Uint8List> Function(String path);

Future<(int, int)?> decodeImageSize(
  String path,
  ImageBytesReader readBytes,
) async {
  try {
    final image = await _decode(await readBytes(path));
    final size = (image.width, image.height);
    image.dispose();
    return size;
  } on Exception {
    return null;
  }
}

Future<ui.Image> _decode(Uint8List bytes) {
  final codec = ui.instantiateImageCodec(bytes);
  return codec.then((c) => c.getNextFrame()).then((f) => f.image);
}

String mimeTypeFor(ChosenFile f) =>
    f.mimeType ??
    lookupMimeType(f.name) ??
    lookupMimeType(f.path) ??
    'application/octet-stream';

/// A random v4 UUID, for `file_id`.
String newFileId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String hex(int i) => b[i].toRadixString(16).padLeft(2, '0');
  final h = List.generate(16, hex).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

String formatBytes(int? bytes) {
  if (bytes == null) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
