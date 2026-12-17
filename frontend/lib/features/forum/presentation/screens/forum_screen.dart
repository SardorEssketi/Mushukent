import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/analytics/app_analytics.dart';
import '../../../../core/lifecycle/app_resume.dart';
import '../../../../core/navigation/tab_actions.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/routing/auth_navigation.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_empty_state.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/edge_fade.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../likes/presentation/like_toggle.dart';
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
/// three topics (UX-06). "New topic" sits in the header: a floating button covered the chat card
/// and the last topic on a phone.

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
    // An empty list has its own "New topic" button in the middle: one call to action, not two.
    final listEmpty = topicsAsync.valueOrNull?.items.isEmpty ?? false;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      // Design B: the title is a Display heading in the page, not an app bar.
      body: SafeArea(
        bottom: false,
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
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.screen, AppSpacing.lg, AppSpacing.md, 0),
                    // The window width alone is not enough: a navigation rail
                    // and the New topic button share the same row (CI #39).
                    child: LayoutBuilder(
                      builder: (context, constraints) => Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                strings.get('title'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.displaySmall,
                              ),
                            ),
                          ),
                          if (!listEmpty) ...[
                            _CreateTopicButton(
                              label: strings.get('create'),
                              onPressed: () => _createTopic(context, ref),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                          ],
                          // UX-01: own topics live in "Your activities" (Profile), Forum tab.
                          // PLAN_BATCH3B 0.7: the public Community Guidelines page.
                          _ForumHeaderActions(
                            strings: strings,
                            labelled: _ForumHeaderActions.fitsLabelled(
                              context,
                              strings,
                              rowWidth: constraints.maxWidth,
                              withCreate: !listEmpty,
                              withMyTopics: ref.watch(authControllerProvider
                                  .select((state) => state.isAuthenticated)),
                            ),
                            showMyTopics: ref.watch(authControllerProvider
                                .select((state) => state.isAuthenticated)),
                            onMyTopics: () =>
                                context.go('/profile/activity?tab=forum'),
                            onGuidelines: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              if (!await openCommunityGuidelines(ref)) {
                                messenger.showSnackBar(SnackBar(
                                    content:
                                        Text(strings.get('guidelines_failed'))));
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child:
                        _CategoryFilter(selected: category, strings: strings),
                  ),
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
                const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.xl)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The round grey 44 px buttons beside the title.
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
      final emptyKey = unanswered
          ? 'unanswered_empty'
          : category == null
              ? 'empty_all'
              : 'empty_category';
      // Never a bare empty list: invite the first question.
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            children: [
              Expanded(
                child: AppEmptyState(
                  icon: unanswered
                      ? Icons.check_circle_outline
                      : Icons.forum_outlined,
                  title: strings.get('${emptyKey}_title'),
                  message: strings.get(emptyKey),
                  action: FilledButton.icon(
                    onPressed: () => _createTopic(context, ref),
                    icon: const Icon(Icons.add_rounded),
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
            AppSpacing.screen, AppSpacing.xs, AppSpacing.screen, 0),
        sliver: SliverList.separated(
          itemCount: list.items.length + (chatIndex == null ? 0 : 1),
          // Hairlines between topics; the chat row brings its own spacing.
          separatorBuilder: (_, index) =>
              index == chatIndex || index + 1 == chatIndex
                  ? const SizedBox.shrink()
                  : const Divider(height: 1),
          itemBuilder: (context, index) {
            if (index == chatIndex) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: ForumChatCard(url: chatUrl!),
              );
            }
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
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadii.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => unawaited(_open(context, ref)),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg, vertical: AppSpacing.md),
            child: Row(
              children: [
                Icon(Icons.send_outlined, color: theme.colorScheme.onSurface),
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
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                ExcludeSemantics(
                  child: Icon(Icons.open_in_new_rounded,
                      size: 18, color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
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
      // Fades at an edge with more categories instead of a hard cut.
      child: EdgeFade(
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screen),
          // "All", then the "Unanswered" toggle (UX-07), then the categories.
          itemCount: options.length + 1,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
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
      ),
    );
  }
}

/// One topic in the list, a flat row between hairlines: the pinned label, title, preview and
/// a muted line with the author, category, replies and time; a thumbnail when it has a photo.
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
    final author = topic.author?.name?.trim();
    final preview = topic.preview.trim();
    return InkWell(
      onTap: () => context.push('/forum/topics/${topic.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (topic.isPinned) ...[
                    ForumPinnedLabel(label: strings.get('pinned')),
                    const SizedBox(height: 3),
                  ],
                  Text(
                    topic.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontSize: 16, height: 1.3),
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      preview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 14,
                        height: 1.4,
                        color: AppColors.of(context).bodyText,
                      ),
                    ),
                  ],
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            author == null || author.isEmpty
                                ? strings.get('deleted_author')
                                : author,
                            strings.category(topic.category),
                            topic.replyCount == 0
                                ? strings.get('no_replies')
                                : strings.replyCount(topic.replyCount),
                            strings.relativeTime(topic.lastActivityAt, now),
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                      // Liking from the list does not open the topic.
                      LikeAction(
                        target: LikeTarget.forumTopic,
                        id: topic.id,
                        liked: topic.isLikedByMe,
                        likeCount: topic.likeCount,
                        dense: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (topic.thumbUrl != null) ...[
              const SizedBox(width: AppSpacing.md),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.photo),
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
      ),
    );
  }
}

/// The small uppercase "pinned" label: the one accent-coloured text of the Forum.
class ForumPinnedLabel extends StatelessWidget {
  const ForumPinnedLabel({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      semanticsLabel: label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: AppColors.of(context).accentText,
          ),
    );
  }
}

/// The topic's section as a quiet grey badge.
class ForumCategoryChip extends StatelessWidget {
  const ForumCategoryChip({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return AppBadge(
      label: label,
      icon: Icons.forum_outlined,
      color: Theme.of(context).colorScheme.onSurface,
    );
  }
}

enum _ForumHeaderAction { myTopics, guidelines }

/// «Мои темы» and «Правила сообщества» beside the Forum heading. An icon
/// alone did not say what it opens, so each action is named in words: as two
/// labelled buttons where the window is wide enough, otherwise as the items
/// of one ⋮ menu.
/// "New topic" in the Forum header: a filled pill with its label, or a round
/// "+" with the label as tooltip when the window is narrow or the text large.
class _CreateTopicButton extends StatelessWidget {
  const _CreateTopicButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  static const _key = ValueKey('forum-create-topic');

  @override
  Widget build(BuildContext context) {
    final roomy = MediaQuery.sizeOf(context).width >= 360 &&
        MediaQuery.textScalerOf(context).scale(1) <= 1.15;
    if (!roomy) {
      return IconButton.filled(
        key: _key,
        tooltip: label,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(AppSizes.touch),
          minimumSize: const Size.square(AppSizes.touch),
          padding: EdgeInsets.zero,
        ),
        onPressed: onPressed,
        icon: const Icon(Icons.add_rounded, size: 22),
      );
    }
    return FilledButton.icon(
      key: _key,
      style: AppButtonStyles.small(context),
      onPressed: onPressed,
      icon: const Icon(Icons.add_rounded, size: 18),
      label: Text(label, maxLines: 1),
    );
  }
}

class _ForumHeaderActions extends StatelessWidget {
  const _ForumHeaderActions({
    required this.strings,
    required this.labelled,
    required this.showMyTopics,
    required this.onMyTopics,
    required this.onGuidelines,
  });

  /// Width of a small labelled icon button: 14 px padding on each side, an
  /// 18 px icon, an 8 px gap and the label, plus a little slack.
  static double _buttonWidth(BuildContext context, String label) =>
      _textWidth(context, label, Theme.of(context).textTheme.labelLarge) +
      2 * 14 +
      18 +
      8 +
      4;

  static double _textWidth(
      BuildContext context, String text, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// Whether the title, New topic and the labelled buttons fit in the header
  /// row. The labels differ a lot by language (Uzbek is the longest), so they
  /// are measured instead of guessed from the window width; when they do not
  /// fit, the menu carries the words.
  static bool fitsLabelled(
    BuildContext context,
    ForumStrings strings, {
    required double rowWidth,
    required bool withCreate,
    required bool withMyTopics,
  }) {
    var needed = _textWidth(context, strings.get('title'),
            Theme.of(context).textTheme.displaySmall) +
        AppSpacing.md;
    if (withCreate) {
      needed += _buttonWidth(context, strings.get('create')) + AppSpacing.sm;
    }
    if (withMyTopics) {
      needed +=
          _buttonWidth(context, strings.get('my_topics')) + AppSpacing.sm;
    }
    needed += _buttonWidth(context, strings.get('guidelines'));
    return needed <= rowWidth;
  }

  final ForumStrings strings;

  /// Whether the header row has room for labelled buttons.
  final bool labelled;

  /// Signed-in users only; guests have no topics of their own.
  final bool showMyTopics;
  final VoidCallback onMyTopics;
  final VoidCallback onGuidelines;

  static const _myTopicsKey = ValueKey('forum-my-topics');
  static const _guidelinesKey = ValueKey('forum-guidelines');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Labelled buttons need the room of a tablet or desktop window and an
    // ordinary font size; everywhere else the menu carries the words.
    final roomy = labelled &&
        AppBreakpoints.isMedium(MediaQuery.sizeOf(context).width) &&
        MediaQuery.textScalerOf(context).scale(1) <= 1.15;
    if (roomy) {
      Widget button(Key key, IconData icon, String label, VoidCallback onTap) =>
          FilledButton.tonalIcon(
            key: key,
            style: AppButtonStyles.small(context),
            onPressed: onTap,
            icon: Icon(icon, size: 18),
            label: Text(label, maxLines: 1),
          );
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showMyTopics) ...[
            button(_myTopicsKey, Icons.person_outline_rounded,
                strings.get('my_topics'), onMyTopics),
            const SizedBox(width: AppSpacing.sm),
          ],
          button(_guidelinesKey, Icons.gavel_outlined,
              strings.get('guidelines'), onGuidelines),
        ],
      );
    }
    PopupMenuItem<_ForumHeaderAction> item(
      Key key,
      _ForumHeaderAction value,
      IconData icon,
      String label,
    ) =>
        PopupMenuItem(
          key: key,
          value: value,
          child: Row(
            children: [
              Icon(icon, size: 20, color: colors.onSurface),
              const SizedBox(width: AppSpacing.md),
              Flexible(child: Text(label)),
            ],
          ),
        );
    return PopupMenuButton<_ForumHeaderAction>(
      key: const ValueKey('forum-header-menu'),
      tooltip: strings.get('header_menu'),
      style: IconButton.styleFrom(
        backgroundColor: colors.surfaceContainer,
        foregroundColor: colors.onSurface,
        fixedSize: const Size.square(AppSizes.touch),
        minimumSize: const Size.square(AppSizes.touch),
        padding: EdgeInsets.zero,
        iconSize: 20,
      ),
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (action) => switch (action) {
        _ForumHeaderAction.myTopics => onMyTopics(),
        _ForumHeaderAction.guidelines => onGuidelines(),
      },
      itemBuilder: (context) => [
        if (showMyTopics)
          item(_myTopicsKey, _ForumHeaderAction.myTopics,
              Icons.person_outline_rounded, strings.get('my_topics')),
        item(_guidelinesKey, _ForumHeaderAction.guidelines,
            Icons.gavel_outlined, strings.get('guidelines')),
      ],
    );
  }
}
