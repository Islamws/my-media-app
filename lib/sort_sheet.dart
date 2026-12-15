import 'package:flutter/material.dart';

import 'sort_order.dart';
import 'glass_sheet.dart';

/// The one sort question, asked the same way in every grid.
Future<SortOrder?> showSortSheet(
  BuildContext context, {
  required SortOrder current,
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
                const Text('Sort by',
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
