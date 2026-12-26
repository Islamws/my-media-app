import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'diagnostics.dart' show ReportAction;
import 'glass_sheet.dart' show showGlassSheet;
import 'library.dart' show baseName;
import 'pdf_images.dart';
import 'pdf_positions.dart';
import 'photos_model.dart' show photoLibrary;
import 'app_language.dart' show tr;

/// Reading a PDF inside Mediora: pages drawn sharp, pinch to zoom, swipe
/// between pages, a page count he can jump from, night mode, and the place he
/// stopped kept for next time.
///
/// While a document is open he can also turn it into pictures: the page he is
/// on, or the whole document, saved into Photos without leaving the reader.
class PdfReaderPage extends StatefulWidget {
  final String path;
  const PdfReaderPage({super.key, required this.path});

  static Future<void> open(BuildContext context, String path) =>
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PdfReaderPage(path: path),
      ));

  @override
  State<PdfReaderPage> createState() => _PdfReaderPageState();
}

/// One "save as pictures" run, so the bar at the bottom can show it and he can
/// stop it without the reader going away.
class _SaveJob {
  _SaveJob(this.total);
  final int total;
  int done = 0;
  bool cancelled = false;
}

class _PdfReaderPageState extends State<PdfReaderPage> {
  /// White pages turned dark: white text on black, so a long read at night is
  /// not a lamp in his face.
  static const _invert = ColorFilter.matrix(<double>[
    -1, 0, 0, 0, 255, //
    0, -1, 0, 0, 255, //
    0, 0, -1, 0, 255, //
    0, 0, 0, 1, 0, //
  ]);

  PdfSource? _source;
  int _count = 0;
  int _page = 1;
  bool _night = PdfPositions.night;
  bool _loading = true;
  bool _failed = false;
  _SaveJob? _saving;

  /// Pages already drawn, and the ones being drawn right now. Only a few are
  /// kept, so a 500 page document costs the same as a 5 page one.
  final Map<int, Uint8List> _drawn = <int, Uint8List>{};
  final Set<int> _drawing = <int>{};
  static const _keepPages = 4;

  PageController? _pages;
  final TransformationController _zoom = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_onZoom);
    _open();
  }

  @override
  void dispose() {
    _zoom.removeListener(_onZoom);
    _zoom.dispose();
    _pages?.dispose();
    super.dispose();
  }

  void _onZoom() {
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.02;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  Future<void> _open() async {
    await PdfPositions.load();
    final start = PdfPositions.pageOf(widget.path);
    try {
      final file = File(widget.path);
      if (!await file.exists()) throw const FileSystemException('missing');
      final source = PdfSource(widget.path, await file.readAsBytes());
      final count = await source.pageCount();
      if (!mounted) return;
      final page = start.clamp(1, count);
      setState(() {
        _source = source;
        _count = count;
        _page = page;
        _night = PdfPositions.night;
        _pages = PageController(initialPage: page - 1);
        _loading = false;
      });
      _drawAround(page);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// Draws the page he is on first, then its neighbours, so a swipe lands on a
  /// page that is already there.
  void _drawAround(int page) {
    for (final p in <int>[page, page + 1, page - 1]) {
      _draw(p);
    }
  }

  Future<void> _draw(int page) async {
    final source = _source;
    if (source == null) return;
    if (page < 1 || page > _count) return;
    if (_drawn.containsKey(page) || _drawing.contains(page)) return;
    _drawing.add(page);
    try {
      final png = await source.pagePng(page);
      if (!mounted) return;
      setState(() {
        _drawn[page] = png;
        _trim(page);
      });
    } catch (_) {
      // A page that will not draw stays blank; the rest still reads.
    } finally {
      _drawing.remove(page);
    }
  }

  /// Keeps the pages nearest the one on screen and lets the rest go.
  void _trim(int keep) {
    if (_drawn.length <= _keepPages) return;
    final keys = _drawn.keys.toList()
      ..sort((a, b) => (a - keep).abs().compareTo((b - keep).abs()));
    while (_drawn.length > _keepPages && keys.isNotEmpty) {
      _drawn.remove(keys.removeLast());
    }
  }

  void _turnTo(int page) {
    if (_count == 0) return;
    final target = page.clamp(1, _count);
    _pages?.jumpToPage(target - 1);
    if (target == _page) return;
    setState(() => _page = target);
    PdfPositions.remember(widget.path, target);
    _drawAround(target);
  }

  void _onPageChanged(int index) {
    final page = index + 1;
    if (_zoom.value != Matrix4.identity()) _zoom.value = Matrix4.identity();
    setState(() => _page = page);
    PdfPositions.remember(widget.path, page);
    _drawAround(page);
  }

  Future<void> _askJump() async {
    if (_count == 0) return;
    final controller = TextEditingController(text: '$_page');
    final page = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Go to page (1 - $_count)')),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr('Page')),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(controller.text)),
            child: Text(tr('Go')),
          ),
        ],
      ),
    );
    if (page != null) _turnTo(page);
  }

  /// The two ways he asked for: the page he is on, or the whole document.
  Future<void> _askSaveAsImages() async {
    if (_count == 0 || _saving != null) return;
    final whole = await showGlassSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: Text(tr('This page')),
            subtitle: Text(tr('Page $_page as a picture')),
            onTap: () => Navigator.pop(ctx, false),
          ),
          ListTile(
            leading: const Icon(Icons.collections_outlined),
            title: Text(tr('All pages ($_count)')),
            subtitle: Text(tr('Every page, in order')),
            onTap: () => Navigator.pop(ctx, true),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (whole == null || !mounted) return;
    await _saveImages(all: whole);
  }

  Future<void> _saveImages({required bool all}) async {
    final source = _source;
    if (source == null || _count == 0 || _saving != null) return;
    final first = all ? 1 : _page;
    final last = all ? _count : _page;
    final job = _SaveJob(last - first + 1);
    setState(() => _saving = job);
    try {
      final folder = pdfImagesFolder(widget.path);
      final files = await savePdfPictures(
        folder,
        pdfPath: widget.path,
        first: first,
        last: last,
        render: (page) => source.pagePng(page),
        cancelled: () => job.cancelled,
        onProgress: (done, total) {
          job.done = done;
          if (mounted) setState(() {});
        },
      );
      if (files.isNotEmpty) {
        // The phone's own gallery reads these folders too, so the pictures are
        // there as well as in Photos.
        await _scanMedia(files);
        // The Photos tab reads that folder, so the new pictures are an album of
        // their own without him doing anything.
        photoLibrary.scan();
      }
      if (!mounted) return;
      if (files.isEmpty) {
        _say(tr('Nothing was saved'));
      } else if (files.length == 1) {
        _say(tr('Saved to Photos ▸ Mediora PDFs'));
      } else {
        _say('Saved ${files.length} pages to Photos ▸ Mediora PDFs');
      }
    } catch (e) {
      if (mounted) _say("Couldn't save the pages: $e");
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  Future<void> _scanMedia(List<File> files) async {
    try {
      await const MethodChannel('allinone/photo').invokeMethod('mediaScan', {
        'paths': files.map((f) => f.path).toList(),
      });
    } catch (_) {
      // The folder scan below still finds them if this fails.
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(tr(text))));

  @override
  Widget build(BuildContext context) {
    final name = baseName(widget.path);
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (_count > 0)
              Text(tr('Page $_page of $_count'), style: textTheme.bodySmall),
          ],
        ),
        actions: [
          const ReportAction(),
          TextButton(
            onPressed: _count == 0 ? null : _askJump,
            child: Text(_count == 0 ? '—' : '$_page / $_count'),
          ),
          IconButton(
            tooltip: _night ? 'Day mode' : 'Night mode',
            icon: Icon(
                _night ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: () {
              setState(() => _night = !_night);
              PdfPositions.setNight(_night);
            },
          ),
          IconButton(
            tooltip: tr('Save as pictures'),
            icon: const Icon(Icons.image_outlined),
            onPressed: _count == 0 ? null : _askSaveAsImages,
          ),
        ],
      ),
      body: _body(name),
      bottomNavigationBar: _savingBar(),
    );
  }

  Widget _body(String name) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_failed || _pages == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.picture_as_pdf_outlined,
                size: 44, color: Colors.white70),
            const SizedBox(height: 12),
            Text(tr("This PDF won't open"),
                style: TextStyle(color: Colors.white, fontSize: 16)),
            const SizedBox(height: 6),
            Text(name,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(tr('Close')),
            ),
          ]),
        ),
      );
    }
    return PageView.builder(
      controller: _pages,
      itemCount: _count,
      onPageChanged: _onPageChanged,
      itemBuilder: (_, index) => _pageView(index + 1),
    );
  }

  /// One page: pinch to zoom in, swipe to the next one, and the whole page fits
  /// the screen when he is not zoomed in.
  Widget _pageView(int page) {
    final bytes = _drawn[page];
    final picture = bytes == null
        ? _waitingPage(page)
        // The paper is white under the page, so an area the document never
        // paints can only ever be white, never the black of the screen.
        : ColoredBox(
            color: Colors.white,
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
            ),
          );
    return InteractiveViewer(
      transformationController: page == _page ? _zoom : null,
      minScale: 1,
      maxScale: 5,
      // While the page is at its normal size a sideways drag belongs to the
      // swipe between pages; once he has zoomed in it moves the page instead.
      panEnabled: _zoomed,
      child: Center(
        child: _night
            ? ColorFiltered(colorFilter: _invert, child: picture)
            : picture,
      ),
    );
  }

  Widget _waitingPage(int page) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(height: 10),
          Text(tr('Page $page'),
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ]),
      );

  /// Where the pictures are going, how far along it is, and a way to stop.
  Widget? _savingBar() {
    final job = _saving;
    if (job == null) return null;
    final total = job.total;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  total == 1
                      ? 'Saving the page as a picture'
                      : 'Saving ${job.done} of $total pages',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: total == 0 ? null : job.done / total,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () {
              job.cancelled = true;
              setState(() {});
            },
            child: Text(tr('Stop')),
          ),
        ]),
      ),
    );
  }
}
