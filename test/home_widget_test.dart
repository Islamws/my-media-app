import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/home_widget.dart';
import 'package:all_in_one/recent_media.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a recent item survives a round trip to JSON', () {
    const item = RecentMedia('song', 'Cairo Nights', 'Amr Diab', '/music/nights.mp3');
    final back = RecentMedia.fromJson(item.toJson());
    expect(back.kind, 'song');
    expect(back.title, 'Cairo Nights');
    expect(back.subtitle, 'Amr Diab');
    expect(back.path, '/music/nights.mp3');
  });

  test('a missing field falls back instead of throwing', () {
    final back = RecentMedia.fromJson({'title': 'Video'});
    expect(back.kind, 'file');
    expect(back.path, '');
    expect(back.subtitle, '');
  });

  test('pushing to the widget does not throw when the phone has no widget', () async {
    await pushHomeWidget(const [
      RecentMedia('video', 'Trip', '', '/videos/trip.mp4')
    ]);
  });
}
