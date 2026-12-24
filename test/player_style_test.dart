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

    test('the four new designs plus classic are all offered', () {
      expect(PlayerStyle.values, hasLength(5));
      expect(PlayerStyle.values.map((s) => s.label),
          containsAll(['Liquid Glass', 'Halo', 'Editorial', 'Aurora', 'Classic']));
    });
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
