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
import 'brand_header.dart';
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

    // Outline icons; the filled twin marks the active tab.
    final items = <_NavItem>[
      _NavItem(Icons.home_outlined, Icons.home_rounded, strings.feed),
      _NavItem(Icons.map_outlined, Icons.map_rounded, strings.map),
      _NavItem(Icons.add_rounded, Icons.add_rounded, strings.add,
          primary: true),
      _NavItem(Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded,
          strings.forum),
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
                child: BrandWordmark(compact: !extended),
              ),
              destinations: [
                for (final item in items)
                  NavigationRailDestination(
                    icon: item.navIcon(context, selected: false, rail: true),
                    selectedIcon:
                        item.navIcon(context, selected: true, rail: true),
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
                  for (var i = 0; i < items.length; i++)
                    if (items[i].primary)
                      _AddDestination(
                        item: items[i],
                        selected: navigationShell.currentIndex == i,
                        onTap: () => _selectBranch(context, ref, i),
                      )
                    else
                      NavigationDestination(
                        icon: items[i].navIcon(context, selected: false),
                        selectedIcon: items[i].navIcon(context, selected: true),
                        label: items[i].label,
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

  /// Add is the product's primary action: a rounded square instead of a plain
  /// glyph. One rule in both themes, on the bottom bar and the rail: the
  /// theme's primary fill (ink with a white glyph in the light theme,
  /// near-white with an ink glyph in the dark theme) while another tab is
  /// open, and the accent fill only while Add itself is open.
  Widget navIcon(
    BuildContext context, {
    required bool selected,
    bool rail = false,
  }) {
    if (!primary) return Icon(selected ? selectedIcon : icon);
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    return Container(
      key: const ValueKey('nav-add-button'),
      width: rail ? 44 : 52,
      height: rail ? 34 : 40,
      decoration: BoxDecoration(
        color: selected ? colors.accent : scheme.primary,
        borderRadius: BorderRadius.circular(rail ? 12 : 14),
      ),
      child: Icon(
        icon,
        color: selected ? colors.onAccent : scheme.onPrimary,
        size: 24,
      ),
    );
  }
}

/// The Add button of the bottom bar: the rounded square alone, centred, with
/// no text under it. Its name stays available as a tooltip and to assistive
/// technology, which also hears whether it is the open tab.
class _AddDestination extends NavigationDestination {
  _AddDestination({
    required this.item,
    required this.selected,
    required this.onTap,
  }) : super(icon: const SizedBox.shrink(), label: item.label);

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: item.label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Tooltip(
          message: item.label,
          child: InkResponse(
            onTap: onTap,
            radius: 36,
            child: Center(child: item.navIcon(context, selected: selected)),
          ),
        ),
      ),
    );
  }
}
