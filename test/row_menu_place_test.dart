import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/glass_sheet.dart';

void main() {
  const screen = Size(400, 800);

  test('a row near the top: the menu hangs under its dots, right edges lined up', () {
    const dots = Rect.fromLTWH(340, 100, 48, 48);
    final (align, margin) = menuBesideButton(dots, screen);
    expect(align, Alignment.topRight);
    expect(margin.top, dots.bottom);
    expect(margin.right, screen.width - dots.right + 4);
  });

  test('a row near the bottom: the menu sits above its dots', () {
    const dots = Rect.fromLTWH(340, 600, 48, 48);
    final (align, margin) = menuBesideButton(dots, screen);
    expect(align, Alignment.bottomRight);
    expect(margin.bottom, screen.height - dots.top);
  });

  test('the Files row dots open the menu beside them, a hold still centres it', () {
    final src = File('lib/file_manager_page.dart').readAsStringSync();
    expect(src, contains('_itemMenu(e, from: _rectOf(dots))'));
    expect(src, contains('onLongPress: () => _itemMenu(d)'));
  });
}
