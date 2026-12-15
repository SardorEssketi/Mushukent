import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/navigation/app_dialog_queue.dart';

void main() {
  test('queued dialogs open one at a time, in order (QA W3)', () async {
    final queue = AppDialogQueue();
    final events = <String>[];
    final firstClosed = Completer<void>();

    final first = queue.run(() async {
      events.add('first open');
      await firstClosed.future;
      events.add('first closed');
      return 1;
    });
    final second = queue.run(() async {
      events.add('second open');
      return 2;
    });
    await Future<void>.delayed(Duration.zero);
    expect(events, ['first open']);
    expect(queue.isBusy, isTrue);

    firstClosed.complete();
    expect(await first, 1);
    expect(await second, 2);
    expect(events, ['first open', 'first closed', 'second open']);
    expect(queue.isBusy, isFalse);
  });

  test('a failing dialog does not block the next one', () async {
    final queue = AppDialogQueue();
    final failed = queue.run<int>(() async => throw StateError('gone'));
    final next = queue.run(() async => 'shown');
    await expectLater(failed, throwsStateError);
    expect(await next, 'shown');
  });
}
