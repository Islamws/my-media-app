import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/settings_page.dart';

void main() {
  testWidgets('Settings shows every part, and search narrows it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 7000));
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    for (final g in ['General', 'Music', 'Photos', 'Video', 'Files', 'Data & help']) {
      expect(find.text(g), findsOneWidget, reason: g);
    }
    await tester.enterText(find.byType(TextField), 'backup');
    await tester.pump();
    expect(find.text('Backup'), findsOneWidget);
    expect(find.text('Music'), findsNothing);
  });

  test('the Report button switch lives in Data & help', () {
    final src = File('lib/settings_page.dart').readAsStringSync();
    final help = src.substring(src.indexOf("SettingsGroup('Data & help'"));
    expect(help, contains("'Report button'"));
    expect(RegExp("'Report button'").allMatches(src).length, 1);
  });
}
