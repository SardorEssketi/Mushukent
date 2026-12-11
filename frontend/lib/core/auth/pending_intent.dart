import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What a guest asked to do before signing in is finished after it (PLAN_BATCH3B 0.4, §8), unless
/// this much time has passed: by then it is no longer what the user is doing. Intents are kept in
/// memory only and dropped when an account signs out or another signs in.
const pendingIntentLifetime = Duration(minutes: 10);

/// The clock of [pendingIntentLifetime]; tests replace it.
final pendingIntentClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);
