export 'auth_navigation.dart' show visibleRouteUri;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../analytics/app_analytics.dart';
import '../analytics/track_on_show.dart';
import '../../features/comments/application/pending_reply.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/adoption_posts/presentation/screens/adoption_post_create_screen.dart';
import '../../features/adoption_posts/presentation/screens/adoption_post_detail_screen.dart';
import '../../features/adoption_posts/presentation/screens/adoption_post_edit_screen.dart';
import '../../features/add_observation/presentation/screens/add_observation_details_screen.dart';
import '../../features/add_observation/presentation/screens/add_observation_location_screen.dart';
import '../../features/add_observation/presentation/screens/add_observation_screen.dart';
import '../../features/add_observation/application/add_observation_controller.dart';
import '../../features/auth/presentation/screens/auth_gate_screen.dart';
import '../../features/auth/presentation/screens/auth_required_screen.dart';
import '../../features/auth/presentation/screens/session_unavailable_screen.dart';
import '../../features/auth/presentation/screens/forgot_password_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/reset_password_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/verify_email_screen.dart';
import '../../features/feed/application/pending_like.dart';
import '../../features/likes/application/like_state.dart';
import '../../features/feed/presentation/screens/feed_screen.dart';
import '../../features/forum/application/forum_providers.dart';
import '../../features/forum/presentation/screens/forum_screen.dart';
import '../../features/forum/presentation/screens/forum_topic_detail_screen.dart';
import '../../features/forum/presentation/screens/forum_topic_form_screen.dart';
import '../../features/leaderboards/presentation/screens/leaderboard_screen.dart';
import '../../features/legal/presentation/screens/legal_document_screen.dart';
import '../../features/legal/presentation/screens/legal_update_screen.dart';
import '../../features/lost_pets/presentation/screens/lost_pet_create_screen.dart';
import '../../features/lost_pets/presentation/screens/lost_pet_detail_screen.dart';
import '../../features/lost_pets/presentation/screens/lost_pet_edit_screen.dart';
import '../../features/map/presentation/screens/map_screen.dart';
import '../../features/moderation/presentation/screens/moderation_report_detail_screen.dart';
import '../../features/moderation/presentation/screens/moderation_reports_screen.dart';
import '../../features/moderation/presentation/screens/post_history_screen.dart';
import '../../features/notifications/presentation/notification_center_screen.dart';
import '../../features/notifications/application/nearby_alerts.dart';
import '../../features/notifications/data/notification_api.dart';
import '../../features/notifications/presentation/notification_settings_screen.dart';
import '../../features/moderation/presentation/screens/report_content_screen.dart';
import '../../features/posts/presentation/screens/post_detail_screen.dart';
import '../../features/posts/presentation/screens/post_edit_screen.dart';
import '../../features/profile/presentation/screens/adoption_help_screen.dart';
import '../../features/profile/presentation/screens/edit_profile_screen.dart';
import '../../features/profile/presentation/screens/my_activity_screen.dart';
import '../../features/profile/presentation/screens/about_account_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/profile/presentation/screens/public_profile_screen.dart';
import '../../features/profile/presentation/screens/feedback_screen.dart';
import '../../features/profile/presentation/screens/blocked_users_screen.dart';
import '../../features/profile/presentation/screens/settings_screen.dart';
import '../../features/profile/presentation/screens/account_security_screen.dart';
import '../../features/profile/presentation/screens/saved_posts_screen.dart';
import '../../features/profile/presentation/screens/friends_screen.dart';
import '../../features/profile/presentation/screens/user_activity_screen.dart';
import '../network/mushukistan_api.dart';
import '../navigation/back_to_feed_scope.dart';
import '../navigation/detail_page_scope.dart';
import '../navigation/not_found_screen.dart';
import '../navigation/settings_changes_guard.dart';
import '../startup/startup_log.dart';
import '../widgets/app_shell_scaffold.dart';
import '../localization/app_strings.dart';
import '../localization/auth_message_strings.dart';
import '../../features/auth/domain/auth_notice.dart';
import 'auth_navigation.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();
final _mapNavigatorKey = GlobalKey<NavigatorState>();
final _feedNavigatorKey = GlobalKey<NavigatorState>();
final _addNavigatorKey = GlobalKey<NavigatorState>();
final _forumNavigatorKey = GlobalKey<NavigatorState>();
final _profileNavigatorKey = GlobalKey<NavigatorState>();

bool _isAuthenticationEntryRoute(String path) =>
    path == '/login' || path == '/register' || path == '/auth-required';

/// Pages a guest cannot open: the redirect sends them to the sign-in gate.
bool _isProtectedLocation(String location) =>
    location.startsWith('/add') ||
    (location.startsWith('/profile') && location != '/profile/adoption-help') ||
    location.startsWith('/notifications') ||
    location == '/report' ||
    location == '/forum/new' ||
    ((location.startsWith('/posts/') ||
            location.startsWith('/lost-pets/') ||
            location.startsWith('/adoption-posts/') ||
            location.startsWith('/forum/topics/')) &&
        location.endsWith('/edit'));

/// The server ended the session (expired, revoked elsewhere, account suspended or disabled), as
/// opposed to a sign-out in this app.
bool _sessionEndedByServer(AuthState state) => switch (state.notice?.code) {
      AuthNoticeCode.sessionExpired ||
      AuthNoticeCode.accountSuspended ||
      AuthNoticeCode.accountDisabled =>
        true,
      _ => false,
    };

/// Where protected routes go while a stored session could not be confirmed (server unreachable).
/// Deliberately not the sign-in flow: the user is still signed in as far as we know.
String sessionUnavailableLocation(Uri intendedLocation) {
  final redirect =
      validatedPostAuthRedirect(intendedLocation.toString()) ?? '/feed';
  return Uri(
    path: '/session-unavailable',
    queryParameters: {'redirect': redirect},
  ).toString();
}

/// Pages owned by the sign-in, session and legal redirects. A notification never stacks on top of
/// them: the redirects decide where the user goes next.
const _gateLocations = <String>{
  '/auth-gate',
  '/auth-required',
  '/session-unavailable',
  '/legal-update',
  '/login',
  '/register',
  '/verify-email',
  '/forgot-password',
  '/reset-password',
};

/// Opens [destination] (a notification target, optionally with a query) so Back has somewhere
/// sensible to go: it is pushed on top of the screen the user is on, and a cold start is on the
/// Feed, so Back leads there. A destination that is already on screen is not opened twice:
/// returns false then, and the caller reloads that page instead.
bool openNotificationDestination(GoRouter router, String destination) {
  final target = Uri.parse(destination);
  final visible = visibleRouteUri(router);
  if (visible.path == target.path) return false;
  if (_gateLocations.contains(visible.path)) {
    router.go(destination);
    return true;
  }
  unawaited(router.push<void>(destination));
  return true;
}

/// The session ended while the app was in use: Login opens over the page with the reason, so
/// signing in again returns to the page as it was, a typed reply included (E2E-03, APP-09). Under
/// a tab a guest cannot open (Profile, Add) nothing can stay: Login replaces the pages then, and
/// signing in opens the page again.
void openLoginAfterSessionEnded(GoRouter router) {
  final visible = visibleRouteUri(router);
  if (_gateLocations.contains(visible.path)) {
    router.go('/login');
    return;
  }
  final login = authEntryLocation('/login', visible.toString());
  final base = router.routerDelegate.currentConfiguration.uri.path;
  if (base.startsWith('/moderation') || _isProtectedLocation(base)) {
    router.go(login);
    return;
  }
  unawaited(router.push<void>(login));
}

/// Lands a user who just signed in (or accepted updated terms) on [destination] so Back and the
/// tab bar work: a page outside the tabs (a topic, a post, a profile) is pushed over the tab it
/// belongs to, as a notification is; a tab page is opened directly (REV-01).
void landAfterSignIn(GoRouter router, String destination) {
  final root = tabRootFor(Uri.parse(destination).path);
  if (root == null) {
    router.go(destination);
    return;
  }
  router.go(root);
  unawaited(router.push<void>(destination));
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final location = state.uri.path;

      if (location == '/' || location == '/auth-gate') {
        return '/feed';
      }

      // Outdated legal acceptance: documents, the acceptance screen and logout stay reachable;
      // everything else waits for an explicit acceptance. Evaluated per signed-in account.
      final legalPending = authState.isAuthenticated &&
          authState.user?.legalAcceptanceRequired == true;
      if (legalPending) {
        if (location == '/legal-update' || location.startsWith('/legal/')) {
          return null;
        }
        return Uri(
          path: '/legal-update',
          queryParameters: {
            'redirect':
                validatedPostAuthRedirect(state.uri.toString()) ?? '/feed',
          },
        ).toString();
      }
      if (location == '/legal-update') {
        return validatedPostAuthRedirect(
                state.uri.queryParameters['redirect']) ??
            '/feed';
      }

      final isAuthEntryRoute = _isAuthenticationEntryRoute(location);
      final isModeratorRoute = location.startsWith('/moderation');
      final isProtectedRoute = _isProtectedLocation(location);

      if (location == '/auth-required' &&
          authState.phase == AuthPhase.sessionUnavailable) {
        // A cold load of a protected URL parks on /auth-required while the session is being
        // checked; once the check ends as "server unreachable" this is not a sign-in problem.
        return sessionUnavailableLocation(
          Uri.parse(
            validatedPostAuthRedirect(state.uri.queryParameters['redirect']) ??
                '/feed',
          ),
        );
      }

      if (location == '/session-unavailable' &&
          authState.phase != AuthPhase.sessionUnavailable) {
        // Recovered (or the session was confirmed gone): continue to where the user was going.
        return validatedPostAuthRedirect(
                state.uri.queryParameters['redirect']) ??
            '/feed';
      }

      if ((isModeratorRoute || isProtectedRoute) &&
          authState.phase == AuthPhase.sessionUnavailable) {
        return sessionUnavailableLocation(state.uri);
      }

      if (isModeratorRoute) {
        if (!authState.isAuthenticated) {
          return authenticationRequiredLocation(state.uri);
        }
        if (authState.user?.isModerator != true) {
          return '/profile';
        }
        return null;
      }

      if (isProtectedRoute && !authState.isAuthenticated) {
        if (authState.phase == AuthPhase.verificationRequired) {
          return '/verify-email';
        }
        return authenticationRequiredLocation(state.uri);
      }

      switch (authState.phase) {
        case AuthPhase.initial:
        case AuthPhase.restoring:
        case AuthPhase.sessionUnavailable:
        case AuthPhase.failure:
        case AuthPhase.unauthenticated:
        case AuthPhase.authenticating:
          return null;
        case AuthPhase.verificationRequired:
          if (isAuthEntryRoute) {
            return '/verify-email';
          }
          return null;
        case AuthPhase.authenticated:
          // A signed-in user has no use for "forgot password"; a reset link stays reachable.
          if (isAuthEntryRoute ||
              location == '/verify-email' ||
              location == '/forgot-password') {
            return validatedPostAuthRedirect(
                  state.uri.queryParameters['redirect'],
                ) ??
                '/feed';
          }
          return null;
      }
    },
    errorBuilder: (context, state) => const NotFoundScreen(),
    routes: [
      GoRoute(
        path: '/auth-gate',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AuthGateScreen(),
      ),
      // The pages below are where redirects park a route while the session is being decided, so
      // they replace the app shell and the shell comes back as soon as the answer arrives. They
      // appear without a transition: an animated one keeps the replaced shell route mounted until
      // it ends, and a shell re-added within that window would be a second owner of the shell's
      // GlobalKey (Duplicate GlobalKey).
      GoRoute(
        path: '/legal-update',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const LegalUpdateScreen(),
        ),
      ),
      GoRoute(
        path: '/session-unavailable',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const BackToFeedScope(child: SessionUnavailableScreen()),
        ),
      ),
      GoRoute(
        path: '/auth-required',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: BackToFeedScope(
            child: TrackOnShow(
              event: 'auth_gate_shown',
              properties: {
                'trigger':
                    authGateTrigger(state.uri.queryParameters['redirect'])
              },
              child: AuthRequiredScreen(
                redirect: validatedPostAuthRedirect(
                  state.uri.queryParameters['redirect'],
                ),
                reason:
                    parseAuthGateReason(state.uri.queryParameters['reason']),
              ),
            ),
          ),
        ),
      ),
      // Login, Register and Verify email also appear without a transition (APP-03): Back or a
      // tap on "Create an account" within an animation would otherwise re-add the shell while
      // the old one is still mounted.
      GoRoute(
        path: '/login',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const BackToFeedScope(child: LoginScreen()),
        ),
      ),
      GoRoute(
        path: '/register',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const BackToFeedScope(child: RegisterScreen()),
        ),
      ),
      // Password reset (RET-03). No transition, like the other auth pages (APP-03).
      GoRoute(
        path: '/forgot-password',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: BackToFeedScope(
            location: '/login',
            child: ForgotPasswordScreen(
              initialEmail:
                  state.extra is String ? state.extra as String : null,
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/reset-password',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: BackToFeedScope(
            child:
                ResetPasswordScreen(token: state.uri.queryParameters['token']),
          ),
        ),
      ),
      GoRoute(
        path: '/legal/terms',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const LegalDocumentScreen(
          documentType: LegalDocumentType.termsOfService,
        ),
      ),
      GoRoute(
        path: '/legal/privacy',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const LegalDocumentScreen(
          documentType: LegalDocumentType.privacyPolicy,
        ),
      ),
      GoRoute(
        path: '/verify-email',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) {
          final token = state.uri.queryParameters['token'];
          final screen = VerifyEmailScreen(token: token);
          // "Check your email" after sign-up; opening the link is the server's email_verified.
          // It is the only page, so Android Back opens the Feed instead of closing the app.
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: BackToFeedScope(
              child: token == null
                  ? TrackOnShow(event: 'verification_shown', child: screen)
                  : screen,
            ),
          );
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShellScaffold(
            navigationShell: navigationShell,
            location: state.uri.path,
          );
        },
        branches: [
          StatefulShellBranch(
            navigatorKey: _feedNavigatorKey,
            routes: [
              GoRoute(
                path: '/feed',
                builder: (context, state) => const FeedScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _mapNavigatorKey,
            routes: [
              GoRoute(
                path: '/map',
                builder: (context, state) {
                  final latitude = double.tryParse(
                    state.uri.queryParameters['lat'] ?? '',
                  );
                  final longitude = double.tryParse(
                    state.uri.queryParameters['lon'] ?? '',
                  );
                  final focusLocation = latitude == null || longitude == null
                      ? null
                      : GeoPoint(latitude: latitude, longitude: longitude);
                  return MapScreen(
                    focusLocation: focusLocation,
                    focusLostPetId: state.uri.queryParameters['lostPetId'],
                    focusNeedsHelp:
                        state.uri.queryParameters['focus'] == 'needs_help',
                  );
                },
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _addNavigatorKey,
            routes: [
              GoRoute(
                path: '/add',
                builder: (context, state) => const AddObservationScreen(),
                routes: [
                  GoRoute(
                    path: 'entry',
                    builder: (context, state) =>
                        const AddObservationDetailsScreen(),
                  ),
                  GoRoute(
                    path: 'details',
                    builder: (context, state) =>
                        const AddObservationDetailsScreen(),
                  ),
                  GoRoute(
                    path: 'location',
                    builder: (context, state) =>
                        const AddObservationLocationScreen(),
                  ),
                  GoRoute(
                    path: 'lost-pet',
                    builder: (context, state) => const LostPetCreateScreen(),
                  ),
                  GoRoute(
                    path: 'adoption',
                    builder: (context, state) =>
                        const AdoptionPostCreateScreen(),
                  ),
                  GoRoute(
                    path: 'success',
                    redirect: (context, state) => '/feed',
                  ),
                ],
              ),
            ],
          ),
          // Forum tab (ADR-0026), in the position the Leaderboard tab had.
          StatefulShellBranch(
            navigatorKey: _forumNavigatorKey,
            routes: [
              GoRoute(
                path: '/forum',
                builder: (context, state) => const ForumScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: _profileNavigatorKey,
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => const ProfileScreen(),
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (context, state) => EditProfileScreen(
                      returnTo: EditProfileScreen.validReturn(
                          state.uri.queryParameters['return']),
                    ),
                  ),
                  // The guide is public (QA W4): the old address opens it for guests too.
                  GoRoute(
                    path: 'adoption-help',
                    redirect: (context, state) => '/adoption-guide',
                  ),
                  // Old "My ..." list routes open the matching Your activity tab, so
                  // links and notifications pointing at them keep working.
                  GoRoute(
                    path: 'lost-pets',
                    redirect: (context, state) =>
                        MyActivityTab.lostPets.location,
                  ),
                  GoRoute(
                    path: 'adoption-posts',
                    redirect: (context, state) =>
                        MyActivityTab.rehoming.location,
                  ),
                  GoRoute(
                    path: 'feedback',
                    builder: (context, state) => const FeedbackScreen(),
                  ),
                  GoRoute(
                    path: 'settings',
                    builder: (context, state) => const SettingsScreen(),
                    routes: [
                      GoRoute(
                        path: 'security',
                        builder: (context, state) =>
                            const AccountSecurityScreen(),
                      ),
                      GoRoute(
                        path: 'notifications',
                        // Android-only page; elsewhere back to Settings.
                        redirect: (context, state) =>
                            ref.read(nearbyAlertsAndroidProvider)
                                ? null
                                : '/profile/settings',
                        builder: (context, state) =>
                            const NotificationSettingsScreen(),
                      ),
                      GoRoute(
                        path: 'blocked-users',
                        builder: (context, state) => const BlockedUsersScreen(),
                      ),
                      GoRoute(
                        path: 'about-account',
                        builder: (context, state) => const AboutAccountScreen(),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'observations',
                    builder: (context, state) {
                      final user = ref.read(currentUserProvider);
                      return UserPostsScreen(
                        userId: user?.id ?? '',
                        isCurrentUser: true,
                      );
                    },
                  ),
                  GoRoute(
                    path: 'saved-posts',
                    builder: (context, state) => const SavedPostsScreen(),
                  ),
                  GoRoute(
                    path: 'friends',
                    builder: (context, state) => const FriendsScreen(),
                  ),
                  GoRoute(
                    path: 'activity',
                    builder: (context, state) => MyActivityScreen(
                      initialTab: MyActivityTab.fromQuery(
                          state.uri.queryParameters['tab']),
                      openFirstWithItems:
                          state.uri.queryParameters['tab'] == null,
                    ),
                  ),
                  GoRoute(
                    path: 'cat-posts',
                    redirect: (context, state) => MyActivityTab.cats.location,
                  ),
                  GoRoute(
                    path: 'needs-help-posts',
                    redirect: (context, state) =>
                        MyActivityTab.needsHelp.location,
                  ),
                  GoRoute(
                    path: 'comments',
                    builder: (context, state) {
                      final user = ref.read(currentUserProvider);
                      return UserCommentsScreen(
                        userId: user?.id ?? '',
                        isCurrentUser: true,
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/notifications',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => DetailPageScope(
          child: NotificationCenterScreen(
            openNotificationId: state.uri.queryParameters['open'],
          ),
        ),
        routes: [
          GoRoute(
            path: 'settings',
            redirect: (context, state) => '/profile/settings/notifications',
          ),
        ],
      ),
      GoRoute(
        path: '/users/:userId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          return DetailPageScope(
            child: PublicProfileScreen(
                userId: state.pathParameters['userId'] ?? ''),
          );
        },
      ),
      GoRoute(
        path: '/users/:userId/observations',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          return DetailPageScope(
            child: UserPostsScreen(
              userId: state.pathParameters['userId'] ?? '',
              isCurrentUser: false,
            ),
          );
        },
      ),
      GoRoute(
        path: '/users/:userId/comments',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          return DetailPageScope(
            child: UserCommentsScreen(
              userId: state.pathParameters['userId'] ?? '',
              isCurrentUser: false,
            ),
          );
        },
      ),
      GoRoute(
        path: '/adoption-guide',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            const DetailPageScope(child: AdoptionHelpScreen()),
      ),
      // The Leaderboard left the bottom navigation; it opens from the trophy in
      // the Feed header. Same path, so existing links keep working.
      GoRoute(
        path: '/leaderboards',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            const DetailPageScope(child: LeaderboardScreen()),
      ),
      GoRoute(
        path: '/forum/new',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const TrackOnShow(
          event: 'post_create_started',
          properties: {'post_type': 'forum_topic'},
          child: ForumTopicCreateScreen(),
        ),
      ),
      GoRoute(
        path: '/forum/topics/:topicId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => DetailPageScope(
          child: ForumTopicDetailScreen(
            topicId: state.pathParameters['topicId'] ?? '',
            focusComments: state.uri.queryParameters['comments'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: '/forum/topics/:topicId/edit',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => ForumTopicEditScreen(
          topicId: state.pathParameters['topicId'] ?? '',
        ),
      ),
      GoRoute(
        path: '/posts/:postId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => DetailPageScope(
          child: PostDetailScreen(
            postId: state.pathParameters['postId'] ?? '',
            focusComments: state.uri.queryParameters['comments'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: '/posts/:postId/edit',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            PostEditScreen(postId: state.pathParameters['postId'] ?? ''),
      ),
      GoRoute(
        path: '/lost-pets/:lostPetId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => DetailPageScope(
          child: LostPetDetailScreen(
            lostPetId: state.pathParameters['lostPetId'] ?? '',
            focusComments: state.uri.queryParameters['comments'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: '/lost-pets/:lostPetId/edit',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => LostPetEditScreen(
          lostPetId: state.pathParameters['lostPetId'] ?? '',
        ),
      ),
      GoRoute(
        path: '/adoption-posts/:adoptionPostId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => DetailPageScope(
          child: AdoptionPostDetailScreen(
            adoptionPostId: state.pathParameters['adoptionPostId'] ?? '',
            focusComments: state.uri.queryParameters['comments'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: '/adoption-posts/:adoptionPostId/edit',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => AdoptionPostEditScreen(
          adoptionPostId: state.pathParameters['adoptionPostId'] ?? '',
        ),
      ),
      GoRoute(
        path: '/report',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => ReportContentScreen(
          initialTargetType: state.uri.queryParameters['type'],
          initialTargetId: state.uri.queryParameters['id'],
          initialTargetLabel: state.uri.queryParameters['label'],
        ),
      ),
      GoRoute(
        path: '/moderation/reports',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            const DetailPageScope(child: ModerationReportsScreen()),
      ),
      GoRoute(
        path: '/moderation/reports/:reportId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => ModerationReportDetailScreen(
          reportId: state.pathParameters['reportId'] ?? '',
        ),
      ),
      GoRoute(
        path: '/moderation/posts/:postId/history',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            PostHistoryScreen(postId: state.pathParameters['postId'] ?? ''),
      ),
    ],
  );

  logStartupStage('Router ready');

  ref.listen<AuthState>(authControllerProvider, (previous, authState) {
    if (previous?.user?.id != authState.user?.id) {
      ref.read(editProfileHasUnsavedChangesProvider.notifier).state = false;
      ref.invalidate(profileMeProvider);
      ref.invalidate(feedPostsProvider);
      ref.invalidate(postLikeOverridesProvider);
      ref.invalidate(likeOverridesProvider);
      ref.invalidate(savedPostOverridesProvider);
      ref.invalidate(addObservationControllerProvider);
      ref.invalidate(lostPetMutationOverridesProvider);
      ref.invalidate(deletedLostPetIdsProvider);
      ref.invalidate(resolvedLostPetIdsProvider);
      ref.invalidate(adoptionMutationOverridesProvider);
      ref.invalidate(deletedAdoptionIdsProvider);
      ref.invalidate(resolvedAdoptionIdsProvider);
      // Viewer-specific: blocks hide topics, and the badge counts this account's inbox.
      ref.invalidate(forumTopicsProvider);
      ref.invalidate(unreadNotificationCountProvider);
      if (previous?.user != null) {
        // Signed out or switched: later anonymous events start a new identity (REV-07).
        unawaited(ref.read(appAnalyticsProvider).resetInstallId());
        // A like asked for by someone else is not this account's.
        ref.read(pendingLikeProvider.notifier).state = null;
        ref.read(pendingReplyProvider.notifier).state = null;
      }
    }
    if (previous?.isAuthenticated == true &&
        (authState.phase == AuthPhase.unauthenticated ||
            authState.phase == AuthPhase.failure)) {
      if (_sessionEndedByServer(authState)) {
        openLoginAfterSessionEnded(router);
      } else {
        router.go('/feed');
      }
      return;
    }
    // A stored session refused at start-up (or after "server unreachable"): the app goes on as a
    // guest, as before, and says why, with a way to sign in again (APP-09).
    if (authState.phase == AuthPhase.unauthenticated &&
        _sessionEndedByServer(authState) &&
        (previous?.phase == AuthPhase.restoring ||
            previous?.phase == AuthPhase.sessionUnavailable)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = _rootNavigatorKey.currentContext;
        final notice = ref.read(authControllerProvider).notice;
        final text = ref.read(authMessageStringsProvider).notice(notice);
        if (context == null || text == null) return;
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(text),
            action: SnackBarAction(
              label: ref.read(appStringsProvider).login,
              onPressed: () => unawaited(router.push<void>(authEntryLocation(
                  '/login', visibleRouteUri(router).toString()))),
            ),
          ));
      });
    }
    // The router's URI only knows the declarative location. A screen opened with `context.push`
    // (the Feed's Login button) is not part of it, so the visible route is the last match of the
    // delegate's configuration, which includes pushed pages.
    final currentUri = visibleRouteUri(router);
    // Sign-up (or a sign-in with an unverified address) ends on "check your email" from every
    // entry point. The redirect below only sees the declarative location, so a Register or Login
    // page pushed over a tab (the Feed's welcome card) would stay on the filled form (QA P1).
    if (authState.phase == AuthPhase.verificationRequired &&
        previous?.phase != AuthPhase.verificationRequired &&
        _isAuthenticationEntryRoute(currentUri.path)) {
      router.go('/verify-email');
      return;
    }
    final isAuthEntryRoute = _isAuthenticationEntryRoute(currentUri.path) ||
        currentUri.path == '/verify-email' ||
        currentUri.path == '/forgot-password';

    if (authState.isAuthenticated && isAuthEntryRoute) {
      final destination = validatedPostAuthRedirect(
            currentUri.queryParameters['redirect'],
          ) ??
          '/feed';
      // A finished session check (a page opened by its address while the session was being
      // restored) keeps that address. Only an actual sign-in lands over a tab.
      final restored = switch (previous?.phase) {
        null ||
        AuthPhase.initial ||
        AuthPhase.restoring ||
        AuthPhase.sessionUnavailable =>
          true,
        _ => false,
      };
      if (restored || authState.user?.legalAcceptanceRequired == true) {
        // For outdated terms the redirect shows them first and keeps the destination.
        router.go(destination);
        return;
      }
      // The gate opened Login over the page the guest was on: go back to it as it was, so the
      // Feed keeps its position and a post its scroll (PLAN_BATCH3B 0.4). After this frame:
      // the sign-in that triggered this listener is still finishing on the Login page.
      final under = pageUnderPushedTop(router);
      if (under != null && under.path == Uri.parse(destination).path) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (router.canPop()) router.pop();
        });
      } else {
        landAfterSignIn(router, destination);
      }
      unawaited(replayPendingLike(ref, onLiked: () {
        final context = _rootNavigatorKey.currentContext;
        if (context == null) return;
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
              content: Text(ref.read(appStringsProvider).likeApplied)));
      }));
      return;
    }
    if (currentUri.path == '/legal-update' &&
        authState.isAuthenticated &&
        authState.user?.legalAcceptanceRequired != true) {
      landAfterSignIn(
        router,
        validatedPostAuthRedirect(currentUri.queryParameters['redirect']) ??
            '/feed',
      );
      return;
    }

    router.refresh();
  });
  ref.onDispose(router.dispose);
  return router;
});
