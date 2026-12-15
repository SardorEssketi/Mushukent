import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';

import '../../../core/analytics/app_analytics.dart';
import '../../../core/routing/app_router.dart';
import '../../auth/application/auth_controller.dart';
import '../data/notification_api.dart';
import '../presentation/notification_center_screen.dart';
import '../presentation/nearby_alert_privacy.dart';
import '../presentation/notification_strings.dart';
import 'nearby_alerts.dart';
import 'notification_target_refresh.dart';
import '../../../core/navigation/app_dialog_queue.dart';

class AndroidPushConfiguration {
  static const enabled = bool.fromEnvironment('ENABLE_ANDROID_PUSH');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> initialize() async {
    if (!supported || !enabled) return;
    // Android's native default app is configured by google-services.json.
    await Firebase.initializeApp();
  }

  static bool get ready => supported && enabled && Firebase.apps.isNotEmpty;
}

enum DevicePushPermission {
  web,
  unavailable,
  notDetermined,
  denied,
  deniedPermanently,
  allowed,
}

final devicePushAccessProvider = Provider<DevicePushAccess>((ref) {
  return DevicePushAccess();
});

class DevicePushAccess {
  static const _settingsChannel =
      MethodChannel('mushukistan/notification_settings');

  bool get available => AndroidPushConfiguration.ready;

  // Android 13+ reports denied both before the first prompt and after denial.
  // A local one-time disclosure marker prevents repeated requests.
  static bool shouldExplainPermission(DevicePushPermission status,
          {required bool alreadyAsked}) =>
      !alreadyAsked &&
      (status == DevicePushPermission.notDetermined ||
          status == DevicePushPermission.denied);

  Future<DevicePushPermission> status() async {
    if (!AndroidPushConfiguration.supported) return DevicePushPermission.web;
    if (!AndroidPushConfiguration.ready) {
      final status = await _settingsChannel
          .invokeMethod<String>('notificationPermissionStatus');
      return status == 'allowed'
          ? DevicePushPermission.allowed
          : DevicePushPermission.denied;
    }
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    return switch (settings.authorizationStatus) {
      AuthorizationStatus.authorized ||
      AuthorizationStatus.provisional =>
        DevicePushPermission.allowed,
      AuthorizationStatus.notDetermined => DevicePushPermission.notDetermined,
      AuthorizationStatus.deniedPermanently =>
        DevicePushPermission.deniedPermanently,
      AuthorizationStatus.denied => DevicePushPermission.denied,
    };
  }

  Future<bool> requestPermission() => AndroidPushService.requestPermission();

  Future<void> openSettings() async {
    if (!AndroidPushConfiguration.supported) return;
    await _settingsChannel.invokeMethod<void>('openNotificationSettings');
  }
}

/// Bumped after the user grants push permission so the lifecycle registers
/// the device token right away.
final pushPermissionGrantsProvider = StateProvider<int>((ref) => 0);

/// The deferred notification prompts, shown at a natural moment (Lost Pets,
/// notification settings, after a first post, topic or reply) instead of after
/// registration or launch.
/// Each prompt appears at most once per account; a dismissal is remembered
/// and the settings screens stay available. Returns true if the push prompt
/// was shown (so callers can skip their own fallback).
/// Where the app asks for notification permission. After a first post, topic or reply the
/// dialog says what the user will be told about (RET-01); never at launch.
enum PushPromptContext {
  post('post'),
  adoptionPost('adoption_post'),
  forumTopic('forum_topic'),
  comment('comment'),
  lostPet('lost_pet'),
  settings('settings');

  const PushPromptContext(this.analyticsKey);
  final String analyticsKey;

  /// The one-line reason shown above the question, or null for the generic dialog.
  String? reasonKey() => switch (this) {
        post || adoptionPost => 'permission_reason_post',
        forumTopic => 'permission_reason_forum_topic',
        comment => 'permission_reason_comment',
        lostPet || settings => null,
      };
}

/// Set by a screen after a successful post, topic or reply; [NotificationLifecycle] then asks
/// for permission once the screen has moved on, so the asking screen needs no context or ref
/// after its own await.
final pushPromptRequestProvider =
    StateProvider<PushPromptContext?>((ref) => null);

/// Asks for notification permission after a success in [promptContext], at most once per
/// account (the shared "asked" marker). Safe to call from any signed-in success path.
void requestPushPromptAfterSuccess(
    WidgetRef ref, PushPromptContext promptContext) {
  ref.read(pushPromptRequestProvider.notifier).state = promptContext;
}

Future<bool> askForNotificationsOnce(BuildContext context, WidgetRef ref,
    {bool includeNearby = true,
    PushPromptContext promptContext = PushPromptContext.lostPet}) async {
  try {
    // The app always has a session controller by now. Reading the user must
    // not create one (and its restore timers) for a screen shown on its own.
    if (!ref.exists(authControllerProvider)) return false;
    final user = ref.read(currentUserProvider)?.id;
    if (user == null) return false;
    final consent = ref.read(nearbyConsentStoreProvider);
    final copy = ref.read(notificationStringsProvider);
    final dialogs = ref.read(appDialogQueueProvider);
    // context.mounted first: ref must not be read after the widget is gone.
    bool stillCurrent() =>
        context.mounted && ref.read(currentUserProvider)?.id == user;

    if (includeNearby &&
        ref.read(nearbyAlertsAndroidProvider) &&
        await consent.read(user) == null) {
      if (!context.mounted || !stillCurrent()) return false;
      final granted = await dialogs.run(() async => context.mounted
              ? await discloseNearbyAlerts(context, copy)
              : null) ??
          false;
      if (!stillCurrent()) return false;
      await ref.read(nearbyAlertsProvider).setConsent(user, granted);
    }

    final access = ref.read(devicePushAccessProvider);
    if (!access.available || !stillCurrent()) return false;
    if (!DevicePushAccess.shouldExplainPermission(await access.status(),
        alreadyAsked: await consent.pushAsked(user))) {
      return false;
    }
    if (!stillCurrent()) return false;
    await consent.markPushAsked(user);
    if (!context.mounted || !stillCurrent()) return false;
    final analytics = ref.read(appAnalyticsProvider);
    final where = {'context': promptContext.analyticsKey};
    analytics.track('push_permission_prompted', where);
    final reasonKey = promptContext.reasonKey();
    final allowed = await dialogs.run<bool?>(() async {
      if (!context.mounted) return null;
      return showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              content: reasonKey == null
                  ? Text(copy.get('permission_context'))
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(copy.get(reasonKey)),
                        const SizedBox(height: 12),
                        Text(copy.get('permission_context')),
                      ],
                    ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(copy.get('cancel'))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(copy.get('allow'))),
              ],
            ));
    });
    var granted = false;
    if (allowed == true && stillCurrent()) {
      // The grant notifier is app-wide; read it before the system dialog so a
      // disposed screen cannot break token registration.
      final grants = ref.read(pushPermissionGrantsProvider.notifier);
      granted = await access.requestPermission();
      if (granted) grants.state++;
    }
    analytics.track('push_permission_answered',
        {...where, 'accepted': allowed == true, 'granted': granted});
    return true;
  } catch (_) {
    // Prompts are advisory; storage/channel failures must not break screens.
    return false;
  }
}

class AndroidPushService {
  static const _storage = FlutterSecureStorage();
  static const _tokenKey = 'registered_android_push_token';
  static const _userKey = 'registered_android_push_user';

  static Future<bool> authorized() async {
    if (!AndroidPushConfiguration.ready) return false;
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  static Future<bool> requestPermission() async {
    if (!AndroidPushConfiguration.ready) return false;
    final settings = await FirebaseMessaging.instance.requestPermission();
    final allowed =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
    if (allowed) await FirebaseMessaging.instance.setAutoInitEnabled(true);
    return allowed;
  }

  static Future<String?> token() async {
    if (!await authorized()) return null;
    await retryPendingRevocation();
    await FirebaseMessaging.instance.setAutoInitEnabled(true);
    return FirebaseMessaging.instance.getToken();
  }

  static Future<void> retryPendingRevocation() async {
    if (!AndroidPushConfiguration.ready ||
        await _storage.read(key: _userKey) != null ||
        await _storage.read(key: _tokenKey) == null) {
      return;
    }
    await FirebaseMessaging.instance.setAutoInitEnabled(false);
    await FirebaseMessaging.instance.deleteToken();
    await _storage.delete(key: _tokenKey);
  }

  static Future<String?> tokenForLogout() async {
    if (!AndroidPushConfiguration.supported) return null;
    return _storage.read(key: _tokenKey);
  }

  static Future<void> register(
      NotificationApi api, String userId, String token) async {
    final priorUser = await _storage.read(key: _userKey);
    final priorToken = await _storage.read(key: _tokenKey);
    await api.registerToken(
      token,
      previousToken:
          priorUser == userId && priorToken != token ? priorToken : null,
    );
    await _storage.write(key: _tokenKey, value: token);
    await _storage.write(key: _userKey, value: userId);
  }

  static Future<void> clearRegisteredToken() async {
    if (!AndroidPushConfiguration.supported) return;
    try {
      if (AndroidPushConfiguration.ready) {
        await FirebaseMessaging.instance.setAutoInitEnabled(false);
        await FirebaseMessaging.instance.deleteToken();
        await _storage.delete(key: _tokenKey);
      }
    } finally {
      // Keep the token if native revocation failed so a later launch can retry.
      await _storage.delete(key: _userKey);
    }
  }

  static Future<void> revokeIfPermissionDenied(NotificationApi api) async {
    if (!AndroidPushConfiguration.ready || await authorized()) return;
    final token = await _storage.read(key: _tokenKey);
    if (token == null) return;
    try {
      await api.unregisterToken(token);
    } catch (_) {
      // A later FCM invalid-token response also retires the server record.
    }
    await clearRegisteredToken();
  }
}

/// How long after a successful post, topic or reply the permission dialog appears.
const pushPromptDelay = Duration(milliseconds: 600);

class NotificationLifecycle extends ConsumerStatefulWidget {
  const NotificationLifecycle(
      {super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<NotificationLifecycle> createState() =>
      _NotificationLifecycleState();
}

class _NotificationLifecycleState extends ConsumerState<NotificationLifecycle>
    with WidgetsBindingObserver {
  String? _activeUser;
  String? _registeredUser;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _openSubscription;
  RemoteMessage? _pendingOpen;
  Timer? _unreadTimer;
  late final NearbyAlerts _nearby;

  @override
  void initState() {
    super.initState();
    _nearby = ref.read(nearbyAlertsProvider);
    final initialLifecycle = WidgetsBinding.instance.lifecycleState;
    _nearby.foreground(initialLifecycle == null ||
        initialLifecycle == AppLifecycleState.resumed);
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual<PushPromptContext?>(pushPromptRequestProvider,
        (previous, next) {
      if (next == null) return;
      ref.read(pushPromptRequestProvider.notifier).state = null;
      unawaited(_promptAfterSuccess(next));
    });
    ref.listenManual<int>(pushPermissionGrantsProvider, (previous, next) {
      if (_activeUser != null) {
        unawaited(_sync(_activeUser!, forceRegistration: true));
      }
    });
    unawaited(AndroidPushService.retryPendingRevocation().catchError((_) {}));
    _unreadTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_activeUser != null) ref.invalidate(unreadNotificationCountProvider);
    });
    if (AndroidPushConfiguration.ready) {
      _tokenSubscription =
          FirebaseMessaging.instance.onTokenRefresh.listen((_) {
        if (_activeUser != null) {
          unawaited(_sync(_activeUser!, forceRegistration: true));
        }
      });
      _messageSubscription = FirebaseMessaging.onMessage.listen((_) {
        ref.invalidate(unreadNotificationCountProvider);
      });
      _openSubscription =
          FirebaseMessaging.onMessageOpenedApp.listen(_handlePush);
      FirebaseMessaging.instance.getInitialMessage().then((message) {
        if (message != null && mounted) _handlePush(message);
      });
    }
  }

  /// Waits for the screen change and the confirmation message to settle, then asks over
  /// whatever page is now visible.
  Future<void> _promptAfterSuccess(PushPromptContext promptContext) async {
    await Future<void>.delayed(pushPromptDelay);
    if (!mounted) return;
    final navigator = widget.router.routerDelegate.navigatorKey.currentContext;
    if (navigator == null || !navigator.mounted) return;
    // A published lost-pet listing is also when nearby alerts are offered (QA P6).
    await askForNotificationsOnce(navigator, ref,
        includeNearby: promptContext == PushPromptContext.lostPet,
        promptContext: promptContext);
  }

  void _handlePush(RemoteMessage message) {
    if (!mounted) return;
    final phase = ref.read(authControllerProvider).phase;
    if (phase == AuthPhase.initial || phase == AuthPhase.restoring) {
      _pendingOpen = message;
      return;
    }
    _openPush(message);
  }

  void _openPush(RemoteMessage message) {
    if (!mounted) return;
    final pushKind = message.data['kind'];
    // The server keeps only known notification kinds.
    ref.read(appAnalyticsProvider).track(
        'notification_opened', {if (pushKind is String) 'type': pushKind});
    final notificationId = message.data['notification_id'];
    if (notificationId != null &&
        RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(notificationId) &&
        ref.read(authControllerProvider).isAuthenticated) {
      unawaited(ref
          .read(notificationApiProvider)
          .markRead(notificationId)
          .then((_) => ref.invalidate(unreadNotificationCountProvider))
          .catchError((_) {}));
    }
    if (message.data['kind'] == 'lost_pet_followup' ||
        message.data['kind'] == 'adoption_followup') {
      // The existing feed shell checks the persisted due follow-ups on entry.
      final auth = ref.read(authControllerProvider);
      // An unconfirmed (server unreachable) session is still a signed-in user: never send
      // them to the sign-in page.
      widget.router.go(
        auth.isAuthenticated || auth.hasUnconfirmedSession ? '/feed' : '/login',
      );
      return;
    }
    if (message.data['kind'] == 'inactivity') {
      widget.router.go('/feed');
      return;
    }
    if (message.data['kind'] == 'publication_removed') {
      // The publication was removed: open the inbox with its notice (reason, rules, QA P9)
      // instead of a dead link.
      final id = message.data['notification_id'];
      openNotificationDestination(
        widget.router,
        id == null
            ? '/notifications'
            : Uri(path: '/notifications', queryParameters: {'open': id})
                .toString(),
      );
      return;
    }
    final kind = message.data['target_kind'];
    final id = message.data['target_id'];
    final path =
        kind == null || id == null ? null : notificationTargetPath(kind, id);
    final destination = path != null &&
            (message.data['kind'] == 'comment' ||
                message.data['kind'] == 'reply')
        ? '$path?comments=1'
        : path;
    final opened = destination ?? '/notifications';
    if (!openNotificationDestination(widget.router, opened)) {
      refreshNotificationTarget(ref, Uri.parse(opened));
    }
  }

  Future<void> _sync(String userId, {bool forceRegistration = false}) async {
    try {
      await ref.read(notificationApiProvider).recordActivity();
    } catch (_) {
      // Activity reporting is advisory; do not block the app.
    }
    if (!forceRegistration && mounted && _activeUser == userId) {
      // No disclosure here: login/launch must not prompt. The one-time prompts
      // live in askForNotificationsOnce (Lost Pets, notification settings).
      await _nearby.sync(userId);
    }
    if (!mounted || _activeUser != userId) return;
    if (!AndroidPushConfiguration.ready) {
      return;
    }
    try {
      if (!await AndroidPushService.authorized()) {
        await AndroidPushService.revokeIfPermissionDenied(
          ref.read(notificationApiProvider),
        );
        _registeredUser = null;
        return;
      }
      if (_registeredUser == userId && !forceRegistration) return;
      final token = await AndroidPushService.token();
      if (token != null && mounted && _activeUser == userId) {
        await AndroidPushService.register(
          ref.read(notificationApiProvider),
          userId,
          token,
        );
        _registeredUser = userId;
      }
    } catch (_) {
      // Token registration can retry on the next authenticated resume.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _nearby.foreground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed && _activeUser != null) {
      unawaited(_sync(_activeUser!));
      ref.invalidate(unreadNotificationCountProvider);
    } else if (state == AppLifecycleState.paused && _activeUser != null) {
      // Record the end of a long foreground session when possible.
      unawaited(ref
          .read(notificationApiProvider)
          .recordActivity()
          .catchError((_) {}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final phase =
        ref.watch(authControllerProvider.select((state) => state.phase));
    if (_pendingOpen != null &&
        phase != AuthPhase.initial &&
        phase != AuthPhase.restoring) {
      final pending = _pendingOpen!;
      _pendingOpen = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _handlePush(pending));
    }
    final user = ref.watch(currentUserProvider);
    if (_activeUser != user?.id) {
      _activeUser = user?.id;
      _nearby.activate(_activeUser);
      _registeredUser = null;
      if (_activeUser != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _activeUser != null) unawaited(_sync(_activeUser!));
        });
      }
    }
    return widget.child;
  }

  @override
  void dispose() {
    _nearby.activate(null);
    WidgetsBinding.instance.removeObserver(this);
    _tokenSubscription?.cancel();
    _messageSubscription?.cancel();
    _openSubscription?.cancel();
    _unreadTimer?.cancel();
    super.dispose();
  }
}
