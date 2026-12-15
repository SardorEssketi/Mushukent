import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Dialogs the app opens on its own (the first sign-in language choice, the push permission
/// prompt, the nearby-alert consent, the lost-pet and rehoming follow-ups) open one at a time:
/// a second one waits until the first is closed instead of stacking on top of it (QA W3, P6).
/// Dialogs the user opens with a tap are not queued.
class AppDialogQueue {
  Future<void> _tail = Future<void>.value();
  var _depth = 0;

  /// True while a queued dialog is open or waiting.
  bool get isBusy => _depth > 0;

  /// Runs [show] after every earlier queued dialog has closed. [show] must check that its
  /// context is still mounted: the screen may have gone while it waited.
  Future<T> run<T>(Future<T> Function() show) {
    final result = Completer<T>();
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    _depth++;
    unawaited(previous.whenComplete(() async {
      try {
        result.complete(await show());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      } finally {
        _depth--;
        done.complete();
      }
    }));
    return result.future;
  }
}

final appDialogQueueProvider = Provider<AppDialogQueue>((ref) => AppDialogQueue());
