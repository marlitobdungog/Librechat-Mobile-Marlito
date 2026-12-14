import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../chat/artifacts.dart';
import 'save_file.dart';

/// A compact card for a LibreChat artifact; tap opens a viewer.
class ArtifactCard extends StatelessWidget {
  const ArtifactCard({super.key, required this.artifact});
  final ArtifactSegment artifact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final a = artifact;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: a.complete
              ? () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ArtifactViewer(artifact: a),
                  ),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      a.isSvg ? Icons.image_outlined : Icons.code,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            a.complete
                                ? '${a.kind} · tap to open'
                                : 'Creating…',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!a.complete)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                  ],
                ),
              ),
              if (a.complete && a.canPreview)
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(14),
                  ),
                  child: AspectRatio(
                    aspectRatio: 0.8,
                    child: IgnorePointer(child: ArtifactPreview(artifact: a)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The rendered artifact: an SVG picture or an HTML page in a webview.
class ArtifactPreview extends StatefulWidget {
  const ArtifactPreview({super.key, required this.artifact});
  final ArtifactSegment artifact;

  @override
  State<ArtifactPreview> createState() => _ArtifactPreviewState();
}

class _ArtifactPreviewState extends State<ArtifactPreview> {
  WebViewController? _web;

  @override
  void initState() {
    super.initState();
    final a = widget.artifact;
    if (a.isHtml) {
      _web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (r) => r.url.startsWith('http')
                ? NavigationDecision.prevent
                : NavigationDecision.navigate,
          ),
        )
        ..loadHtmlString(a.code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.artifact;
    if (a.isSvg) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: SvgPicture.string(
          a.code,
          placeholderBuilder: (_) =>
              const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    return WebViewWidget(controller: _web!);
  }
}

class ArtifactViewer extends StatefulWidget {
  const ArtifactViewer({super.key, required this.artifact});
  final ArtifactSegment artifact;

  @override
  State<ArtifactViewer> createState() => _ArtifactViewerState();
}

class _ArtifactViewerState extends State<ArtifactViewer> {
  Widget _code(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(14),
    child: SelectableText(
      widget.artifact.code,
      style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
    ),
  );

  Widget _download(BuildContext context) {
    final a = widget.artifact;
    final name = safeName(a.title);
    Future<void> save(
      String ext,
      String mime,
      Future<List<int>> Function() b,
    ) async {
      final bytes = Uint8List.fromList(await b());
      if (!context.mounted) return;
      await saveBytes(context, name: name, ext: ext, mime: mime, bytes: bytes);
    }

    Future<List<int>> code() async => utf8.encode(a.code);
    return PopupMenuButton<String>(
      tooltip: 'Download',
      icon: const Icon(Icons.download_outlined),
      onSelected: (v) {
        switch (v) {
          case 'png':
            save('png', 'image/png', () => svgToPng(a.code));
          case 'svg':
            save('svg', 'image/svg+xml', code);
          case 'html':
            save('html', 'text/html', code);
          default:
            save('txt', 'text/plain', code);
        }
      },
      itemBuilder: (_) => [
        if (a.isSvg) ...const [
          PopupMenuItem(value: 'png', child: Text('Save as image (PNG)')),
          PopupMenuItem(value: 'svg', child: Text('Save as SVG file')),
        ] else if (a.isHtml)
          const PopupMenuItem(value: 'html', child: Text('Save as HTML file'))
        else
          const PopupMenuItem(value: 'txt', child: Text('Save as text file')),
      ],
    );
  }

  Widget _preview() {
    final a = widget.artifact;
    if (a.isSvg) {
      return InteractiveViewer(
        maxScale: 5,
        child: Center(child: ArtifactPreview(artifact: a)),
      );
    }
    return ArtifactPreview(artifact: a);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.artifact;
    final tabs = a.canPreview;
    final scaffold = Scaffold(
      appBar: AppBar(
        title: Text(a.title),
        actions: [
          _download(context),
          IconButton(
            tooltip: 'Copy code',
            icon: const Icon(Icons.copy_outlined),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: a.code));
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('Code copied')));
            },
          ),
        ],
        bottom: tabs
            ? const TabBar(
                tabs: [
                  Tab(text: 'Preview'),
                  Tab(text: 'Code'),
                ],
              )
            : null,
      ),
      body: tabs
          ? TabBarView(
              physics: const NeverScrollableScrollPhysics(),
              children: [_preview(), _code(context)],
            )
          : _code(context),
    );
    return tabs ? DefaultTabController(length: 2, child: scaffold) : scaffold;
  }
}
