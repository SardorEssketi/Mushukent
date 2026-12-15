import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../routing/auth_navigation.dart';

/// The tab a page outside the tab shell belongs to, or null for a tab page: a topic belongs to
/// the Forum, moderation pages to the Profile, every other page (posts, lost pets, rehoming,
/// profiles, the inbox) to the Feed.
String? tabRootFor(String path) {
  if (path == '/forum') return null;
  for (final root in const ['/feed', '/map', '/add', '/profile']) {
    if (path == root || path.startsWith('$root/')) return null;
  }
  if (path.startsWith('/forum/')) return '/forum';
  if (path.startsWith('/moderation')) return '/profile';
  return '/feed';
}

/// Opens the tab the visible page belongs to. Used when a page was opened by its address (a
/// shared link, a bookmark, a refresh) and nothing is underneath it (E2E-04).
void goToParentTab(BuildContext context) {
  final router = GoRouter.of(context);
  router.go(tabRootFor(visibleRouteUri(router).path) ?? '/feed');
}

/// The AppBar back arrow of a page outside the tab shell. With a page underneath it is the usual
/// back button; on a page opened by its address it leads to the page's tab instead of nowhere.
class DetailBackButton extends StatelessWidget {
  const DetailBackButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (ModalRoute.of(context)?.canPop ?? false) return const BackButton();
    return IconButton(
      icon: const BackButtonIcon(),
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () => goToParentTab(context),
    );
  }
}

/// System Back on a page outside the tab shell that was opened by its address: Android would
/// otherwise close the app. A page with something underneath pops as usual.
class DetailPageScope extends StatelessWidget {
  const DetailPageScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hasPageBelow = ModalRoute.of(context)?.canPop ?? true;
    return PopScope<Object?>(
      canPop: hasPageBelow,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) goToParentTab(context);
      },
      child: child,
    );
  }
}
