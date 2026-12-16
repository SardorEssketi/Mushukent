import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../notifications/presentation/notification_center_screen.dart';

import '../../../../core/lifecycle/app_resume.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/navigation/tab_actions.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/share/content_share.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_empty_state.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/brand_header.dart';
import '../../../../core/widgets/busy_retry_action.dart';
import '../../../../core/widgets/edge_fade.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../auth/presentation/screens/session_unavailable_screen.dart';
import '../../../leaderboards/presentation/screens/leaderboard_screen.dart';
import '../../../map/application/map_viewport.dart';
import '../../../posts/application/post_view_recorder.dart';
import '../../../posts/application/saved_posts.dart';
import '../../../profile/presentation/screens/profile_screen.dart';
import '../../../profile/application/friends.dart';
import '../../application/feed_intro.dart';
import '../widgets/feed_card_menu.dart';
import '../widgets/feed_card_parts.dart';
import '../widgets/seen_on_screen.dart';
import '../../../../core/localization/language_picker_button.dart';
import '../../application/pending_like.dart';
import '../../../likes/application/like_state.dart';
import '../../../likes/presentation/like_toggle.dart';

// The cat-post like state moved to the likes feature; kept importable from here.
export '../../../likes/application/like_state.dart'
    show postLikeOverridesProvider, setPostLikeOverride;

final feedModeProvider = StateProvider<String>((ref) => 'recent');

final feedPopularPeriodProvider = StateProvider<String>((ref) => 'day');
const _pageSize = 30;
String _feedKey(String mode, String period, String? userId) =>
    '$mode:${mode == 'popular' ? period : ''}:${userId ?? 'guest'}';

Future<ApiPage<FeedItem>> _fetchFeedPage(
  MushukistanApi api, {
  required String mode,
  required String period,
  required bool includeViewerContext,
  String? cursor,
}) {
  if (mode == 'lost_pets') {
    return api.listLostPets(limit: _pageSize, cursor: cursor);
  }
  if (mode == 'adoption') {
    return api.listAdoptionPosts(limit: _pageSize, cursor: cursor);
  }
  return api.listFeed(
    // A guest never asks for the Friends feed (the server answers 401).
    filter: mode == 'friends' && !includeViewerContext ? 'recent' : mode,
    popularPeriod: mode == 'popular' ? period : null,
    limit: _pageSize,
    cursor: cursor,
    includeViewerContext: includeViewerContext,
  );
}

final feedPostsProvider = FutureProvider.autoDispose<ApiPage<FeedItem>>((
  ref,
) async {
  ref.watch(postMutationRevisionProvider);
  final api = ref.watch(mushukistanApiProvider);
  final includeViewerContext = ref.watch(
    authControllerProvider.select((state) => state.isAuthenticated),
  );
  final selected = ref.watch(feedModeProvider);
  // The Friends feed is for signed-in users only (the server answers 401).
  final mode =
      selected == 'friends' && !includeViewerContext ? 'recent' : selected;
  if (mode == 'friends') ref.watch(friendshipRevisionProvider);
  final period =
      mode == 'popular' ? ref.watch(feedPopularPeriodProvider) : 'day';
  return _fetchFeedPage(
    api,
    mode: mode,
    period: period,
    includeViewerContext: includeViewerContext,
  );
});

List<FeedItem> _applyPostMutations(
  List<FeedItem> items, {
  required Map<String, LostPetData> overrides,
  required Set<String> deletedIds,
  required Set<String> resolvedIds,
  required Map<String, AdoptionPostData> adoptionOverrides,
  required Set<String> deletedAdoptionIds,
  required Set<String> resolvedAdoptionIds,
}) {
  final result = <FeedItem>[];
  for (final item in items) {
    if (item is AdoptionPostData) {
      if (deletedAdoptionIds.contains(item.id) ||
          resolvedAdoptionIds.contains(item.id)) {
        continue;
      }
      final updated = adoptionOverrides[item.id] ?? item;
      if (!updated.isResolved) result.add(updated);
    } else if (item is LostPetData) {
      if (deletedIds.contains(item.id) || resolvedIds.contains(item.id)) {
        continue;
      }
      final updated = overrides[item.id] ?? item;
      if (!updated.isResolved) result.add(updated);
    } else {
      result.add(item);
    }
  }
  return result;
}

List<FeedItem> _deduplicate(List<FeedItem> items) {
  final seen = <String>{};
  return [
    for (final item in items)
      if (seen.add('${item.itemType}:${item.id}')) item,
  ];
}

bool _samePageIdentity(ApiPage<FeedItem>? previous, ApiPage<FeedItem> next) {
  if (previous == null ||
      previous.nextCursor != next.nextCursor ||
      previous.items.length != next.items.length) {
    return false;
  }
  for (var index = 0; index < next.items.length; index++) {
    final before = previous.items[index];
    final after = next.items[index];
    if (before.itemType != after.itemType || before.id != after.id) {
      return false;
    }
  }
  return true;
}

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  final ScrollController _scrollController = ScrollController();
  String _activeKey = '';
  int _generation = 0;
  ApiPage<FeedItem>? _firstPage;
  ApiPage<FeedItem>? _observedFirstPage;
  final List<FeedItem> _laterItems = [];
  final Set<String> _requestedCursors = {};
  String? _nextCursor;
  bool _loadingMore = false;
  bool _pageError = false;
  Object? _pageErrorObject;
  bool _replaceOnNextPage = false;

  /// A guest signed in over the Feed: the next first page only refreshes the viewer's view of
  /// the posts already shown (liked, saved), so the list and its position stay (PLAN_BATCH3B 0.4).
  bool _mergeNextFirstPage = false;
  bool _hasNewPosts = false;
  bool _resumeCheckInFlight = false;

  /// Within this distance of the top the reader sees the newest posts, so a refresh there
  /// does not move anything they are reading.
  static const _nearTopOffset = 48.0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_checkLoadMore);
    _viewRecorder = ref.read(postViewRecorderProvider);
  }

  /// Receives feed cards seen on screen. What is queued is sent when the Feed
  /// closes, so no view waits on a timer after the Feed is gone.
  late PostViewRecorder _viewRecorder;

  void _markSeen(FeedItem item) {
    _viewRecorder = ref.read(postViewRecorderProvider);
    _viewRecorder.markSeen(_viewCollection(item), item.id);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    unawaited(_viewRecorder.flush());
    super.dispose();
  }

  void _resetForView(String key) {
    _activeKey = key;
    _generation++;
    _firstPage = null;
    _observedFirstPage = null;
    _laterItems.clear();
    _requestedCursors.clear();
    _nextCursor = null;
    _loadingMore = false;
    _pageError = false;
    _replaceOnNextPage = false;
    _hasNewPosts = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (position.hasContentDimensions) {
        _scrollController.jumpTo(0);
      } else {
        // Not laid out yet (a page opened on top in the same frame, as after sign-in): only
        // the offset needs resetting.
        position.correctPixels(0);
      }
    });
  }

  /// Signed in over a guest view of the same list: keep it instead of starting over.
  bool _signedInOverGuestView(String key) {
    const guest = 'guest';
    return _firstPage != null &&
        _activeKey.endsWith(':$guest') &&
        !key.endsWith(':$guest') &&
        key.startsWith(
            _activeKey.substring(0, _activeKey.length - guest.length));
  }

  void _adoptSignedInViewer(String key) {
    _activeKey = key;
    _mergeNextFirstPage = true;
    _hasNewPosts = false;
  }

  void _acceptFirstPage(ApiPage<FeedItem> page) {
    final shown = _firstPage;
    if (_mergeNextFirstPage && shown != null) {
      _mergeNextFirstPage = false;
      final fresh = {
        for (final item in page.items) '${item.itemType}:${item.id}': item,
      };
      FeedItem update(FeedItem item) =>
          fresh['${item.itemType}:${item.id}'] ?? item;
      _firstPage = ApiPage(
        items: [for (final item in shown.items) update(item)],
        nextCursor: shown.nextCursor,
        limit: shown.limit,
      );
      for (var index = 0; index < _laterItems.length; index++) {
        _laterItems[index] = update(_laterItems[index]);
      }
      _observedFirstPage = page;
      return;
    }
    if (_replaceOnNextPage || !_samePageIdentity(_firstPage, page)) {
      _laterItems.clear();
      _requestedCursors.clear();
      _nextCursor = page.nextCursor;
      _pageError = false;
    }
    _firstPage = page;
    _observedFirstPage = page;
    _replaceOnNextPage = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _reconcileActiveIds(page.items);
        _checkLoadMore();
      }
    });
  }

  void _reconcileActiveIds(List<FeedItem> items) {
    final activeLostPets =
        items.whereType<LostPetData>().map((item) => item.id).toSet();
    final activeAdoptions =
        items.whereType<AdoptionPostData>().map((item) => item.id).toSet();
    if (activeLostPets.isNotEmpty) {
      final previous = ref.read(resolvedLostPetIdsProvider);
      if (previous.any(activeLostPets.contains)) {
        ref.read(resolvedLostPetIdsProvider.notifier).state =
            previous.difference(activeLostPets);
      }
    }
    if (activeAdoptions.isNotEmpty) {
      final previous = ref.read(resolvedAdoptionIdsProvider);
      if (previous.any(activeAdoptions.contains)) {
        ref.read(resolvedAdoptionIdsProvider.notifier).state =
            previous.difference(activeAdoptions);
      }
    }
  }

  void _checkLoadMore() {
    if (!_scrollController.hasClients ||
        // Not laid out yet (hidden under a page opened in the same frame); scrolling re-checks.
        !_scrollController.position.hasContentDimensions ||
        _scrollController.position.extentAfter >= 700 ||
        _nextCursor == null ||
        _loadingMore ||
        _replaceOnNextPage ||
        _pageError) {
      return;
    }
    _loadMore();
  }

  Future<void> _loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null ||
        _loadingMore ||
        _replaceOnNextPage ||
        _requestedCursors.contains(cursor)) {
      return;
    }
    _requestedCursors.add(cursor);
    final generation = _generation;
    final mode = ref.read(feedModeProvider);
    final period = ref.read(feedPopularPeriodProvider);
    final userId = ref.read(currentUserProvider)?.id;
    final authenticated = userId != null;
    setState(() {
      _loadingMore = true;
      _pageError = false;
    });
    try {
      final page = await _fetchFeedPage(
        ref.read(mushukistanApiProvider),
        mode: mode,
        period: period,
        includeViewerContext: authenticated,
        cursor: cursor,
      );
      if (!mounted ||
          generation != _generation ||
          userId != ref.read(currentUserProvider)?.id) {
        return;
      }
      setState(() {
        _laterItems.addAll(page.items);
        final next = page.nextCursor;
        _nextCursor =
            next == cursor || (next != null && _requestedCursors.contains(next))
                ? null
                : next;
        _loadingMore = false;
      });
      _reconcileActiveIds(page.items);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkLoadMore();
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      _requestedCursors.remove(cursor);
      setState(() {
        _loadingMore = false;
        _pageError = true;
        _pageErrorObject = error;
      });
    }
  }

  /// Replaces the first page. The current posts stay on screen until the new ones arrive.
  /// [quiet] (background revalidation) keeps a failure silent: the posts already shown stay.
  Future<void> _refresh({bool quiet = false}) async {
    setState(() {
      _generation++;
      _replaceOnNextPage = true;
      _loadingMore = false;
      _pageError = false;
      _hasNewPosts = false;
    });
    try {
      final refreshed = ref.refresh(feedPostsProvider.future);
      await refreshed;
    } catch (error) {
      if (!mounted) return;
      _replaceOnNextPage = false;
      if (quiet) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ref.read(appStringsProvider).loadFailed(error)),
        ),
      );
    }
  }

  bool get _nearTop =>
      !_scrollController.hasClients ||
      _scrollController.offset <= _nearTopOffset;

  /// Back after a long time away. At the top the newest posts are what the reader sees, so
  /// they are replaced quietly. Further down nothing moves: the first page is only checked, and
  /// a "New posts" button is offered when it starts with something not in the list yet.
  /// One check at a time; a failure (offline, timeout) keeps what is shown and stays silent.
  Future<void> _revalidateAfterResume() async {
    if (_resumeCheckInFlight || _firstPage == null || _replaceOnNextPage) {
      return;
    }
    _resumeCheckInFlight = true;
    try {
      if (_nearTop) {
        await _refresh(quiet: true);
        return;
      }
      final generation = _generation;
      final viewKey = _activeKey;
      final mode = ref.read(feedModeProvider);
      final page = await _fetchFeedPage(
        ref.read(mushukistanApiProvider),
        mode: mode,
        period: mode == 'popular' ? ref.read(feedPopularPeriodProvider) : 'day',
        includeViewerContext: ref.read(currentUserProvider) != null,
      );
      if (!mounted || generation != _generation || viewKey != _activeKey) {
        return;
      }
      final known = {
        for (final item in [...?_firstPage?.items, ..._laterItems])
          '${item.itemType}:${item.id}',
      };
      final newest = page.items.isEmpty ? null : page.items.first;
      final hasNew =
          newest != null && !known.contains('${newest.itemType}:${newest.id}');
      if (hasNew != _hasNewPosts) setState(() => _hasNewPosts = hasNew);
    } catch (_) {
      // Offline or slow network: keep the posts on screen; pull-to-refresh still works.
    } finally {
      _resumeCheckInFlight = false;
    }
  }

  Future<void> _showNewPosts() async {
    setState(() => _hasNewPosts = false);
    if (_scrollController.hasClients) {
      await _scrollController.animateTo(
        _scrollController.position.minScrollExtent,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    listenForStaleResume(ref, () => unawaited(_revalidateAfterResume()));
    ref.listen<int>(feedScrollToTopRequestsProvider, (previous, next) {
      if (previous == null || previous == next) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.animateTo(
          _scrollController.position.minScrollExtent,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      });
    });
    final selectedMode = ref.watch(feedModeProvider);
    final period = ref.watch(feedPopularPeriodProvider);
    final userId = ref.watch(currentUserProvider)?.id;
    final authenticated = userId != null;
    // Signed out on the Friends feed: back to Recent, which the provider
    // already loads.
    final mode =
        selectedMode == 'friends' && !authenticated ? 'recent' : selectedMode;
    if (mode != selectedMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final notifier = ref.read(feedModeProvider.notifier);
        if (notifier.state == 'friends' &&
            ref.read(currentUserProvider) == null) {
          notifier.state = 'recent';
        }
      });
    }
    // Until the startup session check answers, the viewer is neither signed in nor a guest.
    final sessionResolving = ref.watch(
      authControllerProvider.select((state) => state.isResolving),
    );
    // A stored session the server could not confirm is not a signed-out guest.
    final sessionUnconfirmed = ref.watch(
      authControllerProvider.select((state) => state.hasUnconfirmedSession),
    );
    final key = _feedKey(mode, period, userId);
    final pageAsync = ref.watch(feedPostsProvider);
    final strings = ref.watch(appStringsProvider);

    if (_activeKey != key) {
      if (_signedInOverGuestView(key)) {
        _adoptSignedInViewer(key);
      } else {
        _resetForView(key);
      }
    }
    // An error keeps the provider's previous value, which may belong to the
    // category shown before the filter changed: never adopt it. Data already
    // accepted for this view stays in _firstPage, so a failed refresh of the
    // same category still shows its posts.
    final received = pageAsync.isLoading || pageAsync.hasError
        ? null
        : pageAsync.valueOrNull;
    if (received != null && !identical(received, _observedFirstPage)) {
      _acceptFirstPage(received);
    }
    final items = _deduplicate(
      _applyPostMutations(
        [...?_firstPage?.items, ..._laterItems],
        overrides: pageAsync.isLoading || pageAsync.hasError || _pageError
            ? ref.watch(lostPetMutationOverridesProvider)
            : const {},
        deletedIds: ref.watch(deletedLostPetIdsProvider),
        resolvedIds: ref.watch(resolvedLostPetIdsProvider),
        adoptionOverrides:
            pageAsync.isLoading || pageAsync.hasError || _pageError
                ? ref.watch(adoptionMutationOverridesProvider)
                : const {},
        deletedAdoptionIds: ref.watch(deletedAdoptionIdsProvider),
        resolvedAdoptionIds: ref.watch(resolvedAdoptionIdsProvider),
      ),
    );

    final gutter = feedGutter(context);
    // Cards sit on the oat board: 12px of board on each side on phones, the
    // shared gutter beside the rail.
    final postGutter = feedIsFullBleed(context) ? feedBoardGutter : gutter;
    final board = AppColors.of(context).board;

    return Scaffold(
      backgroundColor: board,
      appBar: AppBar(
        backgroundColor: board,
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        // The header row shares the feed column so the title and actions
        // line up with the cards on tablet and web.
        title: AppContentWidth(
          maxWidth: AppWidths.readable,
          alignment: Alignment.center,
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: gutter,
              // Icon and text buttons already carry ~12px of inner padding.
              end: math.max(0, gutter - AppSpacing.md),
            ),
            child: Row(
              children: [
                const Expanded(child: _FeedHeaderTitle()),
                const LeaderboardHeaderButton(),
                if (authenticated) const _FeedNotificationBell(),
                if (!authenticated && sessionResolving)
                  const _FeedHeaderSessionPending(),
                // Guests have no Settings page: the language switch lives here.
                if (!authenticated && !sessionResolving && !sessionUnconfirmed)
                  const LanguagePickerButton(),
                if (!authenticated && !sessionResolving && !sessionUnconfirmed)
                  TextButton(
                    onPressed: () => context.push('/login'),
                    child: Text(strings.login),
                  ),
              ],
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _refresh,
            child: AppContentWidth(
              maxWidth: AppWidths.readable,
              child: CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _FeedFilterBar(
                            selectedMode: mode,
                            showFriends: authenticated,
                            strings: strings,
                            gutter: gutter,
                            onSelected: (value) => ref
                                .read(feedModeProvider.notifier)
                                .state = value,
                          ),
                          if (mode == 'popular')
                            _PopularPeriodBar(
                              selectedPeriod: period,
                              strings: strings,
                              gutter: gutter,
                              onSelected: (value) => ref
                                  .read(
                                    feedPopularPeriodProvider.notifier,
                                  )
                                  .state = value,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (sessionUnconfirmed)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          0,
                          gutter,
                          AppSpacing.md,
                        ),
                        child: const SessionUnavailableBanner(),
                      ),
                    )
                  else if (ref.watch(feedIntroDismissedProvider) == false)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          0,
                          gutter,
                          AppSpacing.md,
                        ),
                        child: _FeedIntroCard(
                          strings: strings,
                          showSignUp: !authenticated && !sessionResolving,
                          onClose: () => ref
                              .read(feedIntroDismissedProvider.notifier)
                              .dismiss(),
                        ),
                      ),
                    ),
                  if (_firstPage == null && pageAsync.isLoading)
                    SliverToBoxAdapter(child: _FeedLoading(gutter: gutter))
                  else if (_firstPage == null && pageAsync.hasError)
                    SliverToBoxAdapter(
                      child: AppStatePanel(
                        icon: Icons.error_outline,
                        title: strings.loadFailed(pageAsync.error),
                        // Busy (429/503): counts down and retries by itself (FIX-7).
                        action: BusyRetryAction(
                          error: pageAsync.error,
                          filled: true,
                          onRetry: () => ref.invalidate(feedPostsProvider),
                          retryLabel: strings.retry,
                          busyLabel: strings.busyRetryingIn,
                        ),
                      ),
                    )
                  else if (items.isEmpty)
                    SliverToBoxAdapter(
                      child: AppEmptyState(
                        icon: Icons.dynamic_feed_outlined,
                        // No mascot next to lost or help lists; the feed
                        // header keeps the screen's stickers.
                        playful: mode != 'lost_pets' && mode != 'needs_help',
                        stickers: false,
                        title: strings.feedEmptyTitle(mode),
                        message: strings.feedEmptyMessage(mode),
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: items.length,
                      itemBuilder: (context, index) => Padding(
                        key: ValueKey(
                          '${items[index].itemType}:${items[index].id}',
                        ),
                        padding: EdgeInsets.fromLTRB(
                          postGutter,
                          0,
                          postGutter,
                          14,
                        ),
                        child: SeenOnScreen(
                          onSeen: () => _markSeen(items[index]),
                          child: _FeedItemCard(
                            item: items[index],
                            strings: strings,
                          ),
                        ),
                      ),
                    ),
                  if (_loadingMore)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(AppSpacing.lg),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ),
                  if (_pageError)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          0,
                          gutter,
                          AppSpacing.xl,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                strings.loadFailed(_pageErrorObject),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      color:
                                          AppColors.of(context).bodyText,
                                    ),
                              ),
                            ),
                            BusyRetryAction(
                              error: _pageErrorObject,
                              onRetry: _loadMore,
                              retryLabel: strings.retry,
                              busyLabel: strings.busyRetryingIn,
                            ),
                          ],
                        ),
                      ),
                    ),
                  // Every page is loaded: say so instead of just stopping.
                  if (_firstPage != null &&
                      items.isNotEmpty &&
                      _nextCursor == null &&
                      !_loadingMore &&
                      !_pageError &&
                      !_replaceOnNextPage &&
                      !pageAsync.isLoading)
                    SliverToBoxAdapter(
                      child: Padding(
                        key: const ValueKey('feed-end-of-list'),
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          AppSpacing.sm,
                          gutter,
                          AppSpacing.lg,
                        ),
                        child: Text(
                          strings.noMorePosts,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.md),
                  ),
                ],
              ),
            ),
          ),
          if (_hasNewPosts)
            Positioned(
              top: AppSpacing.sm,
              left: 0,
              right: 0,
              child: Center(
                child: _NewPostsButton(
                  label: strings.newPosts,
                  onPressed: _showNewPosts,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Floating "New posts" button over the list; the list itself is left where it is.
class _NewPostsButton extends StatelessWidget {
  const _NewPostsButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      key: const ValueKey('feed-new-posts'),
      onPressed: onPressed,
      icon: const Icon(Icons.arrow_upward_rounded, size: 18),
      label: Text(label),
      style: AppButtonStyles.small(context),
    );
  }
}

/// Holds the header action slot while the startup session check runs: no sign-in button and no
/// account controls until the answer is known. Same footprint as the notification bell, so the
/// header does not shift when the bell replaces it.
class _FeedHeaderSessionPending extends ConsumerWidget {
  const _FeedHeaderSessionPending();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return Semantics(
      key: const ValueKey('feed-header-session-pending'),
      label: strings.restoringSession,
      child: SizedBox.square(
        dimension: kMinInteractiveDimension,
        child: Center(
          child: SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// The header bell. Its unread badge is the accent fill with ink on top (the
/// "new" mark of the design); the bell itself, its name and its unread logic
/// are the shared [NotificationBell].
class _FeedNotificationBell extends StatelessWidget {
  const _FeedNotificationBell();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return BadgeTheme(
      data: BadgeTheme.of(context).copyWith(
        backgroundColor: colors.accent,
        textColor: colors.onAccent,
      ),
      child: const NotificationBell(),
    );
  }
}

/// Compact Feed heading. Phones show the Mushukistan wordmark (no other
/// branding is visible there); tablet and web already show it in the
/// navigation rail, so the heading names the section instead.
class _FeedHeaderTitle extends ConsumerWidget {
  const _FeedHeaderTitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final withRail = AppBreakpoints.isMedium(MediaQuery.sizeOf(context).width);
    return Semantics(
      header: true,
      child: withRail
          ? Text(
              ref.watch(appStringsProvider).feed,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            )
          : const Align(
              alignment: AlignmentDirectional.centerStart,
              child: _FeedWordmark(),
            ),
    );
  }
}

/// The wordmark at its 24px size. It never wraps, so where the header is too
/// narrow for it (320dp with large text and the guest actions) it is set in a
/// smaller size instead of being cut off.
class _FeedWordmark extends StatelessWidget {
  const _FeedWordmark();

  static const _size = 24.0;
  static const _minSize = 14.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(
          text: 'Mushukistan.',
          style: BrandWordmark.styleOf(context, _size),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      final fits = width <= constraints.maxWidth;
      return BrandWordmark(
        fontSize: fits
            ? _size
            : math.max(_minSize, _size * constraints.maxWidth / width),
      );
    });
  }
}

/// Short introduction of the main functions. Shown to everyone until it is
/// closed; the choice is remembered on this device (see feed_intro.dart).
///
/// On phones it is one row (title, "More details", close) so the first photo
/// stays on screen; "More details" opens the list in place. From
/// [_FeedIntroCard.fullListWidth] the list is always shown.
class _FeedIntroCard extends StatefulWidget {
  const _FeedIntroCard({
    required this.strings,
    required this.showSignUp,
    required this.onClose,
  });

  /// Window width from which the whole list is shown without a toggle.
  static const fullListWidth = 600.0;

  final AppStrings strings;
  final bool showSignUp;
  final VoidCallback onClose;

  @override
  State<_FeedIntroCard> createState() => _FeedIntroCardState();
}

class _FeedIntroCardState extends State<_FeedIntroCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final collapsible =
        MediaQuery.sizeOf(context).width < _FeedIntroCard.fullListWidth;
    final showList = !collapsible || _expanded;
    // 13px in the body colour, not the muted caption colour.
    final itemStyle = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.of(context).bodyText,
      fontWeight: FontWeight.w500,
      height: 1.3,
    );
    Widget item(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 16, color: colors.onSurface),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(text, style: itemStyle)),
            ],
          ),
        );
    return DecoratedBox(
      key: const ValueKey('feed-intro'),
      // A note pinned to the board: the card mat with a hairline edge.
      decoration: BoxDecoration(
        color: AppColors.of(context).mat,
        borderRadius: BorderRadius.circular(AppRadii.mattedCard),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          0,
          showList ? AppSpacing.md : 0,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      strings.feedIntroTitle,
                      // A long translation wraps on a narrow phone; two
                      // lines still fit the 44px row.
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontSize: 16, height: 1.2),
                    ),
                  ),
                ),
                if (collapsible)
                  Semantics(
                    expanded: _expanded,
                    child: TextButton(
                      key: const ValueKey('feed-intro-more'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm),
                        minimumSize:
                            const Size(AppSizes.touch, AppSizes.touch),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        // Keeps the 44px target under the compact theme.
                        visualDensity: VisualDensity.standard,
                      ),
                      onPressed: () => setState(() => _expanded = !_expanded),
                      child: Text(
                        _expanded ? strings.showLess : strings.mapMoreDetails,
                      ),
                    ),
                  ),
                IconButton(
                  key: const ValueKey('feed-intro-close'),
                  tooltip: strings.feedIntroClose,
                  onPressed: widget.onClose,
                  // Standard density: compact shrank the 44px target to 40.
                  visualDensity: VisualDensity.standard,
                  constraints: const BoxConstraints.tightFor(
                    width: AppSizes.touch,
                    height: AppSizes.touch,
                  ),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            if (showList)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    item(Icons.map_outlined, strings.feedIntroMap),
                    item(Icons.forum_outlined, strings.feedIntroForum),
                    item(Icons.add_circle_outline, strings.feedIntroAdd),
                    item(Icons.search, strings.feedIntroLostPets),
                    item(Icons.home_outlined, strings.feedIntroAdoption),
                    if (widget.showSignUp) ...[
                      const SizedBox(height: AppSpacing.xs),
                      // Compact 36px pill; the padded tap target keeps 48px.
                      FilledButton(
                        style: AppButtonStyles.compact(context),
                        onPressed: () => context.push('/register'),
                        child: Text(strings.createAccount),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder posts while the first page loads: the same matted card as a
/// post (photo, a line of text, the author row).
class _FeedLoading extends StatelessWidget {
  const _FeedLoading({required this.gutter});

  final double gutter;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final side = feedIsFullBleed(context) ? feedBoardGutter : gutter;
    final inset = feedCardInset(context);
    Widget bar(double width) => Container(
          width: width,
          height: 12,
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadii.badge),
          ),
        );
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < 2; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(AppRadii.mat),
                decoration: BoxDecoration(
                  color: AppColors.of(context).mat,
                  borderRadius: BorderRadius.circular(AppRadii.mattedCard),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 220,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer,
                        borderRadius:
                            BorderRadius.circular(AppRadii.mattedPhoto),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                          inset, AppSpacing.lg, inset, AppSpacing.lg),
                      child: bar(180),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                          inset, 0, inset, AppSpacing.md),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: FeedAuthorAvatar.size / 2,
                            backgroundColor: colors.surfaceContainer,
                          ),
                          const SizedBox(width: 10),
                          bar(120),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Feed category order of the filter strip.
const feedFilterModes = <String>[
  'recent',
  'popular',
  // Signed-in users only (docs/FRIENDS.md).
  'friends',
  'needs_help',
  'lost_pets',
  'adoption',
];

class _FeedFilterBar extends StatefulWidget {
  const _FeedFilterBar({
    required this.selectedMode,
    required this.showFriends,
    required this.strings,
    required this.gutter,
    required this.onSelected,
  });

  final String selectedMode;
  final bool showFriends;
  final AppStrings strings;
  final double gutter;
  final ValueChanged<String> onSelected;

  @override
  State<_FeedFilterBar> createState() => _FeedFilterBarState();
}

class _FeedFilterBarState extends State<_FeedFilterBar> {
  final Map<String, GlobalKey> _tabKeys = {
    for (final mode in feedFilterModes) mode: GlobalKey(debugLabel: mode),
  };

  @override
  void initState() {
    super.initState();
    // The strip is rebuilt at its start when the Feed comes back (for example
    // from the sign-in gate): bring the selected filter into view at once.
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelected(false));
  }

  @override
  void didUpdateWidget(_FeedFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedMode != widget.selectedMode) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _revealSelected(true));
    }
  }

  /// Scrolls only as far as needed for the selected chip to be fully visible;
  /// a chip already in view does not move the strip.
  void _revealSelected(bool animate) {
    if (!mounted) return;
    final target = _tabKeys[widget.selectedMode]?.currentContext;
    final box = target?.findRenderObject();
    if (target == null || box == null) return;
    // Only the strip's own (horizontal) position: the Feed list around it must
    // not move.
    final strip = Scrollable.maybeOf(target)?.position;
    if (strip == null || !strip.hasContentDimensions) return;
    final duration =
        animate ? AppMotion.of(context, AppMotion.fast) : Duration.zero;
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      strip.ensureVisible(
        box,
        duration: duration,
        curve: AppMotion.curve,
        alignmentPolicy: policy,
      );
    }
  }

  String _label(String mode) => switch (mode) {
        'popular' => widget.strings.popular,
        'friends' => widget.strings.friends,
        'needs_help' => widget.strings.needsHelp,
        'lost_pets' => widget.strings.lostPets,
        'adoption' => widget.strings.adoption,
        _ => widget.strings.recent,
      };

  @override
  Widget build(BuildContext context) {
    // The strip scrolls to the column edges while the first pill rests on
    // the shared gutter, so long translations scroll without a hard clip.
    // Each tab is a full-height (>= 48 dp) touch target around its pill. An
    // edge with more tabs fades.
    return EdgeFade(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: widget.gutter),
        child: Row(
          children: [
            for (final mode in feedFilterModes)
              if (mode != 'friends' || widget.showFriends)
                _FilterTab(
                  key: _tabKeys[mode],
                  value: mode,
                  selectedValue: widget.selectedMode,
                  label: _label(mode),
                  onSelected: widget.onSelected,
                ),
          ],
        ),
      ),
    );
  }
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({
    super.key,
    required this.value,
    required this.selectedValue,
    required this.label,
    required this.onSelected,
  });

  final String value;
  final String selectedValue;
  final String label;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = selectedValue == value;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        onTap: () => onSelected(value),
        child: ExcludeSemantics(
          // The pill stays compact (40 dp); the transparent area above and
          // below it is part of the same target, so the hit region is at least
          // 48 dp tall without overlapping the neighboring tabs.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelected(value),
            child: ConstrainedBox(
              key: ValueKey('feed-filter-target-$value'),
              // The 40 dp pill keeps 6 dp of target above and below it.
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension,
                minHeight: 52,
              ),
              child: Center(
                widthFactor: 1,
                child: AnimatedContainer(
                  duration: AppMotion.of(context, AppMotion.fast),
                  curve: AppMotion.curve,
                  // «Соседи»: the selected chip is the apricot pill, the
                  // others the card mat with a hairline edge.
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.of(context).activePill
                        : AppColors.of(context).mat,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: Border.all(
                      color: selected
                          ? AppColors.of(context).activePill
                          : colors.outlineVariant,
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    onTap: () => onSelected(value),
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 40,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      alignment: Alignment.center,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.onSurface,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PopularPeriodBar extends StatelessWidget {
  const _PopularPeriodBar({
    required this.selectedPeriod,
    required this.strings,
    required this.gutter,
    required this.onSelected,
  });

  final String selectedPeriod;
  final AppStrings strings;
  final double gutter;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return AppChipRow<String>(
      padding: EdgeInsets.fromLTRB(gutter, AppSpacing.xxs, gutter, 0),
      selected: selectedPeriod,
      onSelected: onSelected,
      options: [
        AppChipOption(value: 'day', label: strings.today),
        AppChipOption(value: 'month', label: strings.month),
        AppChipOption(value: 'all', label: strings.allTime),
      ],
    );
  }
}

/// The view-counting collection of a feed item (docs/ADRS.md, ADR-0024).
String _viewCollection(FeedItem item) => switch (item) {
      LostPetData() => PostViewCollection.lostPet,
      AdoptionPostData() => PostViewCollection.adoption,
      _ => PostViewCollection.observation,
    };

class _FeedItemCard extends StatelessWidget {
  const _FeedItemCard({required this.item, required this.strings});

  final FeedItem item;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    if (item is LostPetData) {
      return _LostPetCard(lostPet: item as LostPetData, strings: strings);
    }
    if (item is AdoptionPostData) {
      return _AdoptionPostCard(
        post: item as AdoptionPostData,
        strings: strings,
      );
    }
    final post = item as PostSummary;
    return FeedPostCard(
      post: post,
      onTap: () => context.push('/posts/${post.id}'),
    );
  }
}

class _LostPetCard extends StatelessWidget {
  const _LostPetCard({required this.lostPet, required this.strings});

  final LostPetData lostPet;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final info = lostPet.additionalInfo?.trim();
    final authorId = lostPet.author?.id;
    final mapLocation = mapSupportedLocation(lostPet.lastSeenLocation);
    void openPost() => context.push('/lost-pets/${lostPet.id}');
    return FeedCardFrame(
      onTap: openPost,
      children: [
        FeedMedia(
          photoUrl: lostPet.photoUrl,
          thumbUrl: lostPet.thumbUrl,
          photoUrls: lostPet.photoUrls,
          strings: strings,
          badge: FeedStatusBadge(
            kind: FeedKind.lostPet,
            label: strings.feedStatusLost,
            semanticsLabel: strings.lostPet,
          ),
        ),
        Padding(
          padding: feedActionsPadding(context),
          child: Row(
            children: [
              LikeAction(
                target: LikeTarget.lostPet,
                id: lostPet.id,
                liked: lostPet.isLikedByMe,
                likeCount: lostPet.likeCount,
              ),
              FeedCountAction(
                tooltip: strings.comments,
                icon: Icons.chat_bubble_outline,
                count: lostPet.commentCount,
                onPressed: openPost,
              ),
              _FeedShareAction(
                content: ShareContent.lostPet(lostPet, strings),
              ),
              if (mapLocation != null)
                _FeedViewOnMapAction(
                  key: const ValueKey('lost-pet-view-on-map'),
                  label: strings.viewOnMap,
                  onPressed: () => context.go(
                    '/map?lat=${mapLocation.latitude}'
                    '&lon=${mapLocation.longitude}'
                    '&lostPetId=${lostPet.id}',
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: feedBodyPadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FeedPetTitle(name: lostPet.petName),
              if (info != null && info.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                FeedBodyText(text: info, strings: strings),
              ],
            ],
          ),
        ),
        // The author row closes the card («Соседи»).
        FeedAuthorHeader(
          author: lostPet.author,
          createdAt: lostPet.createdAt,
          strings: strings,
          onAuthorTap:
              authorId == null ? null : () => context.push('/users/$authorId'),
          meta: LiveFeedViewCount(
            label: strings.views,
            collection: PostViewCollection.lostPet,
            id: lostPet.id,
            count: lostPet.viewCount,
            dense: true,
          ),
          trailing: FeedCardMenu(item: lostPet),
        ),
      ],
    );
  }
}

class _AdoptionPostCard extends StatelessWidget {
  const _AdoptionPostCard({required this.post, required this.strings});

  final AdoptionPostData post;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final info = post.additionalInfo?.trim();
    final authorId = post.author?.id;
    void openPost() => context.push('/adoption-posts/${post.id}');
    return FeedCardFrame(
      onTap: openPost,
      children: [
        FeedMedia(
          photoUrl: post.photoUrl,
          thumbUrl: post.thumbUrl,
          photoUrls: post.photoUrls,
          strings: strings,
          badge: FeedStatusBadge(
            kind: FeedKind.rehoming,
            label: strings.feedStatusLookingForHome,
            semanticsLabel: strings.adoption,
          ),
        ),
        Padding(
          padding: feedActionsPadding(context),
          child: Row(
            children: [
              LikeAction(
                target: LikeTarget.adoptionPost,
                id: post.id,
                liked: post.isLikedByMe,
                likeCount: post.likeCount,
              ),
              FeedCountAction(
                tooltip: strings.comments,
                icon: Icons.chat_bubble_outline,
                count: post.commentCount,
                onPressed: openPost,
              ),
              _FeedShareAction(
                content: ShareContent.adoptionPost(post, strings),
              ),
            ],
          ),
        ),
        Padding(
          padding: feedBodyPadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FeedPetTitle(name: post.petName),
              if (info != null && info.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                FeedBodyText(text: info, strings: strings),
              ],
            ],
          ),
        ),
        // The author row closes the card («Соседи»).
        FeedAuthorHeader(
          author: post.author,
          createdAt: post.createdAt,
          strings: strings,
          onAuthorTap:
              authorId == null ? null : () => context.push('/users/$authorId'),
          meta: LiveFeedViewCount(
            label: strings.views,
            collection: PostViewCollection.adoption,
            id: post.id,
            count: post.viewCount,
            dense: true,
          ),
          trailing: FeedCardMenu(item: post),
        ),
      ],
    );
  }
}

/// Share in a post's actions row: the same share menu and events as the
/// publication's own page.
class _FeedShareAction extends ConsumerWidget {
  const _FeedShareAction({required this.content});

  final ShareContent content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Builder(
      builder: (buttonContext) => IconButton(
        key: ValueKey('feed-share:${content.target.event}:${content.id}'),
        tooltip: ref.watch(appStringsProvider).share,
        icon: const Icon(Icons.ios_share_rounded),
        onPressed: () => shareContent(buttonContext, ref, content),
      ),
    );
  }
}

/// Save at the end of a cat post's actions row: a filled bookmark when saved.
/// Shown under the same rule as the menu's Save entry ([canSavePost]).
class _FeedSaveAction extends ConsumerWidget {
  const _FeedSaveAction({required this.post});

  final PostSummary post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!canSavePost(post, ref.watch(currentUserProvider))) {
      return const SizedBox.shrink();
    }
    final strings = ref.watch(appStringsProvider);
    final saved = isPostSaved(ref, post);
    return IconButton(
      key: ValueKey('feed-save:${post.id}'),
      tooltip: saved ? strings.removeFromSaved : strings.savePost,
      isSelected: saved,
      icon: const Icon(Icons.bookmark_outline_rounded),
      selectedIcon: const Icon(Icons.bookmark_rounded),
      onPressed: () => toggleSavedPost(context, ref, post),
    );
  }
}

/// "View on map" at the end of the actions row of a post with a place on the
/// Map. It takes the space the other actions leave. Where the words do not
/// fit there, it shows the icon alone, named by its tooltip, instead of a
/// label cut short.
class _FeedViewOnMapAction extends StatelessWidget {
  const _FeedViewOnMapAction({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Icon, gap and the button's own side padding.
            const chrome = 56.0;
            final painter = TextPainter(
              text: TextSpan(
                text: label,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              maxLines: 1,
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            final fits = painter.width + chrome <= constraints.maxWidth;
            painter.dispose();
            if (!fits) {
              return IconButton(
                tooltip: label,
                onPressed: onPressed,
                icon: const Icon(Icons.map_outlined),
              );
            }
            return Tooltip(
              message: label,
              child: TextButton.icon(
                onPressed: onPressed,
                icon: const Icon(Icons.map_outlined, size: 20),
                label: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class FeedPostCard extends ConsumerStatefulWidget {
  const FeedPostCard({super.key, required this.post, required this.onTap});

  final PostSummary post;
  final VoidCallback onTap;

  @override
  ConsumerState<FeedPostCard> createState() => _FeedPostCardState();
}

class _FeedPostCardState extends ConsumerState<FeedPostCard> {
  late int _likeCount = widget.post.likeCount;
  late bool _liked = widget.post.isLikedByMe;
  bool _submittingLike = false;

  /// Raised when the viewer likes the post on this card: the heart pops.
  int _likePops = 0;

  @override
  void didUpdateWidget(covariant FeedPostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id ||
        oldWidget.post.likeCount != widget.post.likeCount ||
        oldWidget.post.isLikedByMe != widget.post.isLikedByMe) {
      _likeCount = widget.post.likeCount;
      _liked = widget.post.isLikedByMe;
    }
  }

  Future<void> _toggleLike() async {
    if (_submittingLike) return;
    if (!ref.read(authControllerProvider).isAuthenticated) {
      // Applied after sign-in, and the Feed stays where it is (PLAN_BATCH3B 0.4).
      rememberPendingLike(ref, widget.post.id, _likeCount);
      requestAuthentication(context, reason: AuthGateReason.like);
      return;
    }
    final current = ref.read(postLikeOverridesProvider)[widget.post.id];
    final wasLiked = current?.liked ?? _liked;
    final oldCount = current?.likeCount ?? _likeCount;
    final newCount = (oldCount + (wasLiked ? -1 : 1)).clamp(0, 1 << 30);
    setState(() {
      _submittingLike = true;
      _liked = !wasLiked;
      _likeCount = newCount;
      if (!wasLiked) _likePops++;
    });
    setPostLikeOverride(
      ref,
      widget.post.id,
      liked: !wasLiked,
      likeCount: newCount,
    );
    try {
      if (wasLiked) {
        await ref.read(mushukistanApiProvider).unlikePost(widget.post.id);
      } else {
        final result =
            await ref.read(mushukistanApiProvider).likePost(widget.post.id);
        if (!mounted) return;
        setState(() {
          _liked = result.liked;
          _likeCount = result.likeCount;
        });
        setPostLikeOverride(
          ref,
          widget.post.id,
          liked: result.liked,
          likeCount: result.likeCount,
        );
      }
      // The card and [postLikeOverridesProvider] already hold the result, so the Feed is not
      // reloaded (APP-07); only the counters that depend on likes are.
      ref.invalidate(profileMeProvider);
      ref.invalidate(leaderboardProvider);
    } on MushukistanApiException catch (error) {
      if (!mounted) return;
      if (!wasLiked && error.code == 'ALREADY_LIKED') {
        setState(() {
          _liked = true;
          _likeCount = newCount;
        });
        setPostLikeOverride(
          ref,
          widget.post.id,
          liked: true,
          likeCount: newCount,
        );
      } else {
        _restoreLike(wasLiked, oldCount);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(
            content: Text(ref.read(appStringsProvider).apiError(error))));
      }
    } catch (_) {
      if (!mounted) return;
      _restoreLike(wasLiked, oldCount);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ref.read(appStringsProvider).couldNotLoadSection),
        ),
      );
    } finally {
      if (mounted) setState(() => _submittingLike = false);
    }
  }

  void _restoreLike(bool liked, int count) {
    setState(() {
      _liked = liked;
      _likeCount = count;
    });
    setPostLikeOverride(ref, widget.post.id, liked: liked, likeCount: count);
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final override = ref.watch(postLikeOverridesProvider)[widget.post.id];
    final liked = override?.liked ?? _liked;
    final likeCount = override?.likeCount ?? _likeCount;
    final authorId = widget.post.author?.id;
    final description = widget.post.description?.trim();
    final catName = widget.post.cat.name?.trim();
    final needsHelp = widget.post.kind == 'needs_help';
    final hasName = catName != null && catName.isNotEmpty;
    final mapLocation =
        needsHelp ? mapSupportedLocation(widget.post.location) : null;
    return FeedCardFrame(
      onTap: widget.onTap,
      children: [
        FeedMedia(
          photoUrl: widget.post.photoUrl,
          thumbUrl: widget.post.thumbUrl,
          photoUrls: widget.post.photoUrls,
          strings: strings,
          // A plain cat post has no status and no badge.
          badge: needsHelp
              ? FeedStatusBadge(
                  kind: FeedKind.needsHelp,
                  label: strings.feedStatusNeedsHelp,
                  semanticsLabel: strings.needsHelp,
                )
              : null,
        ),
        Padding(
          padding: feedActionsPadding(context),
          child: Row(
            children: [
              FeedCountAction(
                tooltip: liked ? strings.unlike : strings.like,
                icon: liked ? Icons.favorite : Icons.favorite_outline,
                count: likeCount,
                active: liked,
                toggled: liked,
                popToken: _likePops,
                onPressed: _toggleLike,
              ),
              FeedCountAction(
                tooltip: strings.comments,
                icon: Icons.chat_bubble_outline,
                count: widget.post.commentCount,
                onPressed: widget.onTap,
              ),
              _FeedShareAction(
                content: ShareContent.post(widget.post, strings),
              ),
              if (mapLocation != null)
                _FeedViewOnMapAction(
                  key: const ValueKey('needs-help-view-on-map'),
                  label: strings.viewOnMap,
                  onPressed: () => context.go(
                    '/map?lat=${mapLocation.latitude}'
                    '&lon=${mapLocation.longitude}&focus=needs_help',
                  ),
                )
              else ...[
                const Spacer(),
                _FeedSaveAction(post: widget.post),
              ],
            ],
          ),
        ),
        Padding(
          padding: feedBodyPadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The needs-help status is the badge on the photo.
              if (hasName)
                FeedPetTitle(name: catName)
              else if (!needsHelp &&
                  (description == null || description.isEmpty))
                Text(
                  strings.catObservation,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              if (description != null && description.isNotEmpty) ...[
                if (hasName) const SizedBox(height: AppSpacing.xxs),
                FeedBodyText(text: description, strings: strings),
              ],
            ],
          ),
        ),
        // The author row closes the card («Соседи»).
        FeedAuthorHeader(
          author: widget.post.author,
          createdAt: widget.post.createdAt,
          strings: strings,
          onAuthorTap:
              authorId == null ? null : () => context.push('/users/$authorId'),
          meta: LiveFeedViewCount(
            label: strings.views,
            collection: PostViewCollection.observation,
            id: widget.post.id,
            count: widget.post.viewCount,
            dense: true,
          ),
          trailing: FeedCardMenu(item: widget.post),
        ),
      ],
    );
  }
}

// Trophy left of the bell in the Feed header: opens the Leaderboard, which
/// left the bottom navigation for the Forum tab (ADR-0026). The tooltip is
/// its accessible name.
class LeaderboardHeaderButton extends ConsumerWidget {
  const LeaderboardHeaderButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return IconButton(
      tooltip: strings.leaderboard,
      onPressed: () => context.push('/leaderboards'),
      icon: const Icon(Icons.emoji_events_outlined),
    );
  }
}
