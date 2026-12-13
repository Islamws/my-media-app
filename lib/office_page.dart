import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import 'file_manager_page.dart' show fileExt;
import 'library.dart' show baseName;
import 'office_reader.dart';

/// True for the document types the app can show on its own.
bool canPreviewOffice(String path) {
  const ok = {'xlsx', 'docx', 'pptx'};
  return ok.contains(fileExt(path));
}

/// Opens a workbook, document or deck inside the app. Anything else is left
/// to the phone's own apps.
Future<void> openOfficeFile(BuildContext context, String path) async {
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => OfficePreviewPage(path: path),
  ));
}

class OfficePreviewPage extends StatefulWidget {
  final String path;
  const OfficePreviewPage({super.key, required this.path});

  @override
  State<OfficePreviewPage> createState() => _OfficePreviewPageState();
}

class _OfficePreviewPageState extends State<OfficePreviewPage> {
  late Future<void> _load;
  Workbook? _workbook;
  List<String>? _paragraphs;
  List<Slide>? _slides;
  String? _error;
  int _sheet = 0;

  @override
  void initState() {
    super.initState();
    _load = _read();
  }

  String get _ext => fileExt(widget.path);

  Future<void> _read() async {
    try {
      switch (_ext) {
        case 'xlsx':
          final workbook = await readXlsx(widget.path);
          _workbook = workbook;
          _error = workbook.error;
        case 'docx':
          _paragraphs = await readDocx(widget.path);
        case 'pptx':
          _slides = await readPptx(widget.path);
        default:
          _error = 'The app cannot show .$_ext files';
      }
    } on FormatException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = "Couldn't read this file";
    }
  }

  Future<void> _openElsewhere() async {
    final result = await OpenFilex.open(widget.path);
    if (!mounted) return;
    if (result.type != ResultType.done) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(result.type == ResultType.noAppToOpen
                ? 'No other app on this phone can open it'
                : "Couldn't open: ${result.message}")));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(baseName(widget.path), overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Open with another app',
            icon: const Icon(Icons.open_in_new),
            onPressed: _openElsewhere,
          ),
        ],
      ),
      body: FutureBuilder<void>(
        future: _load,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final error = _error;
          if (error != null) {
            return _CannotShow(
              message: error,
              onOpenElsewhere: _openElsewhere,
            );
          }
          if (_workbook != null) return _buildWorkbook(_workbook!);
          if (_paragraphs != null) return _buildDocument(_paragraphs!);
          if (_slides != null) return _buildDeck(_slides!);
          return _CannotShow(
            message: 'Nothing in this file could be shown',
            onOpenElsewhere: _openElsewhere,
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------ workbook

  Widget _buildWorkbook(Workbook workbook) {
    final sheet = workbook.sheets[_sheet.clamp(0, workbook.sheets.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (workbook.sheets.length > 1)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (var i = 0; i < workbook.sheets.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, top: 6, bottom: 6),
                    child: ChoiceChip(
                      label: Text(workbook.sheets[i].name),
                      selected: i == _sheet,
                      onSelected: (_) => setState(() => _sheet = i),
                    ),
                  ),
              ],
            ),
          ),
        if (sheet.rows.isEmpty)
          const Expanded(
            child: Center(child: Text('This sheet is empty')),
          )
        else
          Expanded(child: _SheetGrid(sheet: sheet)),
        if (sheet.truncated)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Text(
              'Showing the first $maxRows rows and $maxColumns columns.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  // ------------------------------------------------------------ document

  Widget _buildDocument(List<String> paragraphs) {
    if (paragraphs.isEmpty) {
      return const Center(child: Text('This document has no text inside'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      itemCount: paragraphs.length,
      itemBuilder: (context, i) {
        final text = paragraphs[i];
        if (text.trim().isEmpty) return const SizedBox(height: 12);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SelectableText(
            text,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.45),
          ),
        );
      },
    );
  }

  // ----------------------------------------------------------------- deck

  Widget _buildDeck(List<Slide> slides) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      itemCount: slides.length,
      itemBuilder: (context, i) {
        final slide = slides[i];
        final scheme = Theme.of(context).colorScheme;
        return Card(
          margin: const EdgeInsets.only(bottom: 14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Slide ${slide.number}',
                    style: Theme.of(context)
                        .textTheme
                        .labelMedium
                        ?.copyWith(color: scheme.primary)),
                const SizedBox(height: 6),
                if (slide.lines.isEmpty)
                  Text('No text on this slide',
                      style: TextStyle(color: scheme.onSurfaceVariant))
                else
                  for (final line in slide.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: SelectableText(line,
                          style: Theme.of(context).textTheme.bodyLarge),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The read-only grid: rows as they are, scrollable both ways, first line of
/// each cell only, so it stays readable at phone width.
class _SheetGrid extends StatelessWidget {
  final SheetData sheet;
  const _SheetGrid({required this.sheet});

  static const cellWidth = 132.0;
  static const rowHeight = 40.0;
  static const gutterWidth = 44.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final columns = sheet.columns.clamp(1, maxColumns);
    final rows = sheet.rows;
    return Scrollbar(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: gutterWidth + columns * cellWidth,
          child: ListView.builder(
            itemCount: rows.length,
            itemExtent: rowHeight,
            itemBuilder: (context, index) {
              final row = rows[index];
              return Container(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: scheme.outlineVariant, width: 0.5),
                  ),
                  color: index.isEven
                      ? scheme.surfaceContainerHighest.withValues(alpha: 0.25)
                      : null,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: gutterWidth,
                      child: Text('${index + 1}',
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                    ),
                    for (var c = 0; c < columns; c++)
                      Container(
                        width: cellWidth,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(
                                color: scheme.outlineVariant, width: 0.5),
                          ),
                        ),
                        child: Text(
                          c < row.length ? row[c] : '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CannotShow extends StatelessWidget {
  final String message;
  final VoidCallback onOpenElsewhere;
  const _CannotShow({required this.message, required this.onOpenElsewhere});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.description_outlined, size: 56, color: scheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text('The app cannot show this file',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(message,
                style: TextStyle(color: scheme.onSurfaceVariant),
                textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onOpenElsewhere,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open with another app'),
            ),
          ],
        ),
      ),
    );
  }
}
