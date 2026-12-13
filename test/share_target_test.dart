import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/file_manager_page.dart' show Kind;
import 'package:all_in_one/share_target.dart';

void main() {
  test('shared photos, videos and files each get their own folder', () {
    expect(shareFolderFor(Kind.image), '/storage/emulated/0/Pictures/All in One');
    expect(shareFolderFor(Kind.video), '/storage/emulated/0/Movies/All in One');
    expect(shareFolderFor(Kind.audio), '/storage/emulated/0/Music/All in One');
    expect(shareFolderFor(Kind.pdf), '/storage/emulated/0/Download/All in One');
    expect(shareFolderFor(Kind.archive), '/storage/emulated/0/Download/All in One');
    expect(shareFolderFor(Kind.other), '/storage/emulated/0/Download/All in One');
  });
}
