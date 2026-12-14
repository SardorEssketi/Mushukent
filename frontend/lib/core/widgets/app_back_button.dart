import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The AppBar back arrow of a page that is pushed over another one.
///
/// It is always visible, also on the web when the page was opened by its
/// address (a link, a bookmark, a refresh) and nothing is underneath it:
///
/// * with a page underneath it is the standard [BackButton]
///   (`Navigator.maybePop`), so a `PopScope` or a draft guard still runs;
/// * with nothing underneath it opens [fallbackLocation] through the router
///   (redirects still apply). A leave guard on the page (`PopScope` with
///   `canPop: false`) is asked first, as the system Back would do, and then
///   decides itself where to go.
///
/// Use it as the `leading` of the page's AppBar:
///
/// ```dart
/// AppBar(
///   leading: const AppBackButton(fallbackLocation: '/forum'),
///   title: Text(strings.newTopic),
/// )
/// ```
class AppBackButton extends StatelessWidget {
  const AppBackButton({super.key, required this.fallbackLocation});

  /// Where Back leads when the page has nothing underneath, e.g. `/feed`.
  final String fallbackLocation;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route?.canPop ?? false) return const BackButton();
    return IconButton(
      icon: const BackButtonIcon(),
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () {
        if (route?.popDisposition == RoutePopDisposition.doNotPop) {
          Navigator.maybePop(context);
          return;
        }
        context.go(fallbackLocation);
      },
    );
  }
}
