import 'dart:io';
import 'dart:ui' as ui;

import 'package:all_in_one/glass_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders the centred Photos menus to PNGs so the shape can be looked at.
void main() {
  Future<void> shot(WidgetTester tester, String name, List<Widget> rows,
      {Widget? header, double height = 2340}) async {
    if (!Directory('/downloads').existsSync()) return;
    tester.view.physicalSize = Size(1080, height);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    const key = Key('shot');
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Builder(
          builder: (context) => Scaffold(
            backgroundColor: const Color(0xFF101014),
            body: Center(
              child: TextButton(
                onPressed: () => showGlassMenu<void>(
                  context: context,
                  header: header,
                  builder: (ctx) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: rows,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('/downloads/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    expect(File('/downloads/$name.png').existsSync(), isTrue);
  }

  Widget row(String label, IconData icon, {String? detail, bool checked = false}) =>
      GlassMenuRow(
        icon: icon,
        label: label,
        detail: detail,
        checked: checked,
        onTap: () {},
      );

  testWidgets('photos page menu', (tester) async {
    await shot(tester, 'photos-menu', [
      row('Search', Icons.search),
      row('Sort', Icons.sort, detail: 'Newest first'),
      row('View', Icons.tune, detail: 'Grid · 45%'),
      row('Collage', Icons.auto_awesome_mosaic_outlined),
      const Divider(height: 1),
      row('Favourites', Icons.star_border),
      row('Private', Icons.lock_outline),
      row('Hidden', Icons.visibility_off_outlined),
      row('Show hidden', Icons.visibility_outlined),
      row('Rescan', Icons.refresh),
      const Divider(height: 1),
      row('Bin', Icons.delete_sweep_outlined),
      row('Storage', Icons.storage),
      row('Backup', Icons.save_alt),
      row('Restore', Icons.settings_backup_restore),
      row('Report', Icons.bug_report_outlined),
      row('Appearance', Icons.palette_outlined),
      row('About', Icons.info_outline),
    ]);
  });

  testWidgets('album menu', (tester) async {
    await shot(
      tester,
      'album-menu',
      [
        row('Sort', Icons.sort, detail: 'Newest first'),
        row('Bin', Icons.delete_sweep_outlined),
        row('View', Icons.tune, detail: 'Icon size 45% · Grid'),
        const Divider(height: 1),
        row('Pin', Icons.push_pin_outlined),
        row('Rename', Icons.drive_file_rename_outline),
        row('Copy', Icons.copy),
        row('Cut', Icons.drive_file_move_outline),
        row('Lock', Icons.fingerprint),
        row('Hide', Icons.visibility_off_outlined),
        row('Share', Icons.share),
        GlassMenuRow(
            icon: Icons.delete_outline,
            label: 'Delete',
            color: const Color(0xFFE06C6C),
            onTap: () {}),
      ],
      header: const ListTile(
        leading: Icon(Icons.photo_album, size: 40),
        title: Text('شركة تربة العمود - ALA-F-8',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('5 photos'),
      ),
    );
  });
}
