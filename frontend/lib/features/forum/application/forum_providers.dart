import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/mushukistan_api.dart';

/// Categories and the Telegram chat link, served by `GET /forum/meta`.
final forumMetaProvider = FutureProvider.autoDispose<ForumMetaData>((ref) {
  return ref.watch(mushukistanApiProvider).getForumMeta();
});

/// The category chip selected on the Forum screen; null is "All".
final forumCategoryFilterProvider = StateProvider<String?>((ref) => null);

/// The "Unanswered" toggle (UX-07); combines with the category.
final forumUnansweredFilterProvider = StateProvider<bool>((ref) => false);

/// The clock that decides whether the Forum list is stale (E2E-06); tests replace it.
final forumRefreshClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);

/// Topics loaded so far for one filter (pinned first, then by last activity;
/// the server decides the order).
class ForumTopicList {
  const ForumTopicList({
    required this.items,
    required this.nextCursor,
    this.loadingMore = false,
    this.loadMoreError,
    this.loadedAt,
  });

  final List<ForumTopicData> items;
  final String? nextCursor;
  final bool loadingMore;
  final Object? loadMoreError;

  /// When the first page was loaded.
  final DateTime? loadedAt;

  /// Older than [maxAge] (or never loaded): reload when the user comes back to the tab.
  bool isStale(DateTime now, {Duration maxAge = const Duration(seconds: 30)}) {
    final loaded = loadedAt;
    return loaded == null || now.difference(loaded) > maxAge;
  }

  bool get hasMore => nextCursor != null;

  ForumTopicList copyWith({
    List<ForumTopicData>? items,
    String? nextCursor,
    bool clearNextCursor = false,
    bool? loadingMore,
    Object? loadMoreError,
    bool clearLoadMoreError = false,
  }) {
    return ForumTopicList(
      items: items ?? this.items,
      nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
      loadingMore: loadingMore ?? this.loadingMore,
      loadMoreError:
          clearLoadMoreError ? null : (loadMoreError ?? this.loadMoreError),
      loadedAt: loadedAt,
    );
  }
}

/// The [forumTopicsProvider] key of the signed-in user's own topics (UX-01, "My posts" → Forum).
const forumMineListKey = '@mine';

const _unansweredSuffix = '@unanswered';

/// The [forumTopicsProvider] key of the Forum tab's list: a category ('' = all), optionally only
/// unanswered topics (UX-07).
String forumListKey(String? category, {bool unanswered = false}) =>
    '${category ?? ''}${unanswered ? _unansweredSuffix : ''}';

/// Cursor-paginated topic list, keyed by [forumListKey] or [forumMineListKey]. Refreshes
/// whenever a publication changes ([postMutationRevisionProvider]), so a new
/// reply, topic or deletion is reflected when the user comes back.
class ForumTopicsController
    extends AutoDisposeFamilyAsyncNotifier<ForumTopicList, String> {
  int _generation = 0;

  static const pageSize = 20;

  bool get _mine => arg == forumMineListKey;

  bool get _unanswered => arg.endsWith(_unansweredSuffix);

  String? get _category {
    if (_mine) return null;
    final category = _unanswered
        ? arg.substring(0, arg.length - _unansweredSuffix.length)
        : arg;
    return category.isEmpty ? null : category;
  }

  @override
  Future<ForumTopicList> build(String category) async {
    ref.watch(postMutationRevisionProvider);
    _generation++;
    ref.onDispose(() => _generation++);
    final page = await ref.watch(mushukistanApiProvider).listForumTopics(
        category: _category,
        limit: pageSize,
        mine: _mine,
        unanswered: _unanswered);
    return ForumTopicList(
      items: page.items,
      nextCursor: page.nextCursor,
      loadedAt: ref.read(forumRefreshClockProvider)(),
    );
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || current.loadingMore) return;
    final generation = _generation;
    state = AsyncData(
        current.copyWith(loadingMore: true, clearLoadMoreError: true));
    try {
      final page = await ref.read(mushukistanApiProvider).listForumTopics(
            category: _category,
            limit: pageSize,
            cursor: current.nextCursor,
            mine: _mine,
            unanswered: _unanswered,
          );
      if (generation != _generation) return;
      final known = {for (final item in current.items) item.id};
      state = AsyncData(ForumTopicList(
        items: [
          ...current.items,
          ...page.items.where((item) => !known.contains(item.id)),
        ],
        nextCursor: page.nextCursor,
        loadedAt: current.loadedAt,
      ));
    } catch (error) {
      if (generation != _generation) return;
      state =
          AsyncData(current.copyWith(loadingMore: false, loadMoreError: error));
    }
  }
}

final forumTopicsProvider = AsyncNotifierProvider.autoDispose
    .family<ForumTopicsController, ForumTopicList, String>(
  ForumTopicsController.new,
);

/// One topic. Not tied to [postMutationRevisionProvider]: a new reply must
/// not reload the page under the reply field; actions invalidate it instead.
final forumTopicProvider =
    FutureProvider.autoDispose.family<ForumTopicData, String>((ref, topicId) {
  return ref.watch(mushukistanApiProvider).getForumTopic(topicId);
});
