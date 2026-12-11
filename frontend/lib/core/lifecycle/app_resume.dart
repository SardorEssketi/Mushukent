import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Content shown before the app went to the background is revalidated after this long away.
const contentStaleAfter = Duration(minutes: 5);

/// A signed-in session is re-checked with the server after this long away.
const sessionStaleAfter = Duration(minutes: 30);

/// Monotonic time since an arbitrary start. Wall-clock changes (time zones, manual clock
/// changes, network time sync) do not affect it. Overridden with a fake clock in tests.
///
/// On some devices this clock does not advance while the device sleeps, so time away is also
/// measured with [wallClockProvider].
final monotonicClockProvider = Provider<Duration Function()>((ref) {
  final stopwatch = Stopwatch()..start();
  return () => stopwatch.elapsed;
});

/// The wall clock, which keeps running while the device sleeps. Overridden in tests.
final wallClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// One return to the foreground after the app was not visible.
@immutable
class AppResume {
  const AppResume({required this.sequence, required this.awayFor});

  /// Increases with every resume, so each one is a distinct event for listeners.
  final int sequence;

  /// How long the app was hidden or paused.
  final Duration awayFor;

  bool get contentIsStale => awayFor >= contentStaleAfter;
  bool get sessionIsStale => awayFor >= sessionStaleAfter;

  @override
  String toString() => 'AppResume(#$sequence, away $awayFor)';
}

/// Turns lifecycle changes into [AppResume] events.
///
/// Time away starts when the app stops being visible (hidden or paused), not when it is merely
/// inactive: a notification shade, a permission dialog or the app switcher must not count as
/// leaving. A resume without a preceding hide (or a repeated resume) emits nothing, so every
/// stay in the background produces exactly one event.
///
/// Time away is the longer of the monotonic and the wall-clock measurement: the monotonic clock
/// can stop during device sleep, and the wall clock can be moved back by the user or a time
/// sync (a negative wall-clock span is ignored). A wall clock moved forward can at worst make
/// content look stale early, which only causes an extra refresh.
class AppResumeController extends StateNotifier<AppResume?> {
  AppResumeController(this._now, {DateTime Function()? wallClock})
      : _wallClock = wallClock ?? DateTime.now,
        super(null);

  final Duration Function() _now;
  final DateTime Function() _wallClock;
  Duration? _hiddenAt;
  DateTime? _hiddenAtWall;
  int _sequence = 0;

  void handleLifecycle(AppLifecycleState lifecycle) {
    switch (lifecycle) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (_hiddenAt == null) {
          _hiddenAt = _now();
          _hiddenAtWall = _wallClock();
        }
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.resumed:
        final hiddenAt = _hiddenAt;
        if (hiddenAt == null) return;
        final hiddenAtWall = _hiddenAtWall;
        _hiddenAt = null;
        _hiddenAtWall = null;
        final monotonic = _now() - hiddenAt;
        final wall = hiddenAtWall == null
            ? Duration.zero
            : _wallClock().difference(hiddenAtWall);
        state = AppResume(
          sequence: ++_sequence,
          awayFor: wall > monotonic ? wall : monotonic,
        );
    }
  }
}

final appResumeProvider =
    StateNotifierProvider<AppResumeController, AppResume?>((ref) {
  return AppResumeController(
    ref.watch(monotonicClockProvider),
    wallClock: ref.watch(wallClockProvider),
  );
});

/// Runs [onStale] once when the app comes back after at least [contentStaleAfter] away. Call
/// from a widget's build, like `ref.listen`; the callback runs outside the build.
void listenForStaleResume(WidgetRef ref, VoidCallback onStale) {
  ref.listen<AppResume?>(appResumeProvider, (previous, next) {
    if (next == null || next.sequence == previous?.sequence) return;
    if (next.contentIsStale) onStale();
  });
}
