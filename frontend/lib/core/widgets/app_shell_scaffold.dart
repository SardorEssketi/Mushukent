import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../analytics/app_analytics.dart';
import '../localization/app_strings.dart';
import '../navigation/tab_actions.dart';
import '../navigation/settings_changes_guard.dart';
import '../navigation/shell_back_handler.dart';
import '../onboarding/authenticated_onboarding_flow.dart';
import '../theme/app_design_tokens.dart';
import '../../features/lost_pets/presentation/widgets/lost_pet_follow_up_listener.dart';

/// Adaptive app shell: bottom navigation on phones, a navigation rail on
/// tablets, and an extended labelled rail on desktop browsers.
class AppShellScaffold extends ConsumerWidget {
  const AppShellScaffold({
    super.key,
    required this.navigationShell,
    required this.location,
  });

  final StatefulNavigationShell navigationShell;
  final String location;

  Future<void> _selectBranch(
    BuildContext context,
    WidgetRef ref,
    int index,
  ) async {
    if (index == navigationShell.currentIndex) {
      if (index == 0 && location == '/feed') {
        ref.read(feedScrollToTopRequestsProvider.notifier).state++;
      }
      if (index == _forumBranch && location == '/forum') {
        ref.read(forumScrollToTopRequestsProvider.notifier).state++;
      }
      return;
    }
    if (ref.read(settingsHasUnsavedChangesProvider) ||
        ref.read(editProfileHasUnsavedChangesProvider)) {
      final canLeave = await confirmLeavingSettings(context, ref);
      if (!canLeave) {
        return;
      }
    }
    navigationShell.goBranch(index, initialLocation: true);
    if (index == _forumBranch) {
      ref.read(forumTabEntriesProvider.notifier).state++;
    }
    final opened = _tabEvents[index];
    if (opened != null) ref.read(appAnalyticsProvider).track(opened);
  }

  static const _forumBranch = 3;

  /// Tab switches recorded for the retention questions (ADR-0027); Add and Profile are not.
  static const _tabEvents = {
    0: 'feed_opened',
    1: 'map_opened',
    3: 'forum_opened'
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    final hideNavigation = location.startsWith('/add/');
    final width = MediaQuery.sizeOf(context).width;
    final useRail = AppBreakpoints.isMedium(width) && !hideNavigation;
    final extended = AppBreakpoints.isExpanded(width);
    final scheme = Theme.of(context).colorScheme;

    final items = <_NavItem>[
      _NavItem(Icons.home_outlined, Icons.home_rounded, strings.feed),
      _NavItem(Icons.map_outlined, Icons.map_rounded, strings.map),
      _NavItem(Icons.add_rounded, Icons.add_rounded, strings.add,
          primary: true),
      _NavItem(Icons.forum_outlined, Icons.forum_rounded, strings.forum),
      _NavItem(
          Icons.person_outline_rounded, Icons.person_rounded, strings.profile),
    ];

    final content = AuthenticatedOnboardingFlow(
      child: LostPetFollowUpListener(child: navigationShell),
    );

    // One handler around both layouts, so a pending "Back again to exit" survives a resize.
    return ShellBackHandler(
      navigationShell: navigationShell,
      location: location,
      onBackToFeed: () =>
          _selectBranch(context, ref, ShellBackHandler.feedBranchIndex),
      child: useRail
          ? _railLayout(context, ref, items, content, extended, scheme)
          : _bottomLayout(context, ref, items, content, hideNavigation, scheme),
    );
  }

  Widget _railLayout(
    BuildContext context,
    WidgetRef ref,
    List<_NavItem> items,
    Widget content,
    bool extended,
    ColorScheme scheme,
  ) {
    return Scaffold(
      body: Row(
        children: [
          SafeArea(
            child: NavigationRail(
              extended: extended,
              minExtendedWidth: 208,
              selectedIndex: navigationShell.currentIndex,
              onDestinationSelected: (index) =>
                  _selectBranch(context, ref, index),
              labelType: extended
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.pets_rounded, color: scheme.primary),
                    if (extended) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        'Mushukistan',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              color: scheme.primary,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
              destinations: [
                for (final item in items)
                  NavigationRailDestination(
                    icon: item.navIcon(context, selected: false),
                    selectedIcon: item.navIcon(context, selected: true),
                    label: Text(item.label),
                  ),
              ],
            ),
          ),
          VerticalDivider(width: 1, color: scheme.outlineVariant),
          Expanded(child: content),
        ],
      ),
    );
  }

  Widget _bottomLayout(
    BuildContext context,
    WidgetRef ref,
    List<_NavItem> items,
    Widget content,
    bool hideNavigation,
    ColorScheme scheme,
  ) {
    return Scaffold(
      body: content,
      bottomNavigationBar: hideNavigation
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: scheme.outlineVariant)),
              ),
              child: NavigationBar(
                selectedIndex: navigationShell.currentIndex,
                onDestinationSelected: (index) =>
                    _selectBranch(context, ref, index),
                destinations: [
                  for (final item in items)
                    NavigationDestination(
                      icon: item.navIcon(context, selected: false),
                      selectedIcon: item.navIcon(context, selected: true),
                      label: item.label,
                    ),
                ],
              ),
            ),
    );
  }
}

class _NavItem {
  const _NavItem(this.icon, this.selectedIcon, this.label,
      {this.primary = false});

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool primary;

  /// Add is the product's primary action, so it gets a filled accent badge
  /// instead of a plain glyph.
  Widget navIcon(BuildContext context, {required bool selected}) {
    if (!primary) return Icon(selected ? selectedIcon : icon);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 44,
      height: 32,
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Icon(icon, color: scheme.onPrimary, size: 26),
    );
  }
}
