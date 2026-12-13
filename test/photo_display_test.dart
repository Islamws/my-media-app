import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/photo_display.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('HEIC and HEIF need the phone to decode them', () {
    expect(needsDisplayCopy('/photos/IMG_0001.HEIC'), isTrue);
    expect(needsDisplayCopy('/photos/IMG_0001.heif'), isTrue);
  });

  test('ordinary photos are drawn as they are', () {
    expect(needsDisplayCopy('/photos/IMG_0001.jpg'), isFalse);
    expect(needsDisplayCopy('/photos/IMG_0001.png'), isFalse);
    expect(needsDisplayCopy('/photos/no-extension'), isFalse);
  });

  test('a normal photo is handed back unchanged, with no conversion', () async {
    expect(await displayCopyOf('/photos/a.jpg'), '/photos/a.jpg');
  });

  test('a missing HEIC gives nothing rather than a broken tile', () async {
    expect(await displayCopyOf('/photos/missing.heic'), isNull);
  });
}
