import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/analytics/app_analytics.dart';
import '../../../core/network/api_error.dart';
import '../../../core/network/mushukistan_api.dart';
import '../../../core/network/publication_retry.dart';
import '../../../core/storage/token_store.dart';
import '../../../core/storage/token_store_provider.dart';
import '../presentation/forum_strings.dart';

/// Photos a topic may carry (the server enforces the same limit).
const forumTopicMaxPhotos = 3;
const forumTitleMaxLength = 120;
const forumBodyMaxLength = 5000;

/// The in-memory draft of a new topic, with its publication id (the
/// idempotency key), like the other create flows (docs/PUBLICATION_RELIABILITY.md).
final forumTopicDraftProvider =
    StateNotifierProvider<ForumTopicDraftController, ForumTopicDraftState>(
        (ref) {
  final controller = ForumTopicDraftController(
      ref.watch(mushukistanApiProvider),
      analytics: ref.watch(appAnalyticsProvider));
  final store = ref.watch(tokenStoreProvider);
  if (store is GuardedAuthTokenStore) {
    // A different account never inherits the previous account's draft.
    final changes = store.sessionChanges.listen((_) => controller.reset());
    ref.onDispose(changes.cancel);
  }
  return controller;
});

class ForumTopicDraftState {
  ForumTopicDraftState({
    String? publicationId,
    this.category,
    this.title = '',
    this.body = '',
    this.photos = const [],
    this.submitting = false,
    this.outcomeUnknown = false,
    this.completedUnavailable = false,
    this.errorMessage,
  }) : publicationId = publicationId ?? newPublicationKey();

  final String publicationId;
  final String? category;
  final String title;
  final String body;
  final List<LostPetPhotoUpload> photos;
  final bool submitting;
  final bool outcomeUnknown;
  final bool completedUnavailable;
  final String? errorMessage;

  bool get locked => submitting || outcomeUnknown || completedUnavailable;

  bool get hasDraft =>
      photos.isNotEmpty || title.trim().isNotEmpty || body.trim().isNotEmpty;

  ForumTopicDraftState copyWith({
    String? publicationId,
    String? category,
    String? title,
    String? body,
    List<LostPetPhotoUpload>? photos,
    bool? submitting,
    bool? outcomeUnknown,
    bool? completedUnavailable,
    String? errorMessage,
  }) {
    return ForumTopicDraftState(
      publicationId: publicationId ?? this.publicationId,
      category: category ?? this.category,
      title: title ?? this.title,
      body: body ?? this.body,
      photos: photos ?? this.photos,
      submitting: submitting ?? this.submitting,
      outcomeUnknown: outcomeUnknown ?? this.outcomeUnknown,
      completedUnavailable: completedUnavailable ?? this.completedUnavailable,
      errorMessage: errorMessage,
    );
  }
}

class ForumTopicDraftController extends StateNotifier<ForumTopicDraftState> {
  ForumTopicDraftController(this._api, {AppAnalytics? analytics})
      : _analytics = analytics ?? AppAnalytics.disabled(),
        super(ForumTopicDraftState());

  final MushukistanApi _api;
  final AppAnalytics _analytics;

  void setCategory(String value) {
    state = state.copyWith(category: value, errorMessage: null);
  }

  void setTitle(String value) => state = state.copyWith(title: value);

  void setBody(String value) => state = state.copyWith(body: value);

  void addPhotos(List<LostPetPhotoUpload> photos) {
    state = state.copyWith(
      photos: [...state.photos, ...photos].take(forumTopicMaxPhotos).toList(),
      errorMessage: null,
    );
  }

  void removePhotoAt(int index) {
    state = state.copyWith(photos: [...state.photos]..removeAt(index));
  }

  /// Publishes the draft with its publicationId. Returns the created topic, or
  /// null with [ForumTopicDraftState.errorMessage] set.
  Future<ForumTopicData?> submit({
    required String Function(MushukistanApiException error) describeError,
    required String fallbackError,
  }) async {
    final category = state.category;
    if (state.submitting || state.completedUnavailable || category == null) {
      return null;
    }
    final attemptId = state.publicationId;
    state = state.copyWith(submitting: true, errorMessage: null);
    try {
      final created = await _api.createForumTopic(
        publicationId: attemptId,
        category: category,
        title: state.title,
        body: state.body,
        photos: state.photos,
      );
      if (state.publicationId != attemptId) return null;
      state = state.copyWith(submitting: false, outcomeUnknown: false);
      return created;
    } on MushukistanApiException catch (error) {
      if (state.publicationId != attemptId) return null;
      _failed(error);
      state = state.copyWith(
        submitting: false,
        publicationId: publicationAllowsReplacement(error)
            ? newPublicationKey()
            : attemptId,
        outcomeUnknown: publicationOutcomeUncertain(error),
        completedUnavailable: publicationCompletedUnavailable(error),
        errorMessage: describeError(error),
      );
      return null;
    } catch (error) {
      if (state.publicationId != attemptId) return null;
      _failed(error);
      state = state.copyWith(submitting: false, errorMessage: fallbackError);
      return null;
    }
  }

  void _failed(Object error) => _analytics.track('post_publish_failed',
      {'post_type': 'forum_topic', 'reason': publishFailureReason(error)});

  /// Clears the draft; the next one gets a fresh publicationId.
  void reset() {
    state = ForumTopicDraftState();
  }
}

/// Error text for a failed topic publication: the forum's own rate-limit copy,
/// otherwise the shared publication wording.
///
/// The hourly cap says when the next topic can be published, from the server's
/// `Retry-After` (UX-14); without it, "try again later".
String forumPublicationError(
  ForumStrings forum,
  String Function(MushukistanApiException) shared,
  MushukistanApiException error, {
  DateTime Function() now = DateTime.now,
}) {
  if (error.code == 'FORUM_TOPIC_RATE_LIMITED') {
    final wait = error.serverRetryAfter;
    if (wait == null) return forum.get('rate_limited');
    return forum.rateLimitedUntil(now().add(wait));
  }
  return shared(error);
}
