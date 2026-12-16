import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/language_controller.dart';

final forumStringsProvider = Provider<ForumStrings>((ref) {
  return ForumStrings(ref.watch(appLanguageProvider).code);
});

/// Forum copy (ADR-0026). Russian follows docs/RU_STYLE_GUIDE.md: «тема» is a
/// Forum topic, «ответ» a reply in it.
class ForumStrings {
  const ForumStrings(this.language);

  final String language;

  static const _copy = <String, Map<String, String>>{
    'en': {
      'guidelines': 'Community guidelines',
      'header_menu': 'Forum menu',
      'guidelines_failed':
          'Could not open the rules. Check the internet connection.',
      'tab': 'Forum',
      'title': 'Forum',
      'subtitle': 'Ask other cat people and share what helped',
      'chat_title': 'Cat lovers chat on Telegram',
      'chat_subtitle':
          'Chat freely. Telegram is an external service with its own rules.',
      'chat_failed':
          'Could not open Telegram. Check that it is installed and try again.',
      'all': 'All',
      'unanswered': 'Unanswered',
      'unanswered_empty_title': 'Every question has an answer',
      'unanswered_empty': 'Thank you for helping!',
      'category_health': 'Health and vets',
      'category_food_care': 'Food and care',
      'category_behavior': 'Behaviour and training',
      'category_street_cats': 'Street cats',
      'category_about_app': 'About Mushukistan',
      'create': 'New topic',
      'empty_all_title': 'It’s quiet here',
      'empty_all': 'Ask the first question about your cat.',
      'empty_category_title': 'No topics yet',
      'empty_category': 'Start the first topic in this category.',
      'load_failed':
          'Could not load topics. Check your connection and try again.',
      'retry': 'Try again',
      'load_more': 'Load more',
      'my_topics': 'My topics',
      'my_topics_empty': 'You haven’t started any topics yet.',
      'my_topics_empty_hint': 'Ask about your cat, and the topic will appear here.',
      'pinned': 'Pinned',
      'no_replies': 'No replies yet',
      'deleted_author': 'Deleted account',
      'edited': 'edited',
      'new_topic': 'New topic',
      'draft_kept': 'It opens again the next time you tap New topic.',
      'edit_topic': 'Edit topic',
      'category': 'Section',
      'category_required': 'Choose a section',
      'topic_title': 'Title',
      'topic_title_hint': 'For example: How often should a cat see a vet?',
      'title_required': 'Write a title',
      'too_long':
          'Too long: {count} of {max} characters. Shorten it to publish.',
      'topic_body': 'Text',
      'topic_body_hint':
          'Tell us more: the cat’s age, what happened, what you have tried',
      'body_required': 'Write your question',
      'photos': 'Photos (optional, up to 3)',
      'add_photos': 'Add photos ({count}/3)',
      'publish': 'Publish',
      'save': 'Save',
      'published': 'Topic published',
      'saved': 'Changes saved',
      'rate_limited':
          'You have created many topics in the last hour. Please try again later.',
      'save_failed': 'Could not save changes. Try again.',
      'more_actions': 'More actions',
      'edit': 'Edit',
      'delete': 'Delete',
      'delete_title': 'Delete this topic?',
      'delete_body': 'Its replies will disappear too.',
      'cancel': 'Cancel',
      'deleted': 'Topic deleted',
      'pin': 'Pin',
      'unpin': 'Unpin',
      'pinned_done': 'Topic pinned',
      'unpinned_done': 'Topic unpinned',
      'report': 'Report',
      'action_failed': 'Something went wrong. Try again.',
      'unavailable': 'This topic is no longer available.',
      'replies': 'Replies',
      'reply_hint': 'Write a reply',
      'replies_empty': 'No replies yet. Be the first to help.',
      'leaderboard': 'Leaderboard',
    },
    'ru': {
      'guidelines': 'Правила сообщества',
      'header_menu': 'Меню форума',
      'guidelines_failed': 'Не удалось открыть правила. Проверьте интернет.',
      'tab': 'Форум',
      'title': 'Форум',
      'subtitle': 'Спросите других кошатников и поделитесь опытом',
      'chat_title': 'Общий чат кошатников в Telegram',
      'chat_subtitle':
          'Общайтесь свободно. Telegram — внешний сервис со своими правилами.',
      'chat_failed':
          'Не удалось открыть Telegram. Проверьте, что он установлен, и попробуйте ещё раз.',
      'all': 'Все',
      'unanswered': 'Без ответов',
      'unanswered_empty_title': 'Все вопросы получили ответы',
      'unanswered_empty': 'Спасибо, что помогаете!',
      'category_health': 'Здоровье и ветеринары',
      'category_food_care': 'Питание и уход',
      'category_behavior': 'Поведение и воспитание',
      'category_street_cats': 'Уличные кошки',
      'category_about_app': 'О Мушукистане',
      'create': 'Создать тему',
      'empty_all_title': 'Здесь пока тихо',
      'empty_all': 'Задайте первый вопрос о своей кошке.',
      'empty_category_title': 'Тем пока нет',
      'empty_category': 'Начните первую тему в этом разделе.',
      'load_failed':
          'Не удалось загрузить темы. Проверьте интернет и попробуйте ещё раз.',
      'retry': 'Повторить',
      'load_more': 'Загрузить ещё',
      'my_topics': 'Мои темы',
      'my_topics_empty': 'Вы ещё не создавали тем.',
      'my_topics_empty_hint': 'Спросите о своей кошке, и тема появится здесь.',
      'pinned': 'Закреплено',
      'no_replies': 'Пока без ответов',
      'deleted_author': 'Удалённый аккаунт',
      'edited': 'изменено',
      'new_topic': 'Новая тема',
      'draft_kept': 'Он откроется, когда вы снова нажмёте «Создать тему».',
      'edit_topic': 'Изменить тему',
      'category': 'Раздел',
      'category_required': 'Выберите раздел',
      'topic_title': 'Заголовок',
      'topic_title_hint': 'Например: как часто водить кошку к ветеринару?',
      'title_required': 'Напишите заголовок',
      'too_long':
          'Слишком длинно: {count} из {max} символов. Сократите, чтобы опубликовать.',
      'topic_body': 'Текст',
      'topic_body_hint':
          'Расскажите подробнее: возраст кошки, что случилось, что уже пробовали',
      'body_required': 'Напишите ваш вопрос',
      'photos': 'Фото (необязательно, до 3)',
      'add_photos': 'Добавить фото ({count}/3)',
      'publish': 'Опубликовать',
      'save': 'Сохранить',
      'published': 'Тема опубликована',
      'saved': 'Изменения сохранены',
      'rate_limited':
          'За последний час вы создали много тем. Попробуйте позже.',
      'save_failed': 'Не удалось сохранить изменения. Попробуйте ещё раз.',
      'more_actions': 'Ещё',
      'edit': 'Изменить',
      'delete': 'Удалить',
      'delete_title': 'Удалить тему?',
      'delete_body': 'Ответы в ней тоже пропадут.',
      'cancel': 'Отмена',
      'deleted': 'Тема удалена',
      'pin': 'Закрепить',
      'unpin': 'Открепить',
      'pinned_done': 'Тема закреплена',
      'unpinned_done': 'Тема откреплена',
      'report': 'Пожаловаться',
      'action_failed': 'Что-то пошло не так. Попробуйте ещё раз.',
      'unavailable': 'Тема недоступна.',
      'replies': 'Ответы',
      'reply_hint': 'Написать ответ',
      'replies_empty': 'Ответов пока нет. Помогите первым.',
      'leaderboard': 'Лидеры',
    },
    'uz': {
      'guidelines': 'Hamjamiyat qoidalari',
      'header_menu': 'Forum menyusi',
      'guidelines_failed': 'Qoidalarni ochib boʻlmadi. Internetni tekshiring.',
      'tab': 'Forum',
      'title': 'Forum',
      'subtitle': 'Boshqa mushuksevarlardan soʻrang va tajriba ulashing',
      'chat_title': 'Telegramdagi mushuksevarlar chati',
      'chat_subtitle':
          'Erkin suhbatlashing. Telegram oʻz qoidalariga ega tashqi xizmat.',
      'chat_failed':
          'Telegramni ochib boʻlmadi. U oʻrnatilganini tekshirib, qayta urinib koʻring.',
      'all': 'Hammasi',
      'unanswered': 'Javobsiz',
      'unanswered_empty_title': 'Barcha savollarga javob berilgan',
      'unanswered_empty': 'Yordamingiz uchun rahmat!',
      'category_health': 'Salomatlik va veterinarlar',
      'category_food_care': 'Ovqatlanish va parvarish',
      'category_behavior': 'Xulq-atvor va tarbiya',
      'category_street_cats': 'Koʻcha mushuklari',
      'category_about_app': 'Mushukiston haqida',
      'create': 'Mavzu yaratish',
      'empty_all_title': 'Bu yer hozircha jim',
      'empty_all': 'Mushukingiz haqida birinchi savolni bering.',
      'empty_category_title': 'Hozircha mavzu yoʻq',
      'empty_category': 'Bu boʻlimda birinchi mavzuni boshlang.',
      'load_failed':
          'Mavzularni yuklab boʻlmadi. Internetni tekshirib, qayta urinib koʻring.',
      'retry': 'Qayta urinish',
      'load_more': 'Yana yuklash',
      'my_topics': 'Mening mavzularim',
      'my_topics_empty': 'Siz hali mavzu ochmagansiz.',
      'my_topics_empty_hint':
          'Mushukingiz haqida soʻrang, mavzu shu yerda paydo boʻladi.',
      'pinned': 'Mahkamlangan',
      'no_replies': 'Hozircha javob yoʻq',
      'deleted_author': 'Oʻchirilgan hisob',
      'edited': 'tahrirlangan',
      'new_topic': 'Yangi mavzu',
      'draft_kept': 'U «Mavzu yaratish» tugmasini yana bosganingizda ochiladi.',
      'edit_topic': 'Mavzuni tahrirlash',
      'category': 'Boʻlim',
      'category_required': 'Boʻlimni tanlang',
      'topic_title': 'Sarlavha',
      'topic_title_hint':
          'Masalan: mushukni veterinarga qanchalik tez-tez olib borish kerak?',
      'title_required': 'Sarlavha yozing',
      'too_long':
          'Juda uzun: {count} / {max} belgi. Joylash uchun qisqartiring.',
      'topic_body': 'Matn',
      'topic_body_hint':
          'Batafsil yozing: mushukning yoshi, nima boʻldi, nimalarni sinab koʻrdingiz',
      'body_required': 'Savolingizni yozing',
      'photos': 'Rasmlar (ixtiyoriy, 3 tagacha)',
      'add_photos': 'Rasm qoʻshish ({count}/3)',
      'publish': 'Eʼlon qilish',
      'save': 'Saqlash',
      'published': 'Mavzu eʼlon qilindi',
      'saved': 'Oʻzgarishlar saqlandi',
      'rate_limited':
          'Soʻnggi bir soatda koʻp mavzu yaratdingiz. Keyinroq urinib koʻring.',
      'save_failed': 'Oʻzgarishlarni saqlab boʻlmadi. Qayta urinib koʻring.',
      'more_actions': 'Boshqa amallar',
      'edit': 'Tahrirlash',
      'delete': 'Oʻchirish',
      'delete_title': 'Mavzu oʻchirilsinmi?',
      'delete_body': 'Undagi javoblar ham yoʻqoladi.',
      'cancel': 'Bekor qilish',
      'deleted': 'Mavzu oʻchirildi',
      'pin': 'Mahkamlash',
      'unpin': 'Mahkamlashni bekor qilish',
      'pinned_done': 'Mavzu mahkamlandi',
      'unpinned_done': 'Mavzu endi mahkamlanmagan',
      'report': 'Shikoyat qilish',
      'action_failed': 'Nimadir xato ketdi. Qayta urinib koʻring.',
      'unavailable': 'Bu mavzu endi mavjud emas.',
      'replies': 'Javoblar',
      'reply_hint': 'Javob yozing',
      'replies_empty': 'Hozircha javob yoʻq. Birinchi boʻlib yordam bering.',
      'leaderboard': 'Yetakchilar',
    },
  };

  String get(String key) => _copy[language]?[key] ?? _copy['en']![key] ?? key;

  String category(String key) => get('category_$key');

  /// "3 replies" with the plural rules of each language; the space is
  /// non-breaking so the count never wraps away from its word.
  String replyCount(int count) {
    switch (language) {
      case 'ru':
        final mod10 = count % 10;
        final mod100 = count % 100;
        final word = mod10 == 1 && mod100 != 11
            ? 'ответ'
            : mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)
                ? 'ответа'
                : 'ответов';
        return '$count\u00A0$word';
      case 'uz':
        return '$count\u00A0ta\u00A0javob';
      default:
        return count == 1 ? '1\u00A0reply' : '$count\u00A0replies';
    }
  }

  /// The hourly topic cap with the time the next topic can be published (UX-14). The time is
  /// local, rounded up to the next minute.
  String rateLimitedUntil(DateTime at) {
    var local = at.toLocal();
    if (local.second > 0 || local.millisecond > 0 || local.microsecond > 0) {
      local = DateTime(
          local.year, local.month, local.day, local.hour, local.minute + 1);
    }
    final time = '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return switch (language) {
      'ru' =>
        'За последний час вы создали много тем. Следующую тему можно будет опубликовать в $time.',
      'uz' =>
        'Soʻnggi bir soatda koʻp mavzu yaratdingiz. Keyingi mavzuni soat $time da eʼlon qilishingiz mumkin.',
      _ =>
        'You have created many topics in the last hour. You can publish the next one at $time.',
    };
  }

  /// Short relative time for list items: "just now", "5 min", "3 h", "2 d",
  /// then the date. Non-breaking spaces (U+00A0) keep the number, unit and
  /// "ago" on one line when the meta line wraps.
  String relativeTime(DateTime time, DateTime now) {
    final difference = now.difference(time);
    final local = time.toLocal();
    if (difference.inMinutes < 1) {
      return switch (language) {
        'ru' => 'только\u00A0что',
        'uz' => 'hozirgina',
        _ => 'just\u00A0now',
      };
    }
    if (difference.inHours < 1) {
      final minutes = difference.inMinutes;
      return switch (language) {
        'ru' => '$minutes\u00A0мин\u00A0назад',
        'uz' => '$minutes\u00A0daqiqa\u00A0oldin',
        _ => '$minutes\u00A0min\u00A0ago',
      };
    }
    if (difference.inDays < 1) {
      final hours = difference.inHours;
      return switch (language) {
        'ru' => '$hours\u00A0ч\u00A0назад',
        'uz' => '$hours\u00A0soat\u00A0oldin',
        _ => '$hours\u00A0h\u00A0ago',
      };
    }
    if (difference.inDays < 7) {
      final days = difference.inDays;
      return switch (language) {
        'ru' => '$days\u00A0д\u00A0назад',
        'uz' => '$days\u00A0kun\u00A0oldin',
        _ => '$days\u00A0d\u00A0ago',
      };
    }
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day.$month.${local.year}';
  }
}
