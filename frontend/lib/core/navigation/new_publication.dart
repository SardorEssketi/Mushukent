import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'tab_actions.dart';

/// The id of the lost-pet or rehoming post the user has just published: its page shows a one-time
/// "share the link" banner (PLAN_BATCH3B §6). Cleared when the banner is closed.
final justPublishedProvider = StateProvider<String?>((ref) => null);

/// After publishing (E2E-07, UX-03): the Feed, scrolled to the top, with the new publication's page
/// on top of it, so the author sees what they published and Back returns to the Feed. Takes the
/// router and container read before any await (APP-01).
void openNewPublication(
  ProviderContainer container,
  GoRouter? router,
  String path, {
  String? bannerFor,
}) {
  // No router: a screen tested on its own.
  if (router == null) return;
  router.go('/feed');
  container.read(feedScrollToTopRequestsProvider.notifier).state++;
  container.read(justPublishedProvider.notifier).state = bannerFor;
  unawaited(router.push<void>(path));
}
