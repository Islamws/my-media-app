import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/private_files.dart';

void main() {
  test('an entry keeps where the file came from', () {
    final entry = PrivateEntry(
        '/data/app/private/1700000000000_holiday.jpg',
        '/storage/emulated/0/DCIM/holiday.jpg',
        DateTime(2026, 12, 13, 9, 30),
        2048);
    final back = PrivateEntry.fromJson(entry.toJson());
    expect(back.path, entry.path);
    expect(back.original, '/storage/emulated/0/DCIM/holiday.jpg');
    expect(back.bytes, 2048);
    expect(back.added, entry.added);
  });

  test('the stored name drops the timestamp prefix', () {
    final entry = PrivateEntry('/p/1700000000000_holiday.jpg', '', DateTime(2026), 1);
    expect(entry.name, 'holiday.jpg');
  });

  test('a name with no prefix is kept as it is', () {
    final entry = PrivateEntry('/p/notes.pdf', '', DateTime(2026), 1);
    expect(entry.name, 'notes.pdf');
  });
}
