import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_empty_state.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../../core/navigation/detail_page_scope.dart';
import '../../../auth/application/auth_controller.dart';

final leaderboardTypeProvider = StateProvider<String>((ref) => 'most_active');
final leaderboardPeriodProvider = StateProvider<String>((ref) => 'month');

/// Leaderboards show the top 10 users for the chosen type and period.
const leaderboardTopCount = 10;

final leaderboardProvider =
    FutureProvider.autoDispose<List<LeaderboardEntryData>>((ref) async {
  final api = ref.watch(mushukistanApiProvider);
  final type = ref.watch(leaderboardTypeProvider);
  final period = ref.watch(leaderboardPeriodProvider);
  return api.listLeaderboard(type, period: period, limit: leaderboardTopCount);
});

class LeaderboardScreen extends ConsumerWidget {
  const LeaderboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = ref.watch(leaderboardTypeProvider);
    final period = ref.watch(leaderboardPeriodProvider);
    final leaderboardAsync = ref.watch(leaderboardProvider);
    final strings = ref.watch(appStringsProvider);

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
      // Opened from the Feed header as a pushed page: a back button, no title
      // (the heading below already names the page). Opened by its address, the
      // arrow leads to the Feed (E2E-04).
      appBar: AppBar(
        leading: const DetailBackButton(),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppContentWidth(
              maxWidth: AppWidths.readable,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.screen, AppSpacing.xs, AppSpacing.screen, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _LeaderboardHero(title: strings.leaderboard),
                ),
              ),
            ),
            _LeaderboardControls(
              type: type,
              period: period,
              strings: strings,
              onTypeChanged: (value) {
                ref.read(leaderboardTypeProvider.notifier).state = value;
                ref.invalidate(leaderboardProvider);
              },
              onPeriodChanged: (value) {
                ref.read(leaderboardPeriodProvider.notifier).state = value;
                ref.invalidate(leaderboardProvider);
              },
            ),
            Expanded(
              child: leaderboardAsync.when(
                data: (entries) {
                  if (entries.isEmpty) {
                    return _EmptyLeaderboard(
                      title: strings.emptyListTitle,
                      message: strings.noLeaderboardData,
                    );
                  }
                  return _LeaderboardResults(
                    entries: entries,
                    type: type,
                    strings: strings,
                    currentUserId: ref.watch(currentUserProvider)?.id,
                  );
                },
                loading: () => const Center(
                  child: CircularProgressIndicator(),
                ),
                error: (error, stackTrace) => AppStatePanel(
                  icon: Icons.error_outline,
                  title: strings.leaderboard,
                  message: strings.loadFailed(error),
                  action: FilledButton(
                    onPressed: () => ref.invalidate(leaderboardProvider),
                    child: Text(strings.retry),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The page title in the heading size: no banner, no trophy.
class _LeaderboardHero extends StatelessWidget {
  const _LeaderboardHero({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        title,
        style: Theme.of(context).textTheme.headlineMedium,
      ),
    );
  }
}

class _LeaderboardControls extends StatelessWidget {
  const _LeaderboardControls({
    required this.type,
    required this.period,
    required this.strings,
    required this.onTypeChanged,
    required this.onPeriodChanged,
  });

  final String type;
  final String period;
  final AppStrings strings;
  final ValueChanged<String> onTypeChanged;
  final ValueChanged<String> onPeriodChanged;

  @override
  Widget build(BuildContext context) {
    final typeSelector = SegmentedButton<String>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment<String>(
          value: 'most_active',
          label: Text(strings.mostActive),
        ),
        ButtonSegment<String>(
          value: 'most_popular',
          label: Text(strings.mostPopular),
        ),
      ],
      selected: {type},
      onSelectionChanged: (selection) {
        if (selection.isNotEmpty) onTypeChanged(selection.first);
      },
    );

    // The period is a row of pill chips; it scrolls sideways when the
    // translated labels do not fit.
    final periodSelector = AppChipRow<String>(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screen),
      selected: period,
      onSelected: (value) {
        if (value != period) onPeriodChanged(value);
      },
      options: [
        for (final value in const ['day', 'week', 'month', 'all'])
          AppChipOption(
            value: value,
            label: _periodLabel(value, strings),
            chipKey: ValueKey('leaderboard-period-$value'),
          ),
      ],
    );

    return AppContentWidth(
      maxWidth: AppWidths.readable,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.screen, AppSpacing.sm, AppSpacing.screen, 0),
            child: typeSelector,
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(alignment: Alignment.centerLeft, child: periodSelector),
          const SizedBox(height: AppSpacing.sm),
        ],
      ),
    );
  }
}

String _periodLabel(String period, AppStrings strings) => switch (period) {
      'day' => strings.day,
      'week' => strings.week,
      'month' => strings.thisMonth,
      _ => strings.allTime,
    };

class _LeaderboardResults extends StatelessWidget {
  const _LeaderboardResults({
    required this.entries,
    required this.type,
    required this.strings,
    required this.currentUserId,
  });

  final List<LeaderboardEntryData> entries;
  final String type;
  final AppStrings strings;

  /// The signed-in user, whose row is highlighted; null for a guest.
  final String? currentUserId;

  @override
  Widget build(BuildContext context) {
    return AppContentWidth(
      maxWidth: AppWidths.readable,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, 20),
        children: [
          for (final entry in entries)
            _LeaderboardRow(
              entry: entry,
              type: type,
              strings: strings,
              isCurrentUser:
                  currentUserId != null && entry.user.id == currentUserId,
            ),
        ],
      ),
    );
  }
}

/// One line of the hairline list: rank, 40 px avatar, name and the score. The
/// top three are a little taller with a neutral rank badge; the signed-in
/// user's row has the grey Surface fill and the word "you".
class _LeaderboardRow extends StatelessWidget {
  const _LeaderboardRow({
    required this.entry,
    required this.type,
    required this.strings,
    required this.isCurrentUser,
  });

  final LeaderboardEntryData entry;
  final String type;
  final AppStrings strings;
  final bool isCurrentUser;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = entry.user.name ?? strings.unnamedUser;
    final top = entry.rank <= 3;
    return Material(
      color: isCurrentUser ? scheme.surfaceContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadii.photo),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/users/${entry.user.id}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: isCurrentUser
                      ? Colors.transparent
                      : scheme.outlineVariant,
                ),
              ),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: top ? 14 : 10),
              child: Row(
                children: [
                  _RankBadge(rank: entry.rank),
                  const SizedBox(width: AppSpacing.md),
                  _UserAvatar(user: entry.user, name: name, radius: 20),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _UserName(name: name, large: top),
                        if (isCurrentUser)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              strings.leaderboardYou,
                              key: const ValueKey('leaderboard-you'),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 112),
                    child: _MetricLabel(
                      text: _metricText(entry, type, strings),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({
    required this.user,
    required this.name,
    required this.radius,
  });

  final LeaderboardUserData user;
  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final initials = Text(
      _initials(name),
      style: theme.textTheme.labelLarge?.copyWith(
        color: colors.onSurface,
      ),
    );
    return CircleAvatar(
      radius: radius,
      backgroundColor: colors.surfaceContainerHigh,
      foregroundColor: colors.onSurface,
      child: user.avatarUrl == null
          ? initials
          : ClipOval(
              child: AppRemoteImage(
                user.avatarUrl!,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => initials,
              ),
            ),
    );
  }
}

class _UserName extends StatelessWidget {
  const _UserName({required this.name, required this.large});

  final String name;

  /// The top three use the Headline size.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Text(
      name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: large ? text.titleMedium : text.titleSmall,
    );
  }
}

class _MetricLabel extends StatelessWidget {
  const _MetricLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.end,
      style: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.onSurface,
      ),
    );
  }
}

String _metricText(
  LeaderboardEntryData entry,
  String type,
  AppStrings strings,
) {
  if (type == 'most_popular') {
    return strings.likeCount(entry.likeCount);
  }
  return strings.postCount(entry.observationCount);
}

/// The rank number. The top three sit on a small neutral ink badge (no gold,
/// silver or bronze); the rest are plain muted numbers.
class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.rank});

  final int rank;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final top = rank <= 3;
    return Container(
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: top
          ? BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            )
          : null,
      child: Text(
        '$rank',
        style: theme.textTheme.labelLarge?.copyWith(
          color: top ? colors.onPrimary : colors.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          height: 1.2,
        ),
      ),
    );
  }
}

class _EmptyLeaderboard extends StatelessWidget {
  const _EmptyLeaderboard({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: Icons.leaderboard_outlined,
      title: title,
      message: message,
    );
  }
}

String _initials(String name) {
  final parts = name.split(RegExp(r'\s+')).where((part) => part.isNotEmpty);
  final initials = parts.take(2).map((part) => part[0]).join();
  return initials.isEmpty ? 'MU' : initials.toUpperCase();
}
