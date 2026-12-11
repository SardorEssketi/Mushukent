import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/analytics/app_analytics.dart';
import '../../../../core/lifecycle/app_resume.dart';
import '../../../../core/navigation/tab_actions.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../auth/application/auth_controller.dart';
import '../../application/forum_providers.dart';
import '../forum_strings.dart';
import '../../../../core/legal/community_guidelines_link.dart';
import '../../../../core/localization/app_strings.dart';

/// Opens an external link (the Telegram chat); false when no app could open it.
/// Overridden in tests.
final forumLinkLauncherProvider = Provider<Future<bool> Function(Uri)>((ref) {
  return (uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  };
});

/// The clock used for relative times; overridden in tests.
final forumClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Forum tab (ADR-0026): category filter, topics, and the Telegram chat card after the first
/// three topics (UX-06).
/// QA P17: the "New topic" button steps aside while the list scrolls down, so it no longer covers
/// the last topic, and comes back on the way up.
final _forumFabVisibleProvider = StateProvider.autoDispose<bool>((ref) => true);

/// The Forum list's scroll position, so a tab re-tap can bring it back to the top (E2E-06).
final _forumScrollControllerProvider =
    Provider.autoDispose<ScrollController>((ref) {
  final controller = ScrollController();
  ref.onDispose(controller.dispose);
  return controller;
});

class ForumScreen extends ConsumerWidget {
  const ForumScreen({super.key});

  void _createTopic(BuildContext context, WidgetRef ref) {
    final authenticated = ref.read(
      authControllerProvider.select((state) => state.isAuthenticated),
    );
    if (!authenticated) {
      // After signing in the guest lands on the new-topic form they asked for.
      requestAuthentication(context,
          returnTo: '/forum/new', reason: AuthGateReason.newTopic);
      return;
    }
    context.push('/forum/new');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Others' new topics and replies appear after the app was away for a while.
    listenForStaleResume(ref, () => ref.invalidate(forumTopicsProvider));
    final strings = ref.watch(forumStringsProvider);
    final category = ref.watch(forumCategoryFilterProvider);
    final unanswered = ref.watch(forumUnansweredFilterProvider);
    final listKey = forumListKey(category, unanswered: unanswered);
    final topicsAsync = ref.watch(forumTopicsProvider(listKey));
    final scrollController = ref.watch(_forumScrollControllerProvider);
    // E2E-06: back on the tab after a while, or a tap on the tab while on it, reloads the list;
    // the old topics stay on screen until the new page arrives.
    ref.listen<int>(forumTabEntriesProvider, (_, __) {
      final now = ref.read(forumRefreshClockProvider)();
      final loaded = ref.read(forumTopicsProvider(listKey)).valueOrNull;
      if (loaded == null || loaded.isStale(now)) {
        ref.invalidate(forumTopicsProvider(listKey));
      }
    });
    ref.listen<int>(forumScrollToTopRequestsProvider, (_, __) {
      if (scrollController.hasClients) {
        scrollController.animateTo(0,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
      ref.invalidate(forumTopicsProvider(listKey));
    });
    final chatUrl = ref.watch(forumMetaProvider).valueOrNull?.chatUrl;
    final theme = Theme.of(context);
    final fabVisible = ref.watch(_forumFabVisibleProvider);
    // An empty list has its own "New topic" button in the middle: one call to action, not two.
    final listEmpty = topicsAsync.valueOrNull?.items.isEmpty ?? false;

    return Scaffold(
      backgroundColor: theme.colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(strings.get('title')),
        actions: [
          // UX-01: own topics live in "Your activities" (Profile), Forum tab.
          if (ref.watch(
              authControllerProvider.select((state) => state.isAuthenticated)))
            IconButton(
              key: const ValueKey('forum-my-topics'),
              icon: const Icon(Icons.person_outline),
              tooltip: strings.get('my_topics'),
              onPressed: () => context.go('/profile/activity?tab=forum'),
            ),
          // PLAN_BATCH3B 0.7: the public Community Guidelines page.
          IconButton(
            key: const ValueKey('forum-guidelines'),
            icon: const Icon(Icons.gavel_outlined),
            tooltip: strings.get('guidelines'),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              if (!await openCommunityGuidelines(ref)) {
                messenger.showSnackBar(
                    SnackBar(content: Text(strings.get('guidelines_failed'))));
              }
            },
          ),
        ],
      ),
      floatingActionButton: listEmpty
          ? null
          : IgnorePointer(
              ignoring: !fabVisible,
              child: AnimatedSlide(
                offset: fabVisible ? Offset.zero : const Offset(0, 2),
                duration: const Duration(milliseconds: 200),
                child: FloatingActionButton.extended(
                  heroTag: 'forum-create-topic',
                  onPressed: () => _createTopic(context, ref),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(strings.get('create')),
                ),
              ),
            ),
      body: NotificationListener<UserScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis != Axis.vertical) return false;
          final visible = ref.read(_forumFabVisibleProvider.notifier);
          switch (notification.direction) {
            case ScrollDirection.reverse:
              visible.state = false;
            case ScrollDirection.forward:
              visible.state = true;
            case ScrollDirection.idle:
              break;
          }
          return false;
        },
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(forumMetaProvider);
            ref.invalidate(forumTopicsProvider(listKey));
            await ref.read(forumTopicsProvider(listKey).future).catchError(
                (_) => const ForumTopicList(items: [], nextCursor: null));
          },
          child: AppContentWidth(
            maxWidth: AppWidths.readable,
            child: CustomScrollView(
              controller: scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
                  sliver: SliverList.list(children: [
                    Text(
                      strings.get('subtitle'),
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ]),
                ),
                SliverToBoxAdapter(
                  child: _CategoryFilter(selected: category, strings: strings),
                ),
                ...topicsAsync.when(
                  data: (list) => _topicSlivers(context, ref, list, strings,
                      category: category, listKey: listKey, chatUrl: chatUrl),
                  loading: () => const [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ],
                  error: (error, _) => [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: AppStatePanel(
                        icon: Icons.cloud_off_outlined,
                        // QA P13: offline reads the same on every screen.
                        title: ref.watch(appStringsProvider).loadFailed(error,
                            otherwise: strings.get('load_failed')),
                        action: FilledButton(
                          onPressed: () =>
                              ref.invalidate(forumTopicsProvider(listKey)),
                          child: Text(strings.get('retry')),
                        ),
                      ),
                    ),
                  ],
                ),
                // Room for the floating button over the last item.
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _topicSlivers(
    BuildContext context,
    WidgetRef ref,
    ForumTopicList list,
    ForumStrings strings, {
    required String? category,
    required String listKey,
    required String? chatUrl,
  }) {
    if (list.items.isEmpty) {
      final unanswered = ref.read(forumUnansweredFilterProvider);
      // Never a bare empty list: invite the first question.
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            children: [
              Expanded(
                child: AppStatePanel(
                  icon: unanswered
                      ? Icons.check_circle_outline
                      : Icons.forum_outlined,
                  title: strings.get(unanswered
                      ? 'unanswered_empty'
                      : category == null
                          ? 'empty_all'
                          : 'empty_category'),
                  action: FilledButton.icon(
                    onPressed: () => _createTopic(context, ref),
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(strings.get('create')),
                  ),
                ),
              ),
              if (chatUrl != null)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  child: ForumChatCard(url: chatUrl),
                ),
            ],
          ),
        ),
      ];
    }
    final now = ref.watch(forumClockProvider)();
    // UX-06: the Telegram chat comes after the first topics, not before them, so the Forum
    // is seen before the way out of the app.
    final chatIndex =
        chatUrl == null ? null : min(_chatCardAfter, list.items.length);
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
        sliver: SliverList.separated(
          itemCount: list.items.length + (chatIndex == null ? 0 : 1),
          separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.md),
          itemBuilder: (context, index) {
            if (index == chatIndex) return ForumChatCard(url: chatUrl!);
            final topicIndex =
                chatIndex != null && index > chatIndex ? index - 1 : index;
            return ForumTopicTile(
              topic: list.items[topicIndex],
              strings: strings,
              now: now,
            );
          },
        ),
      ),
      if (list.hasMore || list.loadMoreError != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Center(
              child: list.loadingMore
                  ? const CircularProgressIndicator()
                  : OutlinedButton(
                      onPressed: () => unawaited(ref
                          .read(forumTopicsProvider(listKey).notifier)
                          .loadMore()),
                      child: Text(strings.get(
                          list.loadMoreError != null ? 'retry' : 'load_more')),
                    ),
            ),
          ),
        ),
    ];
  }
}

/// How many topics the Telegram chat card follows (UX-06); fewer topics put it last.
const _chatCardAfter = 3;

/// "Cat lovers chat on Telegram": opens the external chat (ADR-0026).
class ForumChatCard extends ConsumerWidget {
  const ForumChatCard({super.key, required this.url});

  final String url;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final strings = ref.read(forumStringsProvider);
    final messenger = ScaffoldMessenger.of(context);
    ref.read(appAnalyticsProvider).track('forum_chat_link_opened');
    final uri = Uri.tryParse(url);
    final opened = uri != null &&
        uri.scheme == 'https' &&
        await ref.read(forumLinkLauncherProvider)(uri);
    if (!opened) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(strings.get('chat_failed'))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(forumStringsProvider);
    final theme = Theme.of(context);
    return Semantics(
      // E2E-18: its own node, never merged with the text around it.
      container: true,
      button: true,
      link: true,
      child: AppCard(
        onTap: () => unawaited(_open(context, ref)),
        color: AppPalette.sage.withValues(alpha: 0.10),
        child: Row(
          children: [
            const Icon(Icons.send_rounded, color: AppPalette.sageDark),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(strings.get('chat_title'),
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    strings.get('chat_subtitle'),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const ExcludeSemantics(child: Icon(Icons.open_in_new, size: 18)),
          ],
        ),
      ),
    );
  }
}

class _CategoryFilter extends ConsumerWidget {
  const _CategoryFilter({required this.selected, required this.strings});

  final String? selected;
  final ForumStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = <String?>[null, ...forumCategoryKeys];
    final unanswered = ref.watch(forumUnansweredFilterProvider);
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        // "All", then the "Unanswered" toggle (UX-07), then the categories.
        itemCount: options.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, position) {
          if (position == 1) {
            return FilterChip(
              key: const ValueKey('forum-unanswered'),
              label: Text(strings.get('unanswered')),
              selected: unanswered,
              onSelected: (value) => ref
                  .read(forumUnansweredFilterProvider.notifier)
                  .state = value,
            );
          }
          final key = options[position == 0 ? 0 : position - 1];
          return ChoiceChip(
            label:
                Text(key == null ? strings.get('all') : strings.category(key)),
            selected: selected == key,
            onSelected: (_) =>
                ref.read(forumCategoryFilterProvider.notifier).state = key,
          );
        },
      ),
    );
  }
}

/// One topic in the list: category, title, preview, author, replies, time.
class ForumTopicTile extends StatelessWidget {
  const ForumTopicTile({
    super.key,
    required this.topic,
    required this.strings,
    required this.now,
  });

  final ForumTopicData topic;
  final ForumStrings strings;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final author = topic.author?.name?.trim();
    return AppCard(
      onTap: () => context.push('/forum/topics/${topic.id}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    ForumCategoryChip(label: strings.category(topic.category)),
                    if (topic.isPinned)
                      AppBadge(
                        label: strings.get('pinned'),
                        icon: Icons.push_pin_outlined,
                        color: AppPalette.terracottaDark,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  topic.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
                if (topic.preview.trim().isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    topic.preview.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                Text(
                  [
                    author == null || author.isEmpty
                        ? strings.get('deleted_author')
                        : author,
                    topic.replyCount == 0
                        ? strings.get('no_replies')
                        : strings.replyCount(topic.replyCount),
                    strings.relativeTime(topic.lastActivityAt, now),
                  ].join(' · '),
                  style: muted,
                ),
              ],
            ),
          ),
          if (topic.thumbUrl != null) ...[
            const SizedBox(width: AppSpacing.md),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ExcludeSemantics(
                child: AppRemoteImage(
                  topic.thumbUrl!,
                  width: 64,
                  height: 64,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      const SizedBox(width: 64, height: 64),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ForumCategoryChip extends StatelessWidget {
  const ForumCategoryChip({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return AppBadge(
      label: label,
      icon: Icons.forum_outlined,
      color: AppPalette.sageDark,
    );
  }
}
