import 'diagnostics.dart';
import 'open_elsewhere.dart';
import 'package:flutter/material.dart';

import 'file_manager_page.dart' show fileExt;
import 'library.dart' show baseName;
import 'office_reader.dart';
import 'open_in_sheets.dart';
import 'xlsx_editor.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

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
  XlsxEditor? _editor;
  int _selRow = 0;
  int _selCol = 0;
  double _zoom = 1.0;
  bool _warnedStructure = false;
  bool _saving = false;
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
          final editor = await XlsxEditor.open(widget.path);
          if (editor == null || editor.error != null || editor.sheets.isEmpty) {
            // Fall back to the read-only reader, which explains itself better.
            final workbook = await readXlsx(widget.path);
            _workbook = workbook;
            _error = workbook.error;
          } else {
            _editor = editor;
          }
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
    final result = await openAnyFile(widget.path);
    if (!mounted) return;
    if (result.done == false) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(result.noApp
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
const ReportAction(),
          if (_editor != null)
            GlassMenuButton<String>(
              tooltip: tr('Rows and columns'),
              icon: const Icon(Icons.table_rows_outlined),
              onSelected: (what) => _structure(what),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'row+', child: Text(tr('Add row above'))),
                PopupMenuItem(value: 'row-', child: Text(tr('Delete this row'))),
                PopupMenuItem(value: 'col+', child: Text(tr('Add column left'))),
                PopupMenuItem(value: 'col-', child: Text(tr('Delete this column'))),
              ],
            ),
          if (isSpreadsheet(widget.path))
            TextButton.icon(
              onPressed: () => openSpreadsheetInSheets(context, widget.path),
              icon: const Icon(Icons.grid_on, size: 18),
              label: Text(tr('Sheets')),
            ),
          IconButton(
            tooltip: tr('Open with another app'),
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
          if (_editor != null) return _buildEditor(_editor!);
          if (_workbook != null) return _buildWorkbook(_workbook!);
          if (_paragraphs != null) return _buildDocument(_paragraphs!);
          if (_slides != null) return _buildDeck(_slides!);
          return _CannotShow(
            message: tr('Nothing in this file could be shown'),
            onOpenElsewhere: _openElsewhere,
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------ workbook

  // ------------------------------------------------------ editable workbook

  Future<void> _editCell(XlsxEditor editor, int row, int column) async {
    final sheet = editor.sheets[_sheet];
    final current = row < sheet.rows.length && column < sheet.rows[row].length
        ? sheet.rows[row][column].value
        : '';
    final controller = TextEditingController(text: current);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${XlsxEditor.columnName(column)}${row + 1}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
              hintText: tr('Value'), border: OutlineInputBorder()),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: Text(tr('Set'))),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (value == null || !mounted) return;
    setState(() {
      editor.setCell(_sheet, row, column, value);
      _selRow = row;
      _selCol = column;
    });
  }

  /// Row and column changes can move data away from what a formula points at,
  /// so the user hears it once.
  Future<bool> _confirmStructure() async {
    if (_warnedStructure) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Formulas stay as they are')),
        content: Text(tr('Adding or removing a row or column moves the cells, but formulas '
            'and merged cells keep pointing where they did. A copy of the file '
            'as it was is saved before every change, so nothing is lost.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Continue'))),
        ],
      ),
    );
    if (ok == true) _warnedStructure = true;
    return ok == true;
  }

  Future<void> _structure(String what) async {
    final editor = _editor;
    if (editor == null) return;
    if (!await _confirmStructure()) return;
    if (!mounted) return;
    setState(() {
      switch (what) {
        case 'row+':
          editor.insertRow(_sheet, _selRow);
        case 'row-':
          editor.deleteRow(_sheet, _selRow);
          if (_selRow > 0) _selRow--;
        case 'col+':
          editor.insertColumn(_sheet, _selCol);
        case 'col-':
          editor.deleteColumn(_sheet, _selCol);
          if (_selCol > 0) _selCol--;
      }
    });
  }

  Future<void> _save() async {
    final editor = _editor;
    if (editor == null || !editor.isDirty || _saving) return;
    setState(() => _saving = true);
    try {
      final backup = await editor.save();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(tr('Saved. The old version is kept as ') +
                '"${backup.path.split('/').last}"')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text("Couldn't save: $e")));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildEditor(XlsxEditor editor) {
    final sheet = editor.sheets[_sheet.clamp(0, editor.sheets.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (editor.sheets.length > 1)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (var i = 0; i < editor.sheets.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, top: 6, bottom: 6),
                    child: ChoiceChip(
                      label: Text(editor.sheets[i].name),
                      selected: i == _sheet,
                      onSelected: (_) => setState(() {
                        _sheet = i;
                        _selRow = 0;
                        _selCol = 0;
                      }),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: GestureDetector(
            onScaleUpdate: (details) {
              if (details.scale == 1.0) return;
              setState(() =>
                  _zoom = (_zoom * details.scale).clamp(0.5, 2.0));
            },
            child: _EditGrid(
              rows: [
                for (final row in sheet.rows) [for (final cell in row) cell.value]
              ],
              columns: sheet.columns,
              zoom: _zoom,
              selected: (_selRow, _selCol),
              onTapCell: (row, column) => _editCell(editor, row, column),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(8, 4, 8, 8 + MediaQuery.paddingOf(context).bottom),
          child: Row(
            children: [
              IconButton(
                tooltip: tr('Zoom out'),
                icon: const Icon(Icons.zoom_out),
                onPressed: () => setState(() => _zoom = (_zoom - 0.15).clamp(0.5, 2.0)),
              ),
              Text('${(_zoom * 100).round()}%',
                  style: Theme.of(context).textTheme.bodySmall),
              IconButton(
                tooltip: tr('Zoom in'),
                icon: const Icon(Icons.zoom_in),
                onPressed: () => setState(() => _zoom = (_zoom + 0.15).clamp(0.5, 2.0)),
              ),
              const Spacer(),
              Text('${XlsxEditor.columnName(_selCol)}${_selRow + 1}',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: editor.isDirty && !_saving ? _save : null,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined, size: 18),
                label: Text(tr('Save')),
              ),
            ],
          ),
        ),
      ],
    );
  }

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
          Expanded(
            child: Center(child: Text(tr('This sheet is empty'))),
          )
        else
          Expanded(child: _SheetGrid(sheet: sheet)),
        if (sheet.truncated)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Text(
              tr('Showing the first $maxRows rows and $maxColumns columns.'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  // ------------------------------------------------------------ document

  Widget _buildDocument(List<String> paragraphs) {
    if (paragraphs.isEmpty) {
      return Center(child: Text(tr('This document has no text inside')));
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
                Text(tr('Slide ${slide.number}'),
                    style: Theme.of(context)
                        .textTheme
                        .labelMedium
                        ?.copyWith(color: scheme.primary)),
                const SizedBox(height: 6),
                if (slide.lines.isEmpty)
                  Text(tr('No text on this slide'),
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

/// The editable grid: the same shape as the read-only one, but a tap picks a
/// cell and the zoom changes how much of the sheet fits.
class _EditGrid extends StatelessWidget {
  final List<List<String>> rows;
  final int columns;
  final double zoom;
  final (int, int) selected;
  final void Function(int row, int column) onTapCell;

  const _EditGrid({
    required this.rows,
    required this.columns,
    required this.zoom,
    required this.selected,
    required this.onTapCell,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cellWidth = 132.0 * zoom;
    final rowHeight = 40.0 * zoom;
    const gutter = 44.0;
    final cols = columns < 1 ? 1 : columns;
    final count = rows.isEmpty ? 1 : rows.length;
    return Scrollbar(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: gutter + cols * cellWidth,
          child: ListView.builder(
            itemCount: count,
            itemExtent: rowHeight,
            itemBuilder: (context, index) {
              final row = index < rows.length ? rows[index] : const <String>[];
              return Container(
                decoration: BoxDecoration(
                  border: Border(
                      bottom: BorderSide(color: scheme.outlineVariant, width: 0.5)),
                  color: index.isEven
                      ? scheme.surfaceContainerHighest.withValues(alpha: 0.25)
                      : null,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: gutter,
                      child: Text('${index + 1}',
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                    ),
                    for (var c = 0; c < cols; c++)
                      GestureDetector(
                        onTap: () => onTapCell(index, c),
                        child: Container(
                          width: cellWidth,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(
                            border: Border(
                                left: BorderSide(
                                    color: scheme.outlineVariant, width: 0.5)),
                            color: selected.$1 == index && selected.$2 == c
                                ? scheme.primary.withValues(alpha: 0.22)
                                : null,
                          ),
                          child: Text(
                            c < row.length ? row[c] : '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(fontSize: 14 * zoom.clamp(0.7, 1.4)),
                          ),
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
            Text(tr('The app cannot show this file'),
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(tr(message),
                style: TextStyle(color: scheme.onSurfaceVariant),
                textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onOpenElsewhere,
              icon: const Icon(Icons.open_in_new),
              label: Text(tr('Open with another app')),
            ),
          ],
        ),
      ),
    );
  }
}
