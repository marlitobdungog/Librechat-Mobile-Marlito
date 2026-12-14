import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../chat/attachments.dart';
import '../chat/chat_api.dart';
import '../chat/models.dart';
import 'save_file.dart';

/// Downloaded images by server path, so scrolling a long chat does not
/// fetch the same picture again. Small on purpose.
class _ImageCache {
  static final _entries = <String, Future<Uint8List>>{};
  static const _max = 40;

  static Future<Uint8List> get(ChatApi api, String path) {
    final hit = _entries.remove(path);
    if (hit != null) {
      _entries[path] = hit;
      return hit;
    }
    final future = api.fetchBytes(path);
    // Don't keep failures; the next build retries.
    future.catchError((Object _) {
      _entries.remove(path);
      return Uint8List(0);
    });
    _entries[path] = future;
    if (_entries.length > _max) _entries.remove(_entries.keys.first);
    return future;
  }
}

/// An image the server stores, loaded with the bearer token.
class ServerImage extends StatelessWidget {
  const ServerImage({
    super.key,
    required this.api,
    required this.path,
    this.fit = BoxFit.cover,
    this.onError,
  });

  final ChatApi api;
  final String path;
  final BoxFit fit;

  /// Shown instead of the broken-image icon when the download fails.
  final WidgetBuilder? onError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<Uint8List>(
      future: _ImageCache.get(api, path),
      builder: (context, snap) {
        if (snap.hasError || (snap.hasData && snap.data!.isEmpty)) {
          if (onError != null) return onError!(context);
          return ColoredBox(
            color: scheme.surfaceContainerHigh,
            child: Center(
              child: Icon(Icons.broken_image_outlined, color: scheme.outline),
            ),
          );
        }
        if (!snap.hasData) {
          return ColoredBox(color: scheme.surfaceContainerHigh);
        }
        return Image.memory(snap.data!, fit: fit, gaplessPlayback: true);
      },
    );
  }
}

/// Files on a sent message: image thumbnails, then file chips.
class MessageFiles extends StatelessWidget {
  const MessageFiles({super.key, required this.api, required this.files});

  final ChatApi api;
  final List<FileRef> files;

  @override
  Widget build(BuildContext context) {
    final images = [
      for (final f in files)
        if (f.isImage && f.filepath != null) f,
    ];
    final others = [
      for (final f in files)
        if (!(f.isImage && f.filepath != null)) f,
    ];
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (images.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            children: [
              for (final f in images)
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _ImageViewer(api: api, file: f),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: images.length == 1 ? 220 : 120,
                      height: images.length == 1 ? 220 : 120,
                      child: ServerImage(api: api, path: f.filepath!),
                    ),
                  ),
                ),
            ],
          ),
        if (images.isNotEmpty && others.isNotEmpty) const SizedBox(height: 6),
        for (final f in others)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.insert_drive_file_outlined,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      f.filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  if (f.bytes != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      formatBytes(f.bytes),
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ImageViewer extends StatelessWidget {
  const _ImageViewer({required this.api, required this.file});
  final ChatApi api;
  final FileRef file;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text(file.filename, style: const TextStyle(fontSize: 15)),
      actions: [
        Builder(
          builder: (context) => IconButton(
            tooltip: 'Download',
            icon: const Icon(Icons.download_outlined),
            onPressed: () async {
              final bytes = await _ImageCache.get(api, file.filepath!);
              if (!context.mounted) return;
              final dot = file.filename.lastIndexOf('.');
              final ext = dot > 0 ? file.filename.substring(dot + 1) : 'png';
              final base = dot > 0
                  ? file.filename.substring(0, dot)
                  : file.filename;
              await saveBytes(
                context,
                name: base,
                ext: ext,
                mime: file.type.isNotEmpty ? file.type : 'image/png',
                bytes: bytes,
              );
            },
          ),
        ),
      ],
    ),
    body: InteractiveViewer(
      maxScale: 5,
      child: Center(
        child: ServerImage(api: api, path: file.filepath!, fit: BoxFit.contain),
      ),
    ),
  );
}

/// Files waiting to be sent, above the message box.
class AttachmentTray extends StatelessWidget {
  const AttachmentTray({
    super.key,
    required this.attachments,
    required this.onRemove,
    required this.onRetry,
  });

  final List<Attachment> attachments;
  final void Function(Attachment) onRemove;
  final void Function(Attachment) onRetry;

  @override
  Widget build(BuildContext context) {
    if (attachments.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        itemCount: attachments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => _Tile(
          attachment: attachments[i],
          onRemove: () => onRemove(attachments[i]),
          onRetry: () => onRetry(attachments[i]),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.attachment,
    required this.onRemove,
    required this.onRetry,
  });

  final Attachment attachment;
  final VoidCallback onRemove;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final a = attachment;
    final failed = a.status == AttachmentStatus.failed;
    final uploading = a.status == AttachmentStatus.uploading;
    return SizedBox(
      width: a.isImage ? 74 : 150,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            top: 6,
            right: 6,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: a.isImage
                  ? Image.file(
                      File(a.path),
                      fit: BoxFit.cover,
                      cacheWidth: 220,
                      errorBuilder: (_, _, _) =>
                          ColoredBox(color: scheme.surfaceContainerHigh),
                    )
                  : ColoredBox(
                      color: scheme.surfaceContainerHigh,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            Icon(
                              Icons.insert_drive_file_outlined,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    a.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  if (a.size != null)
                                    Text(
                                      formatBytes(a.size),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          if (uploading)
            Positioned.fill(
              top: 6,
              right: 6,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: Colors.black38,
                  child: Center(
                    child: SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        value: a.progress > 0 && a.progress < 1
                            ? a.progress
                            : null,
                        semanticsLabel: 'Uploading ${a.name}',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (failed)
            Positioned.fill(
              top: 6,
              right: 6,
              child: Tooltip(
                message: a.error ?? 'Upload failed',
                child: InkWell(
                  onTap: onRetry,
                  borderRadius: BorderRadius.circular(12),
                  child: Ink(
                    decoration: BoxDecoration(
                      color: scheme.errorContainer.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.refresh, color: scheme.onErrorContainer),
                          Text(
                            'Retry',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: -2,
            right: -2,
            child: Material(
              color: scheme.inverseSurface,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    Icons.close,
                    size: 14,
                    color: scheme.onInverseSurface,
                    semanticLabel: 'Remove ${a.name}',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
