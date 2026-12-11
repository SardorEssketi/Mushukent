import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

String? validatedPostAuthRedirect(String? value) {
  if (value == null || value.trim().isEmpty) {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.hasScheme ||
      uri.hasAuthority ||
      !uri.path.startsWith('/') ||
      uri.path.startsWith('/login') ||
      uri.path.startsWith('/register') ||
      uri.path.startsWith('/auth-required') ||
      uri.path.startsWith('/auth-gate')) {
    return null;
  }
  return uri.toString();
}

/// What the guest was about to do: the sign-in gate says so (PLAN_BATCH3B 0.4, §8).
enum AuthGateReason { like, reply, comment, newTopic, contact, block }

AuthGateReason? parseAuthGateReason(String? value) {
  for (final reason in AuthGateReason.values) {
    if (reason.name == value) return reason;
  }
  return null;
}

String authenticationRequiredLocation(
  Uri intendedLocation, {
  AuthGateReason? reason,
}) {
  final redirect =
      validatedPostAuthRedirect(intendedLocation.toString()) ?? '/feed';
  return Uri(
    path: '/auth-required',
    queryParameters: {
      'redirect': redirect,
      if (reason != null) 'reason': reason.name,
    },
  ).toString();
}

/// Sends a guest to sign in and, afterwards, back to [returnTo] or, by default, to the page they
/// are looking at (a pushed topic or post too, not only the tab under it). [reason] picks the
/// gate's text.
void requestAuthentication(
  BuildContext context, {
  String? returnTo,
  AuthGateReason? reason,
}) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    return;
  }
  router.push(
    authenticationRequiredLocation(
      returnTo == null ? visibleRouteUri(router) : Uri.parse(returnTo),
      reason: reason,
    ),
  );
}

/// The route the user is looking at. The router's own URI only knows the declarative location; a
/// screen opened with `context.push` (the Feed's Login button) is the last match of the delegate's
/// configuration instead.
Uri visibleRouteUri(GoRouter router) {
  final configuration = router.routerDelegate.currentConfiguration;
  final declared = router.routeInformationProvider.value.uri;
  if (configuration.isEmpty) return declared;
  final visiblePath = configuration.last.matchedLocation;
  return visiblePath == declared.path ? declared : Uri(path: visiblePath);
}

String authEntryLocation(String path, String? redirect) {
  final safeRedirect = validatedPostAuthRedirect(redirect);
  return Uri(
    path: path,
    queryParameters: safeRedirect == null ? null : {'redirect': safeRedirect},
  ).toString();
}
