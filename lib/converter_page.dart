import 'diagnostics.dart';
import 'open_elsewhere.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'share_sheet.dart';
import 'converter.dart';
import 'documents_page.dart' show DocFile, scanDocuments;
import 'file_manager_page.dart' show Kind, kindLook, fmSize, fmDate;
import 'library.dart' show baseName;
import 'office_pdf.dart';
import 'photos_page.dart' show PhotoFile, PhotoViewerPage, photoLibrary;
import 'package:share_plus/share_plus.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;


/// Turns a workbook or a document into a PDF next to the original.
Future<void> startOfficeToPdf(BuildContext context, String path,
    {required bool excel}) async {
  final progress = ValueNotifier<int>(0);
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(tr('Making the PDF...')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(baseName(path), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            ValueListenableBuilder<int>(
              valueListenable: progress,
              builder: (_, page, __) =>
                  Text(page <= 0 ? 'Reading the file...' : '$page pages'),
            ),
          ],
        ),
      ),
    ),
  );
  File? out;
  String? error;
  try {
    out = excel
        ? await xlsxToPdf(path, onPage: (p) => progress.value = p)
        : await docxToPdf(path, onPage: (p) => progress.value = p);
  } on FormatException catch (e) {
    error = e.message;
  } catch (e) {
    error = "Couldn't make the PDF: $e";
  }
  if (!context.mounted) return;
  Navigator.of(context).pop();
  progress.dispose();
  if (error != null || out == null) {
    _message(context, error ?? "Couldn't make the PDF");
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Saved')),
      content: Text('${out!.path.replaceFirst('/storage/emulated/0/', '')}\n\n'
          'It is in the same folder as the original.'),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            openAnyFile(out!.path);
          },
          child: Text(tr('Open')),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            SharePlus.instance.share(ShareParams(files: [XFile(out!.path)]));
          },
          child: Text(tr('Share')),
        ),
      ],
    ),
  );
}

/// Asks for quality/format, converts [path] with a progress dialog, then
/// shows the result. If the user taps "Open folder", [onShowFolder] gets the
/// folder of the new images.
Future<void> startConvert(BuildContext context, String path,
    {void Function(String folder)? onShowFolder}) async {
  if (sourceTypeOf(path) == null) {
    _message(
        context,
        isOldOffice(path)
            ? 'Old .doc / .xls files can\'t be converted. Open the file in Word or '
                'Excel, save it as .docx / .xlsx (or PDF), then convert that.'
            : 'Only PDF, Word (.docx) and Excel (.xlsx, .csv) files can be converted.');
    return;
  }
  final opts = await showGlassSheet<ConvertOptions>(
    context: context,
    builder: (_) => _OptionsSheet(path: path),
  );
  if (opts == null || !context.mounted) return;

  final progress = ValueNotifier<(int, int)>((0, 0));
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Converting...'),
        content: ValueListenableBuilder<(int, int)>(
          valueListenable: progress,
          builder: (_, p, __) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(baseName(path), maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 16),
              LinearProgressIndicator(value: p.$2 == 0 ? null : p.$1 / p.$2),
              const SizedBox(height: 8),
              Text(p.$2 == 0 ? 'Reading the file...' : 'Page ${p.$1} of ${p.$2}'),
            ],
          ),
        ),
      ),
    ),
  );
  List<String>? images;
  String? error;
  try {
    images = await convertToImages(path, opts, onProgress: (d, t) => progress.value = (d, t));
  } on ConvertException catch (e) {
    error = e.message;
  } catch (e) {
    error = 'Something went wrong: $e';
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  if (images == null) {
    _message(context, error ?? 'Conversion failed.');
    return;
  }
  for (final p in images) {
    photoLibrary.add(p);
  }
  final folder = images.first.substring(0, images.first.lastIndexOf('/'));
  final shown = folder.replaceFirst('/storage/emulated/0/', '');
  final n = images.length;
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.check_circle, color: Colors.green, size: 40),
      title: Text(n == 1 ? 'Saved 1 image' : 'Saved $n images'),
      content: Text(tr('In $shown')),
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            shareFiles([for (final p in images!) p]);
          },
          child: Text(tr('Share')),
        ),
        if (onShowFolder != null)
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              onShowFolder(folder);
            },
            child: Text(tr('Open folder')),
          ),
        FilledButton(
          onPressed: () async {
            Navigator.pop(ctx);
            final files = <PhotoFile>[];
            for (final p in images!) {
              final s = await File(p).stat();
              files.add(PhotoFile(p, s.size, s.modified));
            }
            if (context.mounted) {
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PhotoViewerPage(photos: files, index: 0),
              ));
            }
          },
          child: Text(tr('View')),
        ),
      ],
    ),
  );
}

void _message(BuildContext context, String text) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(tr(text)),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('OK')))],
    ),
  );
}

class _OptionsSheet extends StatefulWidget {
  final String path;
  const _OptionsSheet({required this.path});

  @override
  State<_OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<_OptionsSheet> {
  int _dpi = 220;
  ImageFormat _format = ImageFormat.jpg;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final type = sourceTypeOf(widget.path);
    Widget label(String s) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(tr(s), style: t.titleSmall),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Convert to images'), style: t.titleLarge),
            const SizedBox(height: 4),
            Text(baseName(widget.path), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
            label(tr('Quality')),
            SegmentedButton<int>(
              segments: [
                ButtonSegment(value: 150, label: Text(tr('Normal'))),
                ButtonSegment(value: 220, label: Text(tr('High'))),
                ButtonSegment(value: 300, label: Text(tr('Very high'))),
              ],
              selected: {_dpi},
              onSelectionChanged: (s) => setState(() => _dpi = s.first),
            ),
            const SizedBox(height: 4),
            Text(
              switch (_dpi) {
                150 => 'Smaller files, good for sharing on WhatsApp.',
                220 => 'Sharp text, good for most uses.',
                _ => 'Best for printing. Bigger files, takes longer.',
              },
              style: t.bodySmall,
            ),
            label(tr('Format')),
            SegmentedButton<ImageFormat>(
              segments: [
                ButtonSegment(value: ImageFormat.jpg, label: Text(tr('JPG'))),
                ButtonSegment(value: ImageFormat.png, label: Text(tr('PNG'))),
              ],
              selected: {_format},
              onSelectionChanged: (s) => setState(() => _format = s.first),
            ),
            if (type != SourceType.pdf) ...[
              const SizedBox(height: 12),
              Text(tr('Word and Excel files are drawn by this app, so the look can differ '
                'a little from Office (fonts, charts and shapes). For an exact copy, '
                'save the file as PDF first and convert the PDF.'),
                style: t.bodySmall,
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.transform),
                label: Text(tr('Convert')),
                onPressed: () => Navigator.pop(context, ConvertOptions(dpi: _dpi, format: _format)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- page

/// Converter home: choose what to convert, then pick the file.
/// Pops with a folder path when the user asks to open the result folder.
class ConverterPage extends StatelessWidget {
  final List<String> roots;
  const ConverterPage({super.key, required this.roots});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget card(Kind kind, String title, String sub, Set<String> exts) {
      final (icon, color) = kindLook(kind);
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          leading: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color, size: 30),
          ),
          title: Row(
            children: [
              Flexible(child: Text(tr(title), style: t.titleMedium)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(Icons.arrow_forward, size: 18),
              ),
              const Icon(Icons.image, size: 22, color: Color(0xFF4FC3F7)),
            ],
          ),
          subtitle: Text(tr(sub)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final folder = await Navigator.of(context).push<String>(MaterialPageRoute(
              builder: (_) => _PickFilePage(title: title, exts: exts, roots: roots),
            ));
            if (folder != null && context.mounted) Navigator.of(context).pop(folder);
          },
        ),
      );
    }

    Widget pdfCard(Kind kind, String title, String subtitle, Set<String> exts,
        {required bool excel}) {
      final (icon, color) = kindLook(kind);
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.18),
            child: Icon(icon, color: color),
          ),
          title: Text(tr(title)),
          subtitle: Text(tr(subtitle)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final picked = await Navigator.of(context).push<String>(
              MaterialPageRoute(
                builder: (_) => _PickFilePage(
                    title: title, exts: exts, roots: roots, pickOnly: true),
              ),
            );
            if (picked == null || !context.mounted) return;
            await startOfficeToPdf(context, picked, excel: excel);
          },
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: Text(tr('Converter'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(tr('Turn documents into high-quality images, one image per page.'),
              style: t.bodyMedium),
          const SizedBox(height: 16),
          card(Kind.pdf, 'PDF', 'Every page becomes an image', {'pdf'}),
          card(Kind.doc, 'Word', '.docx files', {'docx'}),
          card(Kind.sheet, 'Excel', '.xlsx and .csv files', {'xlsx', 'csv'}),
          const SizedBox(height: 16),
          Text(tr('Turn a workbook or a document into a PDF.'), style: t.bodyMedium),
          const SizedBox(height: 12),
          pdfCard(Kind.sheet, 'Excel → PDF', '.xlsx files', {'xlsx'}, excel: true),
          pdfCard(Kind.doc, 'Word → PDF', '.docx files', {'docx'}, excel: false),
          const SizedBox(height: 8),
          Text(tr('Images are saved in Mediora/Converted and also show up in Photos.\n'
            'Tip: in Files, tap the three dots next to a PDF, Word or Excel file and choose '
            '"Convert to images".'),
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// All files of the chosen kind on the phone, newest first, with search.
class _PickFilePage extends StatefulWidget {
  final String title;
  final Set<String> exts;
  final List<String> roots;

  /// When true the page only hands back the file the user tapped.
  final bool pickOnly;

  const _PickFilePage({
    required this.title,
    required this.exts,
    required this.roots,
    this.pickOnly = false,
  });

  @override
  State<_PickFilePage> createState() => _PickFilePageState();
}

class _PickFilePageState extends State<_PickFilePage> {
  List<DocFile>? _files;
  String _query = '';

  @override
  void initState() {
    super.initState();
    scanDocuments(widget.roots).then((all) {
      final list = all.where((d) {
        final n = d.name.toLowerCase();
        return widget.exts.any((e) => n.endsWith('.$e'));
      }).toList()
        ..sort((a, b) => b.modified.compareTo(a.modified));
      if (mounted) setState(() => _files = list);
    });
  }

  @override
  Widget build(BuildContext context) {
    final files = (_files ?? [])
        .where((f) => _query.isEmpty || f.name.toLowerCase().contains(_query))
        .toList();
    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],
        title: Text(tr('Choose ${widget.title} file')),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: tr('Search'),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
      ),
      body: _files == null
          ? const Center(child: CircularProgressIndicator())
          : files.isEmpty
              ? Center(child: Text(_query.isEmpty ? 'No ${widget.title} files found' : 'No matches'))
              : ListView.builder(
                  itemCount: files.length,
                  itemBuilder: (_, i) {
                    final f = files[i];
                    final (icon, color) = kindLook(sourceTypeOf(f.path) == SourceType.pdf
                        ? Kind.pdf
                        : sourceTypeOf(f.path) == SourceType.word
                            ? Kind.doc
                            : Kind.sheet);
                    return ListTile(
                      leading: Icon(icon, color: color, size: 32),
                      title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${fmSize(f.size)}  ·  ${fmDate(f.modified)}  ·  ${baseName(f.folder)}',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => widget.pickOnly
                          ? Navigator.of(context).pop(f.path)
                          : startConvert(context, f.path,
                          onShowFolder: (folder) => Navigator.of(context).pop(folder)),
                    );
                  },
                ),
    );
  }
}
