import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/language_controller.dart';
import '../data/notification_api.dart';

final notificationStringsProvider = Provider<NotificationStrings>((ref) {
  return NotificationStrings(ref.watch(appLanguageProvider).code);
});

class NotificationStrings {
  const NotificationStrings(this.language);
  final String language;

  static const _copy = <String, Map<String, String>>{
    'en': {
      'empty_hint':
          'Replies to your posts and comments, lost pets near you and messages from moderators will appear here.',
      'removed_body': 'A moderator removed this because it breaks the rules.',
      'removed_reason': 'Reason: {reason}',
      'rules': 'Rules',
      'close': 'Close',
      'rules_unavailable':
          'Could not open the rules. Check the internet connection.',
      'title': 'Notifications',
      'bell_unread': 'Notifications, {count} unread',
      'empty': 'No notifications yet',
      'error': 'Could not load notifications',
      'mark_all': 'Mark all as read',
      'load_more': 'Load more',
      'comment': '{actor} commented on your post',
      'reply': '{actor} replied to your comment',
      'forum_comment': '{actor} replied in your Forum topic',
      'forum_reply': '{actor} replied to your comment in the Forum',
      'deleted_actor': 'Someone',
      'forum_titled': '{actor} replied in “{title}”',
      'comment_titled': '{actor} commented on “{title}”',
      'reply_titled': '{actor} replied to your comment',
      'unavailable': 'This content is no longer available.',
      'permission_context':
          'Allow Android notifications to receive these alerts on this device?',
      'permission_reason_post':
          "We'll let you know when someone comments on your post.",
      'permission_reason_forum_topic':
          "We'll let you know when someone replies in your topic.",
      'permission_reason_comment':
          "We'll let you know when someone replies to you.",
      'allow': 'Continue',
      'cancel': 'Cancel',
      'open_android_settings': 'Open Android settings',
      'retry': 'Try again',
      'settings_failed': 'Could not open Android settings',
      'nearby_lost_pet':
          "A lost pet was reported near your last authorized location",
      'publication_removed_post': 'A moderator removed your post',
      'publication_removed_lost_pet': 'A moderator removed your lost pet post',
      'publication_removed_adoption_post':
          'A moderator removed your rehoming post',
      'publication_removed_forum_topic': 'A moderator removed your Forum topic',
      'consent_allow': "Allow private nearby alerts",
      'consent_decline': "Do not use my location",
      'sync_failed':
          "Could not sync nearby alerts. Changes will retry when the app is active and online.",
      'push_off_banner': 'Notifications are turned off in your phone settings',
      'enable': 'Turn on',
      'push_unavailable_warning':
          'Push notifications can’t be delivered right now. You’ll still see them in the app.',
      'pref_comments': 'Comments on my posts',
      'pref_replies': 'Replies to my comments',
      'pref_followups': 'Reminders about my listings',
      'pref_followups_hint': 'Lost pets and rehoming',
      'nearby': 'Lost pets nearby',
      'nearby_hint': 'Within 500 m of you',
      'pref_inactivity': 'Remind me if I haven’t visited for a while',
      'pref_friend_posts': 'Friends’ posts',
      'pref_friend_posts_hint': 'New posts and listings from your friends',
      'friend_request': '{actor} sent you a friend request',
      'friend_accepted': '{actor} accepted your friend request',
      'friend_post_post': '{actor} shared a new post',
      'friend_post_lost_pet': '{actor} posted a lost pet alert',
      'friend_post_adoption_post': '{actor} posted a rehoming listing',
      'save_failed': 'Couldn’t save. Try again.',
      'nearby_permission_denied': 'Nearby alerts need location access.',
      'open_location_settings': 'Open location settings',
      'nearby_disclosure':
          'With your consent and Android location permission, Mushukistan privately stores only your last device location for lost-pet alerts within 500 m. It refreshes on app launch or resume, without background tracking or location history. Withdraw consent under Profile → Settings → Notifications by turning off Lost pets nearby; revoking permission also removes the point when the app next connects.',
    },
    'ru': {
      'empty_hint':
          'Здесь появятся ответы на ваши публикации и комментарии, пропавшие питомцы рядом и сообщения модераторов.',
      'removed_body':
          'Модератор удалил эту публикацию, потому что она нарушает правила.',
      'removed_reason': 'Причина: {reason}',
      'rules': 'Правила',
      'close': 'Закрыть',
      'rules_unavailable': 'Не удалось открыть правила. Проверьте интернет.',
      'title': 'Уведомления',
      'bell_unread': 'Уведомления, непрочитанных: {count}',
      'empty': 'Пока нет уведомлений',
      'error': 'Не удалось загрузить уведомления',
      'mark_all': 'Отметить все как прочитанные',
      'load_more': 'Загрузить ещё',
      // One pattern for every row with a person: «Имя: что произошло». The
      // name stays in the nominative and no verb needs a gender
      // (docs/RU_STYLE_GUIDE.md).
      'comment': '{actor}: комментарий к вашей публикации',
      'reply': '{actor}: ответ на ваш комментарий',
      'forum_comment': '{actor}: ответ в вашей теме на форуме',
      'forum_reply': '{actor}: ответ на ваш комментарий на форуме',
      'deleted_actor': 'Пользователь',
      'forum_titled': '{actor}: ответ в теме «{title}»',
      'comment_titled': '{actor}: комментарий к публикации «{title}»',
      'reply_titled': '{actor}: ответ на ваш комментарий',
      'unavailable': 'Публикация или комментарий больше недоступны.',
      'permission_context': 'Разрешить уведомления на этом телефоне?',
      'permission_reason_post':
          'Мы сообщим, когда кто-то прокомментирует ваш пост.',
      'permission_reason_forum_topic':
          'Мы сообщим, когда в вашей теме появится ответ.',
      'permission_reason_comment': 'Мы сообщим, когда вам ответят.',
      'allow': 'Продолжить',
      'cancel': 'Отмена',
      'open_android_settings': 'Открыть настройки Android',
      'retry': 'Повторить',
      'settings_failed': 'Не удалось открыть настройки Android',
      'nearby_lost_pet': "Рядом с вами ищут питомца",
      'publication_removed_post': 'Модератор удалил ваш пост',
      'publication_removed_lost_pet':
          'Модератор удалил ваше объявление о пропаже',
      'publication_removed_adoption_post':
          'Модератор удалил ваше объявление о пристройстве',
      'publication_removed_forum_topic': 'Модератор удалил вашу тему на форуме',
      'nearby': "Пропавшие питомцы рядом",
      'consent_allow': "Разрешить оповещения о пропавших питомцах рядом",
      'consent_decline': "Не использовать моё местоположение",
      'sync_failed':
          "Не удалось обновить оповещения о пропавших питомцах. Попробуем снова, когда появится интернет.",
      'push_off_banner': 'Уведомления выключены в настройках телефона',
      'enable': 'Включить',
      'push_unavailable_warning':
          'Push-уведомления сейчас не приходят. В приложении вы их всё равно увидите.',
      'pref_comments': 'Комментарии к моим публикациям',
      'pref_replies': 'Ответы на мои комментарии',
      'pref_followups': 'Напоминания о моих объявлениях',
      'pref_followups_hint': 'О пропаже и пристройстве',
      'nearby_hint': 'В 500 м от вас',
      'pref_inactivity': 'Напомнить, если я долго не заходил',
      'pref_friend_posts': 'Посты друзей',
      'pref_friend_posts_hint': 'Новые посты и объявления ваших друзей',
      'friend_request': '{actor}: заявка в друзья',
      'friend_accepted': '{actor}: заявка в друзья принята',
      'friend_post_post': '{actor}: новый пост',
      'friend_post_lost_pet': '{actor}: объявление о пропаже',
      'friend_post_adoption_post': '{actor}: объявление о пристройстве',
      'save_failed': 'Не удалось сохранить. Попробуйте ещё раз.',
      'nearby_permission_denied':
          'Для оповещений рядом нужен доступ к геолокации.',
      'open_location_settings': 'Открыть настройки геолокации',
      'nearby_disclosure':
          'С вашего согласия и с разрешением Android на геолокацию мы храним только последнее местоположение телефона — чтобы сообщать о пропавших питомцах в 500 м от вас. Другим пользователям оно не видно. Обновляем его, когда вы открываете приложение или возвращаетесь в него; в фоне не следим и историю перемещений не храним. Отключить можно так: Профиль → Настройки → Уведомления → Пропавшие питомцы рядом. Если вы отзовёте разрешение на геолокацию, мы удалим точку, когда приложение снова подключится.',
    },
    'uz': {
      'empty_hint':
          'Bu yerda postlaringiz va izohlaringizga javoblar, yaqin atrofdagi yoʻqolgan jonivorlar va moderator xabarlari paydo boʻladi.',
      'removed_body':
          'Moderator bu nashrni qoidalarga zid boʻlgani uchun olib tashladi.',
      'removed_reason': 'Sabab: {reason}',
      'rules': 'Qoidalar',
      'close': 'Yopish',
      'rules_unavailable': 'Qoidalarni ochib boʻlmadi. Internetni tekshiring.',
      'title': 'Bildirishnomalar',
      'bell_unread': 'Bildirishnomalar, oʻqilmagan: {count}',
      'empty': 'Hozircha bildirishnomalar yoʻq',
      'error': 'Bildirishnomalarni yuklab boʻlmadi',
      'mark_all': 'Barchasini oʻqilgan deb belgilash',
      'load_more': 'Yana yuklash',
      // Uzbek verbs have no gender and the name is the subject, unsuffixed.
      'comment': '{actor} postingizga izoh yozdi',
      'reply': '{actor} izohingizga javob yozdi',
      'forum_comment': '{actor} forumdagi mavzuingizga javob yozdi',
      'forum_reply': '{actor} forumdagi izohingizga javob yozdi',
      'deleted_actor': 'Foydalanuvchi',
      'forum_titled': '{actor} «{title}» mavzusida javob yozdi',
      'comment_titled': '{actor} «{title}» postiga izoh yozdi',
      'reply_titled': '{actor} izohingizga javob yozdi',
      'unavailable': 'Bu kontent endi mavjud emas.',
      'permission_context': 'Bu telefonda bildirishnomalarga ruxsat berasizmi?',
      'permission_reason_post':
          'Postingizga kimdir izoh qoldirsa, sizga xabar beramiz.',
      'permission_reason_forum_topic':
          'Mavzuingizga kimdir javob yozsa, sizga xabar beramiz.',
      'permission_reason_comment': 'Sizga kimdir javob bersa, xabar beramiz.',
      'allow': 'Davom etish',
      'cancel': 'Bekor qilish',
      'open_android_settings': 'Android sozlamalarini ochish',
      'retry': 'Qayta urinish',
      'settings_failed': 'Android sozlamalarini ochib boʻlmadi',
      'nearby_lost_pet':
          "Oxirgi ruxsat berilgan joylashuvingiz yaqinida jonivor yoʻqolgani eʼlon qilindi",
      'publication_removed_post': 'Moderator postingizni olib tashladi',
      'publication_removed_lost_pet':
          'Moderator yoʻqolgan jonivor haqidagi postingizni olib tashladi',
      'publication_removed_adoption_post':
          'Moderator asrab olish postingizni olib tashladi',
      'publication_removed_forum_topic':
          'Moderator forumdagi mavzuingizni olib tashladi',
      'nearby': "Yaqindagi yoʻqolgan jonivorlar",
      'consent_allow': "Maxfiy yaqin atrof ogohlantirishlariga roziman",
      'consent_decline': "Joylashuvimdan foydalanmang",
      'sync_failed':
          "Yaqin atrof ogohlantirishlarini sinxronlab boʻlmadi. Ilova faol va tarmoqqa ulanganda qayta uriniladi.",
      'push_off_banner': 'Bildirishnomalar telefon sozlamalarida oʻchirilgan',
      'enable': 'Yoqish',
      'push_unavailable_warning':
          'Push bildirishnomalar hozir kelmayapti. Ilovada ularni baribir koʻrasiz.',
      'pref_comments': 'Postlarimga izohlar',
      'pref_replies': 'Izohlarimga javoblar',
      'pref_followups': 'Eʼlonlarim haqida eslatmalar',
      'pref_followups_hint': 'Yoʻqolgan va uy izlayotgan jonivorlar',
      'nearby_hint': 'Sizdan 500 m ichida',
      'pref_inactivity': 'Uzoq vaqt kirmasam, eslatish',
      'pref_friend_posts': 'Doʻstlar postlari',
      'pref_friend_posts_hint': 'Doʻstlaringizning yangi postlari va eʼlonlari',
      'friend_request': '{actor} sizga doʻstlik soʻrovini yubordi',
      'friend_accepted': '{actor} doʻstlik soʻrovingizni qabul qildi',
      'friend_post_post': '{actor} yangi post joyladi',
      'friend_post_lost_pet': '{actor} yoʻqolgan jonivor haqida eʼlon joyladi',
      'friend_post_adoption_post': '{actor} uy izlash eʼlonini joyladi',
      'save_failed': 'Saqlab boʻlmadi. Qayta urinib koʻring.',
      'nearby_permission_denied':
          'Yaqin atrofdagi ogohlantirishlar uchun joylashuvga ruxsat kerak.',
      'open_location_settings': 'Joylashuv sozlamalarini ochish',
      'nearby_disclosure':
          'Roziligingiz va Android joylashuv ruxsati bilan Mushukistan 500 m ichidagi yoʻqolgan jonivorlar haqida ogohlantirish uchun faqat qurilmangizning oxirgi joylashuvini maxfiy saqlaydi. U ilova ishga tushganda yoki unga qaytganda yangilanadi; fon kuzatuvi va joylashuv tarixi yoʻq. Rozilikni Profil → Sozlamalar → Bildirishnomalar boʻlimida «Yaqindagi yoʻqolgan jonivorlar»ni oʻchirib bekor qilishingiz mumkin. Ruxsat bekor qilinsa, ilova keyingi ulanishda nuqtani oʻchiradi.',
    },
  };

  String get(String key) => _copy[language]?[key] ?? _copy['en']![key] ?? key;

  /// Accessible name (and tooltip) of the app-bar bell: always the destination,
  /// plus the exact unread count when there is one. The visual badge may
  /// abbreviate ("99+"); this text never does.
  String bellLabel(int unread) => unread > 0
      ? get('bell_unread').replaceAll('{count}', '$unread')
      : get('title');

  String forEntry(NotificationEntry entry) {
    if (entry.kind == 'nearby_lost_pet') return get('nearby_lost_pet');
    if (entry.kind == 'publication_removed') {
      // No moderator name: the notice never reveals who removed the post.
      final key = 'publication_removed_${entry.targetKind}';
      return _copy['en']!.containsKey(key)
          ? get(key)
          : get('publication_removed_post');
    }
    final actor = entry.actorName?.trim().isNotEmpty == true
        ? entry.actorName!
        : get('deleted_actor');
    // Friends (docs/FRIENDS.md): the name and what happened, no title.
    if (entry.kind == 'friend_request' || entry.kind == 'friend_accepted') {
      return get(entry.kind).replaceAll('{actor}', actor);
    }
    if (entry.kind == 'friend_post') {
      final key = 'friend_post_${entry.targetKind}';
      return (_copy['en']!.containsKey(key) ? get(key) : get('friend_post_post'))
          .replaceAll('{actor}', actor);
    }
    // UX-02: with the target's name the row says where («… : ответ в теме «…»»).
    // Every template carries the name itself as {actor}, so each language
    // decides where the name stands and nothing is glued on in code.
    final title = entry.targetTitle?.trim();
    if (title != null && title.isNotEmpty) {
      final key = entry.targetKind == 'forum_topic'
          ? 'forum_titled'
          : entry.kind == 'reply'
              ? 'reply_titled'
              : 'comment_titled';
      return get(key).replaceAll('{actor}', actor).replaceAll('{title}', title);
    }
    // Forum replies have their own wording (ADR-0026); the kind stays the same.
    final key =
        entry.targetKind == 'forum_topic' ? 'forum_${entry.kind}' : entry.kind;
    return get(key).replaceAll('{actor}', actor);
  }

  /// The quoted start of the comment or reply, for the row's second line (UX-02).
  String? quote(NotificationEntry entry) {
    final text = entry.snippet?.trim();
    if (text == null || text.isEmpty) return null;
    return language == 'en' ? '“$text”' : '«$text»';
  }
}
