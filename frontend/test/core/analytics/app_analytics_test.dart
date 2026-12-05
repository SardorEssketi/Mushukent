import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/analytics/app_analytics.dart';
import 'package:mushukistan_frontend/core/analytics/track_on_show.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FixedInstallIds extends InstallIdStore {
  @override
  Future<InstallId> read() async =>
      const InstallId('3f1c2b8e-9d4a-4c1e-8b7a-2e5f6a7b8c9d', created: false);
}

void main() {
  final sent = <(String, List<Map<String, Object>>)>[];
  late bool failNext;

  AppAnalytics analytics() => AppAnalytics(
        installIds: _FixedInstallIds(),
        clock: () => DateTime.utc(2026, 12, 4, 10),
        sender: (installId, events) async {
          if (failNext) {
            failNext = false;
            throw StateError('offline');
          }
          sent.add((installId, events));
        },
      );

  setUp(() {
    sent.clear();
    failNext = false;
  });

  test('events tracked together go out as one batch with the install id',
      () async {
    final client = analytics();
    client.track('forum_opened');
    client.track('forum_topic_viewed', {'category': 'health'});
    await Future<void>.delayed(Duration.zero);
    await client.flush();

    expect(sent, hasLength(1));
    expect(sent.single.$1, '3f1c2b8e-9d4a-4c1e-8b7a-2e5f6a7b8c9d');
    expect(sent.single.$2, [
      {'name': 'forum_opened', 'timestamp': '2026-12-04T10:00:00.000Z'},
      {
        'name': 'forum_topic_viewed',
        'properties': {'category': 'health'},
        'timestamp': '2026-12-04T10:00:00.000Z',
      },
    ]);
  });

  test('batches never exceed the server limit', () async {
    final client = analytics();
    for (var i = 0; i < 45; i++) {
      client.track('map_opened');
    }
    await client.flush();
    expect(sent.map((batch) => batch.$2.length), [20, 20, 5]);
  });

  test('a failed batch is dropped and later events still go out', () async {
    final client = analytics();
    failNext = true;
    client.track('feed_opened');
    await client.flush();
    client.track('map_opened');
    await client.flush();
    expect(sent.single.$2.single['name'], 'map_opened');
  });

  test('the disabled client sends nothing', () async {
    final client = AppAnalytics.disabled();
    client.track('feed_opened');
    await client.flush();
    expect(client.enabled, isFalse);
  });

  test('analytics is off unless the app turns it on', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(appAnalyticsProvider).enabled, isFalse);
  });

  test('the install id is created once and then reused', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await PreferencesInstallIdStore().read();
    final again = await PreferencesInstallIdStore().read();
    expect(first.created, isTrue);
    expect(again.created, isFalse);
    expect(again.value, first.value);
    expect(
        RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
            .hasMatch(first.value),
        isTrue);
  });

  test('REV-07: a rotated id is new, kept, and not a first launch', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferencesInstallIdStore();
    final before = await store.read();
    await store.rotate();
    final after = await store.read();
    expect(after.value, isNot(before.value));
    expect(after.created, isFalse);
    final reopened = await PreferencesInstallIdStore().read();
    expect(reopened.value, after.value);
    expect(reopened.created, isFalse);
  });

  test('a damaged stored id is replaced', () async {
    SharedPreferences.setMockInitialValues(
        {PreferencesInstallIdStore.storageKey: 'not-a-uuid'});
    final id = await PreferencesInstallIdStore().read();
    expect(id.created, isTrue);
    expect(id.value, isNot('not-a-uuid'));
  });

  test('only our short campaign slugs are read from the address', () {
    expect(campaignSource(Uri.parse('https://x/?src=expo')), 'expo');
    expect(campaignSource(Uri.parse('https://x/?src=Call%20me')), isNull);
    expect(campaignSource(Uri.parse('https://x/')), isNull);
  });

  test('publish failures are reported as a closed set, never the message', () {
    MushukistanApiException error(ApiFailureKind kind,
            {String code = 'X', int? status}) =>
        MushukistanApiException(
            kind: kind,
            code: code,
            message: 'Phone +998 rejected',
            statusCode: status);
    expect(publishFailureReason(error(ApiFailureKind.network)), 'network');
    expect(
        publishFailureReason(
            error(ApiFailureKind.network, code: 'PHOTO_UPLOAD_TIMEOUT')),
        'timeout');
    expect(publishFailureReason(error(ApiFailureKind.server, status: 429)),
        'rate_limited');
    expect(
        publishFailureReason(
            error(ApiFailureKind.conflict, code: 'FORUM_TOPIC_RATE_LIMITED')),
        'rate_limited');
    expect(
        publishFailureReason(error(ApiFailureKind.validation)), 'validation');
    expect(publishFailureReason(error(ApiFailureKind.parse)), 'server');
    expect(publishFailureReason(StateError('x')), 'unknown');
  });

  test('the sign-in gate reports the app section, not the address', () {
    expect(authGateTrigger('/forum/topics/123?comments=1'), 'forum_topic');
    expect(authGateTrigger('/forum/new'), 'forum');
    expect(authGateTrigger('/posts/abc'), 'post');
    expect(authGateTrigger('/add/details'), 'post');
    expect(authGateTrigger('/lost-pets/abc'), 'lost_pet');
    expect(authGateTrigger('/users/abc'), 'profile');
    expect(authGateTrigger(null), 'other');
  });
}
