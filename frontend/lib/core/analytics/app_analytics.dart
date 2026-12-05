import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../network/api_error.dart';
import '../network/mushukistan_api.dart';
import '../network/publication_retry.dart';

/// Product events for the retention questions (ADR-0027).
///
/// The app embeds no analytics SDK. Events go to our own server (`POST /analytics/events`),
/// which keeps only whitelisted names and closed-set values and forwards them to PostHog. Never
/// pass free text, ids, URLs or anything a user typed as a property: the server would drop it,
/// and it should not leave the device in the first place.
///
/// Sending is fire-and-forget: events tracked in the same turn of the event loop go out as one
/// batch, a failed batch is dropped, and nothing here can affect a screen.
class AppAnalytics {
  AppAnalytics({
    required AnalyticsSender sender,
    required InstallIdStore installIds,
    DateTime Function()? clock,
  })  : _sender = sender,
        _installIds = installIds,
        _clock = clock ?? DateTime.now,
        enabled = true;

  /// Tracks nothing. The default outside the real app (widget tests, previews).
  AppAnalytics.disabled()
      : _sender = null,
        _installIds = null,
        _clock = DateTime.now,
        enabled = false;

  /// The server accepts at most this many events per request.
  static const maxBatch = 20;

  /// Older events are dropped when the server is unreachable for a long time.
  static const maxQueued = 100;

  final bool enabled;
  final AnalyticsSender? _sender;
  final InstallIdStore? _installIds;
  final DateTime Function() _clock;
  final _queue = <Map<String, Object>>[];
  bool _scheduled = false;
  Future<void> _sending = Future.value();

  void track(String name, [Map<String, Object> properties = const {}]) {
    if (!enabled) return;
    _queue.add({
      'name': name,
      if (properties.isNotEmpty) 'properties': Map.of(properties),
      'timestamp': _clock().toUtc().toIso8601String(),
    });
    if (_queue.length > maxQueued) {
      _queue.removeRange(0, _queue.length - maxQueued);
    }
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      unawaited(flush());
    });
  }

  /// Starts a new anonymous identity, so events after sign-out are not merged into the account
  /// that just left (REV-07). Called when the signed-in account changes or signs out.
  Future<void> resetInstallId() async {
    if (!enabled) return;
    try {
      await _installIds!.rotate();
    } catch (_) {
      // Analytics must never affect the app.
    }
  }

  /// Sends everything queued so far, after any batch already on its way.
  Future<void> flush() => _sending = _sending.then((_) => _drain());

  Future<void> _drain() async {
    while (_queue.isNotEmpty) {
      final count = _queue.length < maxBatch ? _queue.length : maxBatch;
      final batch = _queue.sublist(0, count);
      _queue.removeRange(0, count);
      try {
        final installId = await _installIds!.read();
        await _sender!(installId.value, batch);
      } catch (_) {
        // Analytics must never affect the app; a lost batch is acceptable.
      }
    }
  }
}

typedef AnalyticsSender = Future<void> Function(
  String installId,
  List<Map<String, Object>> events,
);

/// A random per-installation id (UUID v4), the analytics identity before sign-in. It is not
/// derived from the device and is linked to the account only when the user signs in.
@immutable
class InstallId {
  const InstallId(this.value, {required this.created});

  final String value;

  /// True on the run that created it: the first launch of this installation.
  final bool created;
}

abstract class InstallIdStore {
  Future<InstallId> read();

  /// Replaces the id with a new random one. Not a first launch: `created` stays false.
  Future<void> rotate() async {}
}

class PreferencesInstallIdStore extends InstallIdStore {
  static const storageKey = 'analytics_install_id';
  Future<InstallId>? _cached;

  @override
  Future<InstallId> read() => _cached ??= _load();

  Future<InstallId> _load() async {
    final preferences = await SharedPreferences.getInstance();
    final stored = preferences.getString(storageKey);
    if (stored != null && _uuid.hasMatch(stored)) {
      return InstallId(stored, created: false);
    }
    final value = newPublicationKey();
    await preferences.setString(storageKey, value);
    return InstallId(value, created: true);
  }

  @override
  Future<void> rotate() async {
    final value = newPublicationKey();
    _cached = Future.value(InstallId(value, created: false));
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(storageKey, value);
  }

  static final _uuid =
      RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
}

/// Off by default; `main.dart` turns it on for the real app. Gates both the events and the
/// `X-Install-Id` header that links them to an account at sign-in.
final analyticsEnabledProvider = Provider<bool>((ref) => false);

final installIdStoreProvider =
    Provider<InstallIdStore>((ref) => PreferencesInstallIdStore());

final appAnalyticsProvider = Provider<AppAnalytics>((ref) {
  if (!ref.watch(analyticsEnabledProvider)) return AppAnalytics.disabled();
  return AppAnalytics(
    installIds: ref.watch(installIdStoreProvider),
    sender: (installId, events) => ref
        .read(mushukistanApiProvider)
        .sendAnalyticsEvents(installId: installId, events: events),
  );
});

/// A campaign source from the web address (`?src=expo`), when it is one of our short slugs.
String? campaignSource(Uri address) {
  final value = address.queryParameters['src'];
  return value != null && RegExp(r'^[a-z0-9_-]{1,32}$').hasMatch(value)
      ? value
      : null;
}

/// Why a publish failed, as the closed set the server accepts for `post_publish_failed`. Never
/// the server's message or code itself.
String publishFailureReason(Object error) {
  if (error is! MushukistanApiException) return 'unknown';
  if (error.statusCode == 429 || error.code.endsWith('RATE_LIMITED')) {
    return 'rate_limited';
  }
  return switch (error.kind) {
    ApiFailureKind.network =>
      error.code.contains('TIMEOUT') ? 'timeout' : 'network',
    ApiFailureKind.validation ||
    ApiFailureKind.conflict ||
    ApiFailureKind.forbidden ||
    ApiFailureKind.notFound =>
      'validation',
    ApiFailureKind.server || ApiFailureKind.parse => 'server',
    ApiFailureKind.unauthorized || ApiFailureKind.unknown => 'unknown',
  };
}
