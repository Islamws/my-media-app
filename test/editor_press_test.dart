import 'package:all_in_one/editor/editor_play_guard.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pressing play has to do something every time: play, pause, play again, and
/// a double press must end up playing, not cancel itself out.

/// A stand-in for the player that keeps its own state, the way the real engine
/// does, so the test checks behaviour and not a flag.
class FakeEngine {
  bool playing = false;
  int plays = 0;
  int pauses = 0;
  Future<void> play() async {
    plays++;
    playing = true;
  }

  Future<void> pause() async {
    pauses++;
    playing = false;
  }
}

Future<void> press(FakeEngine engine, {required bool appPlaying}) =>
    pressPreview(
      decide: () => previewPress(appPlaying: appPlaying, enginePlaying: engine.playing),
      play: engine.play,
      pause: engine.pause,
    );

void main() {
  test('play, pause, play again each act', () async {
    final engine = FakeEngine();

    await press(engine, appPlaying: false);
    expect(engine.playing, isTrue, reason: 'the first press plays');
    expect(engine.plays, 1);

    await press(engine, appPlaying: true);
    expect(engine.playing, isFalse, reason: 'the second press pauses');
    expect(engine.pauses, 1);

    await press(engine, appPlaying: false);
    expect(engine.playing, isTrue, reason: 'pause then play resumes');
    expect(engine.plays, 2);
  });

  test('pressing play twice in a row still ends up playing', () async {
    final engine = FakeEngine();
    await press(engine, appPlaying: false);
    await press(engine, appPlaying: false);
    expect(engine.playing, isTrue);
    expect(engine.pauses, 0, reason: 'the second press never pauses');
  });

  test('a press never does nothing when the app flag disagrees', () async {
    final engine = FakeEngine(); // engine paused, app thinks it is playing
    await press(engine, appPlaying: true);
    expect(engine.playing, isTrue,
        reason: 'the engine decides, so the press plays instead of no-oping');
  });

  test('pressing pause twice does not restart playback', () async {
    final engine = FakeEngine();
    await press(engine, appPlaying: false); // playing
    await press(engine, appPlaying: true); // paused
    await press(engine, appPlaying: false); // plays again
    expect(engine.playing, isTrue);
    expect(engine.plays, 2);
    expect(engine.pauses, 1);
  });
}
