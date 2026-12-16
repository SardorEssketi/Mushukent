import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/app_empty_state.dart';
import '../../application/forum_providers.dart';
import '../forum_strings.dart';
import 'forum_screen.dart';

/// The signed-in user's own forum topics: the "Forum" tab of "Your activities" (UX-01: own
/// topics could not be found anywhere). Replies are in "My comments" with their topic's title.
class MyForumTopicsList extends ConsumerWidget {
  const MyForumTopicsList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(forumStringsProvider);
    final topics = ref.watch(forumTopicsProvider(forumMineListKey));
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(forumTopicsProvider(forumMineListKey));
        await ref.read(forumTopicsProvider(forumMineListKey).future).catchError(
            (_) => const ForumTopicList(items: [], nextCursor: null));
      },
      child: topics.when(
        data: (list) => list.items.isEmpty
            ? _Fill(
                child: AppEmptyState(
                  icon: Icons.forum_outlined,
                  title: strings.get('my_topics_empty'),
                  message: strings.get('my_topics_empty_hint'),
                  action: FilledButton.icon(
                    onPressed: () => context.push('/forum/new'),
                    icon: const Icon(Icons.add_rounded),
                    label: Text(strings.get('create')),
                  ),
                ),
              )
            : _Topics(list: list, strings: strings),
        loading: () =>
            const _Fill(child: Center(child: CircularProgressIndicator())),
        error: (error, _) => _Fill(
          child: AppStatePanel(
            icon: Icons.cloud_off_outlined,
            title: ref
                .watch(appStringsProvider)
                .loadFailed(error, otherwise: strings.get('load_failed')),
            action: FilledButton(
              onPressed: () =>
                  ref.invalidate(forumTopicsProvider(forumMineListKey)),
              child: Text(strings.get('retry')),
            ),
          ),
        ),
      ),
    );
  }
}

class _Topics extends ConsumerWidget {
  const _Topics({required this.list, required this.strings});

  final ForumTopicList list;
  final ForumStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(forumClockProvider)();
    final showMore = list.hasMore || list.loadMoreError != null;
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.screen, vertical: AppSpacing.xs),
      itemCount: list.items.length + (showMore ? 1 : 0),
      // Hairlines between topics, as in the Forum tab.
      separatorBuilder: (_, index) => index + 1 == list.items.length
          ? const SizedBox(height: AppSpacing.md)
          : const Divider(height: 1),
      itemBuilder: (context, index) {
        if (index == list.items.length) {
          return Center(
            child: list.loadingMore
                ? const CircularProgressIndicator()
                : OutlinedButton(
                    onPressed: () => unawaited(ref
                        .read(forumTopicsProvider(forumMineListKey).notifier)
                        .loadMore()),
                    child: Text(strings.get(
                        list.loadMoreError != null ? 'retry' : 'load_more')),
                  ),
          );
        }
        return ForumTopicTile(
            topic: list.items[index], strings: strings, now: now);
      },
    );
  }
}

/// A scrollable full-height box, so pull-to-refresh works on the empty and error states.
class _Fill extends StatelessWidget {
  const _Fill({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(hasScrollBody: false, child: child),
      ],
    );
  }
}
