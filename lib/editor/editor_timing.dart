import 'dart:math' as math;

/// The source interval is half-open; the edited interval uses the same
/// endpoint pair and speed as the Android export specification.
int clipDurationMs(int start, int end, double speed) =>
    ((end - start) / speed).round();

int clipSourceMs(int start, int end, double speed, int local) =>
    (start + (local * speed).round()).clamp(start, math.max(start, end - 1));

int clipLocalMs(int start, int duration, double speed, int source) =>
    ((source - start) / speed).round().clamp(0, math.max(0, duration - 1));

int musicLoopMs(int start, int end) => math.max(0, end - start);

int musicSourceMs(int start, int end, int timeline) =>
    start + timeline % math.max(1, musicLoopMs(start, end));
