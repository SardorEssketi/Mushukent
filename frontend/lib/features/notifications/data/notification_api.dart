import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';

final notificationApiProvider = Provider<NotificationApi>((ref) {
  return NotificationApi(ref.watch(apiClientProvider));
});

class NotificationApi {
  const NotificationApi(this._client);

  final MushukistanApiClient _client;

  Future<NotificationPage> list({String? cursor}) =>
      _client.get<NotificationPage>(
        'notifications',
        queryParameters: {if (cursor != null) 'cursor': cursor},
        decoder: NotificationPage.fromJson,
      );

  Future<int> unreadCount() => _client.get<int>(
        'notifications/unread-count',
        decoder: (json) => (json as Map)['count'] as int,
      );

  Future<void> markRead(String id) => _client.postJson<void>(
        'notifications/$id/read',
        decoder: (_) {},
      );

  Future<void> markAllRead() => _client.postJson<void>(
        'notifications/read-all',
        decoder: (_) {},
      );

  Future<NotificationPreferences> preferences() =>
      _client.get<NotificationPreferences>(
        'notifications/preferences',
        decoder: NotificationPreferences.fromJson,
      );

  Future<NotificationPreferences> updatePreferences(
          Map<String, Object?> patch) =>
      _client.patchJson<NotificationPreferences>(
        'notifications/preferences',
        body: patch,
        decoder: NotificationPreferences.fromJson,
      );

  Future<void> recordActivity() => _client.postJson<void>(
        'notifications/activity',
        decoder: (_) {},
      );

  Future<void> registerToken(String token, {String? previousToken}) =>
      _client.postJson<void>(
        'notifications/devices',
        body: {
          'platform': 'android',
          'token': token,
          if (previousToken != null) 'previous_token': previousToken,
        },
        decoder: (_) {},
      );

  Future<void> unregisterToken(String token) => _client.postJson<void>(
        'notifications/devices/unregister',
        body: {'platform': 'android', 'token': token},
        decoder: (_) {},
      );
}

class NotificationEntry {
  const NotificationEntry({
    required this.id,
    required this.kind,
    required this.targetKind,
    required this.targetId,
    required this.createdAt,
    this.commentId,
    this.actorName,
    this.readAt,
    this.removalReason,
    this.targetTitle,
    this.snippet,
  });

  final String id;
  final String kind;
  final String targetKind;
  final String targetId;
  final String? commentId;
  final String? actorName;
  final DateTime createdAt;
  final DateTime? readAt;

  /// publication_removed only (QA P9): the moderator's category code, or null.
  final String? removalReason;

  /// The target's name (topic title, pet or cat name) while it exists; a removal notice names
  /// the owner's own removed item (UX-02, PLAN_BATCH3B 0.2).
  final String? targetTitle;

  /// The first 120 characters of the comment or reply (UX-02).
  final String? snippet;

  NotificationEntry markedRead(DateTime at) => NotificationEntry(
        id: id,
        kind: kind,
        targetKind: targetKind,
        targetId: targetId,
        createdAt: createdAt,
        commentId: commentId,
        actorName: actorName,
        readAt: at,
        removalReason: removalReason,
        targetTitle: targetTitle,
        snippet: snippet,
      );

  factory NotificationEntry.fromJson(Object? json) {
    final map = json as Map;
    return NotificationEntry(
      id: map['id'] as String,
      kind: map['kind'] as String,
      targetKind: map['target_kind'] as String,
      targetId: map['target_id'] as String,
      commentId: map['comment_id'] as String?,
      actorName: map['actor_name'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      readAt: map['read_at'] == null
          ? null
          : DateTime.parse(map['read_at'] as String),
      removalReason: map['removal_reason'] as String?,
      targetTitle: map['target_title'] as String?,
      snippet: map['snippet'] as String?,
    );
  }
}

class NotificationPage {
  const NotificationPage(this.items, this.nextCursor);

  final List<NotificationEntry> items;
  final String? nextCursor;

  factory NotificationPage.fromJson(Object? json) {
    final map = json as Map;
    return NotificationPage(
      (map['items'] as List).map(NotificationEntry.fromJson).toList(),
      map['next_cursor'] as String?,
    );
  }
}

class AlertPoint {
  const AlertPoint(this.latitude, this.longitude);
  final double latitude;
  final double longitude;

  factory AlertPoint.fromJson(Object? json) {
    final map = json as Map;
    return AlertPoint(
      (map['latitude'] as num).toDouble(),
      (map['longitude'] as num).toDouble(),
    );
  }

  Map<String, Object?> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
      };
}

class NotificationPreferences {
  const NotificationPreferences({
    required this.pushComments,
    required this.pushReplies,
    required this.pushFollowups,
    required this.nearbyEnabled,
    required this.inactivityEnabled,
    required this.pushAvailable,
    this.friendPostsEnabled = true,
    this.alertLocation,
  });

  final bool pushComments;
  final bool pushReplies;
  final bool pushFollowups;
  final bool nearbyEnabled;
  final bool inactivityEnabled;
  final bool pushAvailable;

  /// New posts and listings from friends, in the app and as push.
  final bool friendPostsEnabled;
  final AlertPoint? alertLocation;

  /// The same preferences with one category switch (`push_comments`,
  /// `push_replies`, `push_followups`, `inactivity_enabled`, `nearby_enabled`,
  /// `friend_posts_enabled`) set to [value].
  NotificationPreferences withSwitch(String field, bool value) =>
      NotificationPreferences(
        pushComments: field == 'push_comments' ? value : pushComments,
        pushReplies: field == 'push_replies' ? value : pushReplies,
        pushFollowups: field == 'push_followups' ? value : pushFollowups,
        nearbyEnabled: field == 'nearby_enabled' ? value : nearbyEnabled,
        inactivityEnabled:
            field == 'inactivity_enabled' ? value : inactivityEnabled,
        pushAvailable: pushAvailable,
        friendPostsEnabled:
            field == 'friend_posts_enabled' ? value : friendPostsEnabled,
        alertLocation: alertLocation,
      );

  bool switchValue(String field) => switch (field) {
        'push_comments' => pushComments,
        'push_replies' => pushReplies,
        'push_followups' => pushFollowups,
        'inactivity_enabled' => inactivityEnabled,
        'nearby_enabled' => nearbyEnabled,
        'friend_posts_enabled' => friendPostsEnabled,
        _ => throw ArgumentError.value(field, 'field'),
      };

  factory NotificationPreferences.fromJson(Object? json) {
    final map = json as Map;
    return NotificationPreferences(
      pushComments: map['push_comments'] as bool,
      pushReplies: map['push_replies'] as bool,
      pushFollowups: map['push_followups'] as bool,
      nearbyEnabled: map['nearby_enabled'] as bool,
      inactivityEnabled: map['inactivity_enabled'] as bool,
      pushAvailable: map['push_available'] as bool,
      // Absent on servers from before friends.
      friendPostsEnabled: map['friend_posts_enabled'] as bool? ?? true,
      alertLocation: map['alert_location'] == null
          ? null
          : AlertPoint.fromJson(map['alert_location']),
    );
  }
}

final unreadNotificationCountProvider = FutureProvider<int>((ref) {
  return ref.watch(notificationApiProvider).unreadCount();
});
