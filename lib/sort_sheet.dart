import 'package:flutter/material.dart';

import 'sort_order.dart';
import 'glass_sheet.dart';
import 'app_language.dart' show tr;

/// The one sort question, asked the same way in every grid. [asMenu] asks it as
/// a menu gathered in the middle of the screen, the way Photos asks it.
Future<SortOrder?> showSortSheet(
  BuildContext context, {
  required SortOrder current,
  bool asMenu = false,
  List<SortOrder> options = const [
    SortOrder.nameNatural,
    SortOrder.newest,
    SortOrder.oldest,
    SortOrder.largest,
    SortOrder.smallest,
    SortOrder.longest,
  ],
}) {
  final scheme = Theme.of(context).colorScheme;
  if (asMenu) {
    return showGlassMenu<SortOrder>(
      context: context,
      title: tr('Sort'),
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final o in options)
            GlassMenuRow(
              label: sortLabel(o),
              checked: o == current,
              onTap: () => Navigator.pop(ctx, o),
            ),
        ],
      ),
    );
  }
  return showGlassSheet<SortOrder>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(children: [
                Icon(Icons.sort, size: 20, color: scheme.primary),
                const SizedBox(width: 10),
                Text(tr('Sort by'),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ]),
            ),
            for (final o in options)
              ListTile(
                title: Text(sortLabel(o)),
                trailing: o == current ? Icon(Icons.check, color: scheme.primary) : null,
                onTap: () => Navigator.pop(ctx, o),
              ),
          ],
        ),
      ),
    ),
  );
}
