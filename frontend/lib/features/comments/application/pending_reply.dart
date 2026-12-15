import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/pending_intent.dart';

/// A comment or reply a guest started before signing in (PLAN_BATCH3B §8): after sign-in the
/// discussion opens its field, focused, with the same reply target. Nothing is sent by itself.
class PendingReply {
  const PendingReply({
    required this.threadKey,
    required this.parentCommentId,
    required this.requestedAt,
  });

  /// Which discussion: `post:<id>`, `lost_pet:<id>`, `adoption_post:<id>`, `forum_topic:<id>`.
  final String threadKey;

  /// The comment being answered; null for a new comment.
  final String? parentCommentId;
  final DateTime requestedAt;
}

final pendingReplyProvider = StateProvider<PendingReply?>((ref) => null);

void rememberPendingReply(
    WidgetRef ref, String threadKey, String? parentCommentId) {
  ref.read(pendingReplyProvider.notifier).state = PendingReply(
    threadKey: threadKey,
    parentCommentId: parentCommentId,
    requestedAt: ref.read(pendingIntentClockProvider)(),
  );
}

/// The fresh pending reply for this discussion, once signed in; null otherwise.
PendingReply? pendingReplyFor(
  WidgetRef ref,
  String threadKey, {
  required bool authenticated,
}) {
  final pending = ref.watch(pendingReplyProvider);
  if (!authenticated || pending == null || pending.threadKey != threadKey) {
    return null;
  }
  final age =
      ref.read(pendingIntentClockProvider)().difference(pending.requestedAt);
  return age > pendingIntentLifetime ? null : pending;
}
