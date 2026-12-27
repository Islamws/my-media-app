import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/player_style.dart';

void main() {
  group('PlayerStyle.parse', () {
    test('round-trips every style name', () {
      for (final style in PlayerStyle.values) {
        expect(PlayerStyle.parse(style.name), style);
      }
    });

    test('unknown or missing names fall back to Liquid Glass', () {
      expect(PlayerStyle.parse(null), PlayerStyle.liquidGlass);
      expect(PlayerStyle.parse(''), PlayerStyle.liquidGlass);
      expect(PlayerStyle.parse('neon'), PlayerStyle.liquidGlass);
    });

    test('the colourful designs, classic and the five calm ones are offered', () {
      expect(PlayerStyle.values, hasLength(15));
      expect(PlayerStyle.values.map((s) => s.label),
          containsAll(['Liquid Glass', 'Halo', 'Editorial', 'Aurora', 'Classic',
            'Pure white', 'Pure black', 'Quiet centre', 'Paper', 'Soft grey',
            'App background', 'Dial', 'Boxy', 'Cassette', 'Spinning record']));
    });

    test('the calm looks are pure, the app background one too', () {
      expect(PlayerStyle.values.where((s) => s.isPure).map((s) => s.name),
          ['pureWhite', 'pureBlack', 'quietCentre', 'paper', 'softGrey', 'appBackground',
            'dial', 'boxy', 'cassette', 'ring']);
    });

    test('a saved name from before still reads', () {
      expect(PlayerStyle.parse('aurora'), PlayerStyle.aurora);
      expect(PlayerStyle.parse('paper'), PlayerStyle.paper);
    });
  });

  test('the app background look draws the app\'s own background', () {
    final page = File('lib/now_playing_page.dart').readAsStringSync();
    expect(page, contains('onAppBackground ? AppBackground(child: themed) : themed'));
    expect(page, contains('? Colors.transparent'));
  });

  group('PlayerStyleStore', () {
    test('defaults to Liquid Glass and switching notifies', () async {
      final store = PlayerStyleStore();
      expect(store.style, PlayerStyle.liquidGlass);
      var notified = 0;
      store.addListener(() => notified++);
      await store.set(PlayerStyle.halo);
      expect(store.style, PlayerStyle.halo);
      expect(notified, 1);
      // Setting the same style again is a no-op.
      await store.set(PlayerStyle.halo);
      expect(notified, 1);
    });
  });
}
