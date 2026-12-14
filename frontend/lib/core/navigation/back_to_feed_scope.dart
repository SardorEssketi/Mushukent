import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/app_back_button.dart';

/// Android Back on a sign-in or session page that a redirect left as the only page.
///
/// A guest who opens Add or Profile is redirected to "Account required"; the redirect replaces
/// the app shell, so nothing is left to go back to and Android would close the app. Here Back
/// opens the Feed instead, like the page's "Continue browsing" action, through the router (its
/// redirects still apply, so nothing protected opens). When a real page is underneath (the
/// Feed's Login button pushes the sign-in page), Back pops to it as usual.
///
/// Browsers handle Back through their history, so web is left alone.
class BackToFeedScope extends StatelessWidget {
  const BackToFeedScope({
    super.key,
    required this.child,
    this.location = '/feed',
  });

  final Widget child;

  /// Where Back goes when nothing is underneath: the Feed, or Login for
  /// "Forgot password", which is a step of signing in.
  final String location;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return child;
    final hasPageBelow = ModalRoute.of(context)?.canPop ?? true;
    return PopScope<Object?>(
      canPop: hasPageBelow,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) context.go(location);
      },
      child: child,
    );
  }
}

/// The AppBar back arrow of a sign-in page (UX-19). With a page underneath it is the usual back
/// button; on a page opened by its address or by a redirect it opens the Feed, as Back does.
class BackToFeedButton extends StatelessWidget {
  const BackToFeedButton({super.key});

  @override
  Widget build(BuildContext context) =>
      const AppBackButton(fallbackLocation: '/feed');
}
