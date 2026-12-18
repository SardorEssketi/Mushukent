import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/features/notifications/data/notification_api.dart';
import 'package:mushukistan_frontend/features/notifications/presentation/notification_center_screen.dart';
import 'package:mushukistan_frontend/features/notifications/presentation/notification_strings.dart';

const _id = '3f6c1a52-9a8e-4d1b-8f1e-2b7c9d0e1a23';

NotificationEntry _entry(String kind, String targetKind, {String? actor}) =>
    NotificationEntry(
      id: 'n1',
      kind: kind,
      targetKind: targetKind,
      targetId: _id,
      createdAt: DateTime.utc(2026, 12, 1),
      actorName: actor,
    );

void main() {
  test('friend request notices open the person, friend posts the post', () {
    expect(notificationTargetPath('user', _id), '/users/$_id');
    expect(notificationTargetPath('post', _id), '/posts/$_id');
    expect(notificationTargetPath('lost_pet', _id), '/lost-pets/$_id');
    expect(notificationTargetPath('adoption_post', _id), '/adoption-posts/$_id');
    expect(notificationTargetPath('user', 'not-an-id'), isNull);
  });

  test('friend rows name the person in every language', () {
    const ru = NotificationStrings('ru');
    expect(ru.forEntry(_entry('friend_request', 'user', actor: 'Азиза')),
        'Азиза: заявка в друзья');
    expect(ru.forEntry(_entry('friend_accepted', 'user', actor: 'Азиза')),
        'Азиза: заявка в друзья принята');
    expect(ru.forEntry(_entry('friend_post', 'lost_pet', actor: 'Азиза')),
        'Азиза: объявление о пропаже');
    const en = NotificationStrings('en');
    expect(en.forEntry(_entry('friend_post', 'post', actor: 'Aziza')),
        'Aziza shared a new post');
    expect(en.forEntry(_entry('friend_post', 'adoption_post', actor: 'Aziza')),
        'Aziza posted a rehoming listing');
    // A deleted sender keeps a neutral name.
    expect(en.forEntry(_entry('friend_request', 'user')),
        'Someone sent you a friend request');
    const uz = NotificationStrings('uz');
    expect(uz.forEntry(_entry('friend_accepted', 'user', actor: 'Aziza')),
        contains('Aziza'));
    for (final key in [
      'pref_friend_posts',
      'pref_friend_posts_hint',
      'friend_request',
      'friend_accepted',
      'friend_post_post',
      'friend_post_lost_pet',
      'friend_post_adoption_post',
    ]) {
      for (final language in ['en', 'ru', 'uz']) {
        expect(NotificationStrings(language).get(key), isNot(key),
            reason: '$language $key');
      }
    }
  });
}
