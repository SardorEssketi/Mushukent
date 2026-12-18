import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../location/tashkent_districts.dart';
import '../network/api_error.dart';
import 'auth_message_strings.dart';
import 'language_controller.dart';
import '../routing/auth_navigation.dart';

final appStringsProvider = Provider<AppStrings>((ref) {
  return AppStrings.forLanguage(ref.watch(appLanguageProvider));
});

class AppStrings {
  const AppStrings({
    required this.welcomeBack,
    required this.signInToMushukistan,
    required this.email,
    required this.emailHint,
    required this.password,
    required this.login,
    required this.continueWithGoogle,
    required this.createAnAccount,
    required this.createAccount,
    required this.joinMushukistan,
    required this.nameOptional,
    required this.register,
    required this.alreadyHaveAccount,
    required this.language,
    required this.emailRequired,
    required this.invalidEmail,
    required this.passwordRequired,
    required this.passwordMin8,
    required this.nameTooLong,
    required this.verifyEmail,
    required this.confirmYourEmail,
    required this.verifyEmailWithoutAddress,
    required this.verifyEmailWithAddress,
    required this.devVerificationHelp,
    required this.verifyNow,
    required this.resendVerification,
    required this.backToLogin,
    required this.sessionCheckFailed,
    required this.retry,
    required this.continueToLogin,
    required this.restoringSession,
    required this.pressBackAgainToExit,
    required this.feed,
    required this.map,
    required this.add,
    required this.leaders,
    required this.profile,
    required this.addObservation,
    required this.chooseFromGallery,
    required this.takePhoto,
    required this.refresh,
    required this.centerOnUser,
    required this.cats,
    required this.vets,
    required this.vetPharmacies,
    required this.shops,
    required this.shelters,
    required this.couldNotLoadPlaceMarkers,
    required this.couldNotLoadCatMarkers,
    required this.couldNotResolveLocation,
    required this.sourceOpenStreetMap,
    required this.sourceMushukistan,
    required this.recent,
    required this.popular,
    required this.nearby,
    required this.needsHelp,
    required this.injured,
    required this.lostPets,
    required this.today,
    required this.month,
    required this.allTime,
    required this.noObservationsYet,
    required this.anonymous,
    required this.unnamedCat,
    required this.openPost,
    required this.like,
    required this.unlike,
    required this.comments,
    required this.views,
    required this.myObservations,
    required this.myComments,
    required this.userObservations,
    required this.userComments,
    required this.noCommentsYet,
    required this.noActivityVisible,
    required this.noDescription,
    required this.privacy,
    required this.allowPublicActivityView,
    required this.allowPublicActivityViewSubtitle,
    required this.viewCommentsPrefix,
    required this.viewCommentsSuffix,
    required this.likes,
    required this.leaderboard,
    required this.mostActive,
    required this.mostPopular,
    required this.day,
    required this.week,
    required this.thisMonth,
    required this.noLeaderboardData,
    required this.unnamedUser,
    required this.observations,
    required this.settings,
    required this.editProfile,
    required this.logout,
    required this.confirmLogoutTitle,
    required this.confirmLogoutMessage,
    required this.cancel,
    required this.registered,
    required this.likesReceived,
    required this.theme,
    required this.themeAuto,
    required this.themeDark,
    required this.themeLight,
    required this.saveChanges,
    required this.changesSaved,
    required this.couldNotSaveChanges,
  });

  final String welcomeBack;
  final String signInToMushukistan;
  final String email;
  final String emailHint;
  final String password;
  final String login;
  final String continueWithGoogle;
  final String createAnAccount;
  final String createAccount;
  final String joinMushukistan;
  final String nameOptional;
  final String register;
  final String alreadyHaveAccount;
  final String language;
  final String emailRequired;
  final String invalidEmail;
  final String passwordRequired;
  final String passwordMin8;
  final String nameTooLong;
  final String verifyEmail;
  final String confirmYourEmail;
  final String verifyEmailWithoutAddress;
  final String verifyEmailWithAddress;
  final String devVerificationHelp;
  final String verifyNow;
  final String resendVerification;
  final String backToLogin;
  final String sessionCheckFailed;
  final String retry;
  final String continueToLogin;
  final String restoringSession;
  final String pressBackAgainToExit;
  final String feed;
  final String map;
  final String add;
  final String leaders;
  final String profile;
  final String addObservation;
  final String chooseFromGallery;
  final String takePhoto;
  final String refresh;
  final String centerOnUser;
  final String cats;
  final String vets;
  final String vetPharmacies;
  final String shops;
  final String shelters;
  final String couldNotLoadPlaceMarkers;
  final String couldNotLoadCatMarkers;
  final String couldNotResolveLocation;
  final String sourceOpenStreetMap;
  final String sourceMushukistan;
  final String recent;
  final String popular;
  final String nearby;
  final String needsHelp;
  final String injured;
  final String lostPets;
  final String today;
  final String month;
  final String allTime;
  final String noObservationsYet;
  final String anonymous;
  final String unnamedCat;
  final String openPost;
  final String like;
  final String unlike;
  final String comments;
  final String views;
  final String myObservations;
  final String myComments;
  final String userObservations;
  final String userComments;
  final String noCommentsYet;
  final String noActivityVisible;
  final String noDescription;
  final String privacy;
  final String allowPublicActivityView;
  final String allowPublicActivityViewSubtitle;
  final String viewCommentsPrefix;
  final String viewCommentsSuffix;
  final String likes;
  final String leaderboard;
  final String mostActive;
  final String mostPopular;
  final String day;
  final String week;
  final String thisMonth;
  final String noLeaderboardData;
  final String unnamedUser;
  final String observations;
  final String settings;
  final String editProfile;
  final String logout;
  final String confirmLogoutTitle;
  final String confirmLogoutMessage;
  final String cancel;
  final String registered;
  final String likesReceived;
  final String theme;
  final String themeAuto;
  final String themeDark;
  final String themeLight;
  final String saveChanges;
  final String changesSaved;
  final String couldNotSaveChanges;

  String get yourActivity => switch (this) {
        _UzbekStrings() => 'Faoliyatingiz',
        _RussianStrings() => 'Ваша активность',
        _ => 'Your activity',
      };

  String get yourActivities => switch (this) {
        _UzbekStrings() => 'Faoliyatlaringiz',
        _RussianStrings() => 'Ваши посты и объявления',
        _ => 'Your posts and listings',
      };

  String get activityTabCats => switch (this) {
        _UzbekStrings() => 'Mushuklar',
        _RussianStrings() => 'Кошки',
        _ => 'Cats',
      };

  String get activityTabNeedsHelp => switch (this) {
        _UzbekStrings() => 'Yordam kerak',
        _RussianStrings() => 'Нужна помощь',
        _ => 'Needs help',
      };

  String get activityTabLostPets => switch (this) {
        _UzbekStrings() => 'Yoʻqolganlar',
        _RussianStrings() => 'Потерянные',
        _ => 'Lost',
      };

  String get activityTabRehoming => switch (this) {
        _UzbekStrings() => 'Uy topish',
        _RussianStrings() => 'Пристройство',
        _ => 'Rehoming',
      };

  /// Share (PLAN_BATCH3B 0.3, texts 0.5). The share texts name the content only.
  String get share => switch (this) {
        _UzbekStrings() => 'Ulashish',
        _RussianStrings() => 'Поделиться',
        _ => 'Share',
      };

  String get copyLink => switch (this) {
        _UzbekStrings() => 'Havolani nusxalash',
        _RussianStrings() => 'Скопировать ссылку',
        _ => 'Copy link',
      };

  String get linkCopied => switch (this) {
        _UzbekStrings() => 'Havola nusxalandi',
        _RussianStrings() => 'Ссылка скопирована',
        _ => 'Link copied',
      };

  String shareLostPetText(String petName) => switch (this) {
        _UzbekStrings() => '$petName yoʻqoldi. Topishga yordam bering:',
        _RussianStrings() => 'Пропал(а) $petName. Помогите найти:',
        _ => '$petName is lost. Help find them:',
      };

  String shareRehomingText(String petName) => switch (this) {
        _UzbekStrings() => '$petName uy izlayapti:',
        _RussianStrings() => '$petName ищет дом:',
        _ => '$petName is looking for a home:',
      };

  String shareTopicText(String title) => switch (this) {
        _UzbekStrings() => 'Mushukistan forumida «$title»:',
        _RussianStrings() => '«$title» на форуме Mushukistan:',
        _ => '«$title» on the Mushukistan forum:',
      };

  /// One-time banner on a lost-pet or rehoming page just published (PLAN_BATCH3B §6, text 0.5).
  String get sharePublishedBanner => switch (this) {
        _UzbekStrings() => 'Havolani ulashing: eʼlonni koʻproq odam koʻradi.',
        _RussianStrings() =>
          'Поделитесь ссылкой: так объявление увидит больше людей.',
        _ => 'Share the link so more people see it.',
      };

  String sharePostText(String? catName) {
    final name = catName?.trim();
    return switch (this) {
      _UzbekStrings() =>
        'Mushukistan xaritasida ${name == null || name.isEmpty ? 'Mushuk' : name}:',
      _RussianStrings() =>
        '${name == null || name.isEmpty ? 'Кошка' : name} на карте Mushukistan:',
      _ =>
        '${name == null || name.isEmpty ? 'A cat' : name} on the Mushukistan map:',
    };
  }

  /// The share sheet's options (PLAN_BATCH3B 0.3, share menu). Telegram and WhatsApp keep their
  /// names in every language.
  String get shareInstagramStory => switch (this) {
        _UzbekStrings() => 'Instagram hikoyasi',
        _RussianStrings() => 'История в Instagram',
        _ => 'Instagram Story',
      };

  String get shareMore => switch (this) {
        _UzbekStrings() => 'Yana…',
        _RussianStrings() => 'Ещё…',
        _ => 'More…',
      };

  /// The line above the name on an Instagram Story card.
  String get shareStoryPostCaption => switch (this) {
        _UzbekStrings() => 'Mushukistan xaritasida',
        _RussianStrings() => 'На карте Mushukistan',
        _ => 'On the Mushukistan map',
      };

  String get shareStoryLostCaption => switch (this) {
        _UzbekStrings() => 'Topishga yordam bering',
        _RussianStrings() => 'Помогите найти',
        _ => 'Help find them',
      };

  String get shareStoryRehomingCaption => switch (this) {
        _UzbekStrings() => 'Uy izlayapti',
        _RussianStrings() => 'Ищет дом',
        _ => 'Looking for a home',
      };

  String get shareStoryForumCaption => switch (this) {
        _UzbekStrings() => 'Mushukistan forumi',
        _RussianStrings() => 'Форум Mushukistan',
        _ => 'Mushukistan forum',
      };

  /// The name on a story card of a cat post without a cat name.
  String get shareStoryUnnamedCat => switch (this) {
        _UzbekStrings() => 'Mushuk',
        _RussianStrings() => 'Кошка',
        _ => 'A cat',
      };

  /// Where a forum reply was left, in "My comments" (E2E-09).
  String inForumTopic(String title) => switch (this) {
        _UzbekStrings() => 'Forum: «$title»',
        _RussianStrings() => 'Форум: «$title»',
        _ => 'Forum: “$title”',
      };

  String get activityTabForum => switch (this) {
        _UzbekStrings() => 'Forum',
        _RussianStrings() => 'Форум',
        _ => 'Forum',
      };

  String get resourcesAndAccount => switch (this) {
        _UzbekStrings() => 'Foydali maʼlumotlar va hisob',
        _RussianStrings() => 'Полезное и настройки',
        _ => 'Resources and account',
      };

  String get recentObservations => switch (this) {
        _UzbekStrings() => 'Soʻnggi postlar',
        _RussianStrings() => 'Последние посты',
        _ => 'Recent posts',
      };

  String get seeAll => switch (this) {
        _UzbekStrings() => 'Barchasini koʻrish',
        _RussianStrings() => 'Посмотреть все',
        _ => 'See all',
      };

  String get profileActions => switch (this) {
        _UzbekStrings() => 'Profil amallari',
        _RussianStrings() => 'Меню профиля',
        _ => 'Profile actions',
      };

  String get postActions => switch (this) {
        _UzbekStrings() => 'Post amallari',
        _RussianStrings() => 'Действия с публикацией',
        _ => 'Post actions',
      };

  String get commentActions => switch (this) {
        _UzbekStrings() => 'Izoh amallari',
        _RussianStrings() => 'Действия с комментарием',
        _ => 'Comment actions',
      };

  String get savePost => switch (this) {
        _UzbekStrings() => 'Saqlash',
        _RussianStrings() => 'Сохранить',
        _ => 'Save',
      };

  String get removeFromSaved => switch (this) {
        _UzbekStrings() => 'Saqlanganlardan olib tashlash',
        _RussianStrings() => 'Убрать из сохранённых',
        _ => 'Remove from saved',
      };

  String get postSaved => switch (this) {
        _UzbekStrings() => 'Saqlanganlarga qoʻshildi',
        _RussianStrings() => 'Добавлено в сохранённые',
        _ => 'Added to saved posts',
      };

  String get postRemovedFromSaved => switch (this) {
        _UzbekStrings() => 'Saqlanganlardan olib tashlandi',
        _RussianStrings() => 'Убрано из сохранённых',
        _ => 'Removed from saved posts',
      };

  String get savedPosts => switch (this) {
        _UzbekStrings() => 'Saqlangan postlar',
        _RussianStrings() => 'Сохранённые посты',
        _ => 'Saved posts',
      };

  /// Short labels of the two buttons under the profile summary.
  String get profileEditShort => switch (this) {
        _UzbekStrings() => 'Tahrirlash',
        _RussianStrings() => 'Редактировать',
        _ => 'Edit',
      };

  String get profileSavedShort => switch (this) {
        _UzbekStrings() => 'Saqlanganlar',
        _RussianStrings() => 'Сохранённые',
        _ => 'Saved',
      };

  /// The title of the empty Saved posts list; [savedPostsHint] goes under it.
  String get noSavedPostsYet => switch (this) {
        _UzbekStrings() => 'Hali saqlangan postlar yoʻq',
        _RussianStrings() => 'Пока нет сохранённых постов',
        _ => 'No saved posts yet',
      };

  String get savedPostsHint => switch (this) {
        _UzbekStrings() => 'Postdagi ⋮ menyusidan «Saqlash»ni tanlang.',
        _RussianStrings() => 'Выберите «Сохранить» в меню ⋮ у поста.',
        _ => 'Choose Save in a post’s ⋮ menu.',
      };

  /// The short Nunito title of an empty list; the sentence that says what is
  /// missing goes under it as the muted message.
  String get emptyListTitle => switch (this) {
        _UzbekStrings() => 'Hozircha boʻsh',
        _RussianStrings() => 'Пока пусто',
        _ => 'Nothing here yet',
      };

  /// The empty title of the lost-pet and help lists of the feed: nobody is
  /// missing or in trouble right now.
  String get emptyCalmTitle => switch (this) {
        _UzbekStrings() => 'Hammasi tinch',
        _RussianStrings() => 'Всё спокойно',
        _ => 'All quiet',
      };

  String get postPublished => switch (this) {
        _UzbekStrings() => 'Post joylandi',
        _RussianStrings() => 'Пост опубликован',
        _ => 'Post published',
      };

  String get postDeleted => switch (this) {
        _UzbekStrings() => 'Post oʻchirildi',
        _RussianStrings() => 'Пост удалён',
        _ => 'Post deleted',
      };

  /// Lost-pet and rehoming listings («объявление»); cat posts use [postPublished].
  String get listingPublished => switch (this) {
        _UzbekStrings() => 'Eʼlon joylandi',
        _RussianStrings() => 'Объявление опубликовано',
        _ => 'Listing published',
      };

  /// Lost-pet and rehoming listings; cat posts use [postDeleted].
  String get listingDeleted => switch (this) {
        _UzbekStrings() => 'Eʼlon oʻchirildi',
        _RussianStrings() => 'Объявление удалено',
        _ => 'Listing deleted',
      };

  /// Confirmation body when a cat post is deleted (owner or moderator).
  String get deletePostMessage => switch (this) {
        _UzbekStrings() => 'Bu post olib tashlanadi.',
        _RussianStrings() => 'Пост удалится навсегда.',
        _ => 'This post will be removed.',
      };

  /// Subtitle of the post's visibility switch (post edit screen).
  String get postVisibleToEveryone => switch (this) {
        _UzbekStrings() => 'Postni hamma koʻradi',
        _RussianStrings() => 'Пост видят все',
        _ => 'Everyone can see this post',
      };

  String get postVisibleOnlyToYou => switch (this) {
        _UzbekStrings() => 'Faqat siz va moderatorlar koʻradi',
        _RussianStrings() => 'Видите только вы и модераторы',
        _ => 'Only you and moderators can see it',
      };

  String get unsavedChangesTitle {
    return switch (this) {
      _UzbekStrings() => 'Saqlanmagan o\'zgarishlar',
      _RussianStrings() => 'Несохранённые изменения',
      _ => 'Unsaved changes',
    };
  }

  String get unsavedChangesMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Saqlanmagan o\'zgarishlar mavjud. Saqlamasdan chiqilsinmi?',
      _RussianStrings() =>
        'Есть несохранённые изменения. Выйти без сохранения?',
      _ => 'You have unsaved changes. Leave without saving?',
    };
  }

  /// Back on a create form with content (QA P4).
  String get keepDraftTitle => switch (this) {
        _UzbekStrings() => 'Qoralama saqlansinmi?',
        _RussianStrings() => 'Сохранить черновик?',
        _ => 'Keep the draft?',
      };

  String get keepDraft => switch (this) {
        _UzbekStrings() => 'Saqlash',
        _RussianStrings() => 'Сохранить',
        _ => 'Keep',
      };

  String get draftKeptInCreate => switch (this) {
        _UzbekStrings() =>
          'Uni keyinroq «Yaratish» boʻlimida davom ettirishingiz mumkin.',
        _RussianStrings() => 'Его можно продолжить позже в разделе «Создать».',
        _ => 'You can continue it later from Create.',
      };

  /// Tapping a post type while that form still holds a draft (QA P4: it used to be wiped).
  String get unfinishedPostTitle => switch (this) {
        _UzbekStrings() => 'Tugallanmagan post bor',
        _RussianStrings() => 'Есть неоконченный пост',
        _ => 'You have an unfinished post',
      };

  String get unfinishedPostMessage => switch (this) {
        _UzbekStrings() =>
          'Uni davom ettirasizmi yoki oʻchirib, yangisini boshlaysizmi?',
        _RussianStrings() => 'Продолжить его или удалить и начать новый?',
        _ => 'Continue it, or delete it and start a new one?',
      };

  String get startNewPost => switch (this) {
        _UzbekStrings() => 'Yangisini boshlash',
        _RussianStrings() => 'Начать новый',
        _ => 'Start new',
      };

  String get discardChanges {
    return switch (this) {
      _UzbekStrings() => 'O\'zgarishlarni bekor qilish',
      _RussianStrings() => 'Не сохранять',
      _ => 'Discard changes',
    };
  }

  String get keepEditing {
    return switch (this) {
      _UzbekStrings() => 'Tahrirlashni davom ettirish',
      _RussianStrings() => 'Продолжить редактирование',
      _ => 'Keep editing',
    };
  }

  String get acceptTermsAndPrivacy {
    return switch (this) {
      _UzbekStrings() =>
        'Foydalanish shartlari va Maxfiylik siyosatini qabul qiling.',
      _RussianStrings() =>
        'Примите Условия использования и Политику конфиденциальности.',
      _ => 'Accept the Terms of Service and Privacy Policy.',
    };
  }

  String get editObservation {
    return switch (this) {
      _UzbekStrings() => 'Postni tahrirlash',
      _RussianStrings() => 'Редактировать пост',
      _ => 'Edit post',
    };
  }

  String get replacePhotos {
    return switch (this) {
      _UzbekStrings() => 'Rasmlarni almashtirish',
      _RussianStrings() => 'Заменить фотографии',
      _ => 'Replace photos',
    };
  }

  /// The caption of the "replace photos" tile of an edit form's photo picker.
  String get replacePhotosShort {
    return switch (this) {
      _UzbekStrings() => 'Almashtirish',
      _RussianStrings() => 'Заменить',
      _ => 'Replace',
    };
  }

  String get removeLocation {
    return switch (this) {
      _UzbekStrings() => 'Joylashuvni olib tashlash',
      _RussianStrings() => 'Удалить местоположение',
      _ => 'Remove location',
    };
  }

  String get updateLocationFromDevice {
    return switch (this) {
      _UzbekStrings() => 'Joriy joylashuvdan foydalanish',
      _RussianStrings() => 'Использовать текущее местоположение',
      _ => 'Use current location',
    };
  }

  String get deletePost {
    return switch (this) {
      _UzbekStrings() => 'Postni oʻchirish',
      _RussianStrings() => 'Удалить пост',
      _ => 'Delete post',
    };
  }

  String get removePostAsModerator {
    return switch (this) {
      _UzbekStrings() => 'Moderator sifatida olib tashlash',
      _RussianStrings() => 'Удалить как модератор',
      _ => 'Remove as moderator',
    };
  }

  /// Empty edit history of a post (QA P14: it used to say "no posts yet").
  String get noEditsYet => switch (this) {
        _UzbekStrings() => 'Bu post hali tahrirlanmagan.',
        _RussianStrings() => 'Пост ещё не редактировали.',
        _ => 'This post has not been edited yet.',
      };

  String get postHistory {
    return switch (this) {
      _UzbekStrings() => 'Post tarixi',
      _RussianStrings() => 'История изменений',
      _ => 'Post history',
    };
  }

  String get moderatorOnlyHistory {
    return switch (this) {
      _UzbekStrings() => 'Post tarixi faqat moderatorlar uchun mavjud.',
      _RussianStrings() => 'Историю изменений видят только модераторы.',
      _ => 'Post history is available only to moderators.',
    };
  }

  String get historyRemoved {
    return switch (this) {
      _UzbekStrings() => 'Olib tashlangan',
      _RussianStrings() => 'Удалено',
      _ => 'Removed',
    };
  }

  String get historyDeletedMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Post yashirib oʻchirildi; oldingi versiya quyida saqlangan.',
      _RussianStrings() =>
        'Пост удалён программно; предыдущая версия сохранена ниже.',
      _ =>
        'The post was soft-deleted; the preceding version is retained below.',
    };
  }

  String get previousVersion {
    return switch (this) {
      _UzbekStrings() => 'Oldingi versiya',
      _RussianStrings() => 'Предыдущая версия',
      _ => 'Previous version',
    };
  }

  String get before {
    return switch (this) {
      _UzbekStrings() => 'Oldin',
      _RussianStrings() => 'До',
      _ => 'Before',
    };
  }

  String get after {
    return switch (this) {
      _UzbekStrings() => 'Keyin',
      _RussianStrings() => 'После',
      _ => 'After',
    };
  }

  String get noValue {
    return switch (this) {
      _UzbekStrings() => 'Yoʻq',
      _RussianStrings() => 'Нет',
      _ => 'None',
    };
  }

  String get noPhotos {
    return switch (this) {
      _UzbekStrings() => 'Rasmlar yoʻq',
      _RussianStrings() => 'Нет фотографий',
      _ => 'No photos',
    };
  }

  String get edited {
    return switch (this) {
      _UzbekStrings() => 'Tahrirlangan',
      _RussianStrings() => 'Отредактировано',
      _ => 'Edited',
    };
  }

  String get showMoreComments => switch (this) {
        _UzbekStrings() => 'Yana izohlarni koʻrsatish',
        _RussianStrings() => 'Показать ещё комментарии',
        _ => 'Show more comments',
      };

  String get couldNotLoadMoreComments => switch (this) {
        _UzbekStrings() => 'Qolgan izohlarni yuklab boʻlmadi.',
        _RussianStrings() =>
          'Не удалось загрузить комментарии. Попробуйте ещё раз.',
        _ => 'Could not load more comments.',
      };

  String get commentPosted {
    return switch (this) {
      _UzbekStrings() => 'Izoh yuborildi',
      _RussianStrings() =>
        '\u{41a}\u{43e}\u{43c}\u{43c}\u{435}\u{43d}\u{442}\u{430}\u{440}\u{438}\u{439} \u{43e}\u{43f}\u{443}\u{431}\u{43b}\u{438}\u{43a}\u{43e}\u{432}\u{430}\u{43d}',
      _ => 'Comment posted',
    };
  }

  String get commentUpdated {
    return switch (this) {
      _UzbekStrings() => 'Izoh yangilandi',
      _RussianStrings() =>
        '\u{41a}\u{43e}\u{43c}\u{43c}\u{435}\u{43d}\u{442}\u{430}\u{440}\u{438}\u{439} \u{43e}\u{431}\u{43d}\u{43e}\u{432}\u{43b}\u{435}\u{43d}',
      _ => 'Comment updated',
    };
  }

  String get commentDeleted {
    return switch (this) {
      _UzbekStrings() => 'Izoh oʻchirildi',
      _RussianStrings() => 'Комментарий удалён',
      _ => 'Comment deleted',
    };
  }

  String get editComment {
    return switch (this) {
      _UzbekStrings() => 'Izohni tahrirlash',
      _RussianStrings() => 'Редактировать комментарий',
      _ => 'Edit comment',
    };
  }

  String get deleteComment {
    return switch (this) {
      _UzbekStrings() => 'Izohni oʻchirish',
      _RussianStrings() => 'Удалить комментарий',
      _ => 'Delete comment',
    };
  }

  String get deleteCommentAsModerator {
    return switch (this) {
      _UzbekStrings() => 'Moderator sifatida izohni oʻchirish',
      _RussianStrings() => 'Удалить комментарий как модератор',
      _ => 'Delete as moderator',
    };
  }

  String get deleteCommentTitle {
    return switch (this) {
      _UzbekStrings() => 'Izoh oʻchirilsinmi?',
      _RussianStrings() => 'Удалить комментарий?',
      _ => 'Delete comment?',
    };
  }

  String get deleteCommentMessage {
    return switch (this) {
      _UzbekStrings() => 'Bu amalni bekor qilib boʻlmaydi.',
      _RussianStrings() => 'Это действие нельзя отменить.',
      _ => 'This action cannot be undone.',
    };
  }

  String get nameRequired {
    return switch (this) {
      _UzbekStrings() => 'Ism kiritilishi kerak.',
      _RussianStrings() => 'Укажите имя.',
      _ => 'Name is required.',
    };
  }

  String get home {
    return switch (this) {
      _UzbekStrings() => 'Bosh sahifa',
      _RussianStrings() => 'Главная',
      _ => 'Home',
    };
  }

  String get community {
    return switch (this) {
      _UzbekStrings() => 'Hamjamiyat',
      _RussianStrings() => 'Сообщество',
      _ => 'Community',
    };
  }

  /// Heading of the Add screen.
  String get createInMushukistan {
    return switch (this) {
      _UzbekStrings() => 'Nima qoʻshamiz?',
      _RussianStrings() => 'Что добавим?',
      _ => 'What shall we add?',
    };
  }

  String get chooseShareType {
    return switch (this) {
      _UzbekStrings() => 'Turini tanlang: postni kim koʻrishi shunga bogʻliq.',
      _RussianStrings() => 'Выберите тип: от него зависит, кто увидит пост.',
      _ => 'Choose a type: it decides who sees the post.',
    };
  }

  String get catObservationAddSubtitle => switch (this) {
        _UzbekStrings() => 'Mushuk rasmi, lahzasi yoki yangiligini ulashing.',
        _RussianStrings() => 'Поделитесь фото кошки, моментом или новостью.',
        _ => 'Share a cat photo, moment, or update.',
      };

  String get phoneNumberRequiredForAdoption {
    return switch (this) {
      _UzbekStrings() =>
        'Yangi uy topish postini yaratishdan oldin telefon raqamingizni qoʻshing, shunda odamlar siz bilan bogʻlana oladi.',
      _RussianStrings() =>
        'Чтобы с вами могли связаться, добавьте в профиль номер телефона.',
      _ =>
        'Add a phone number before creating an adoption post so people can reach you.',
    };
  }

  String feedSectionTitle(String mode) {
    return switch (mode) {
      'lost_pets' => lostPets,
      'adoption' => findANewHome,
      'needs_help' => switch (this) {
          _UzbekStrings() => 'Yordam kerak mushuklar',
          _RussianStrings() => 'Кошки, которым нужна помощь',
          _ => 'Cats that may need help',
        },
      'popular' => switch (this) {
          _UzbekStrings() => 'Hamjamiyatda mashhur',
          _RussianStrings() => 'Популярное в сообществе',
          _ => 'Popular in the community',
        },
      _ => switch (this) {
          _UzbekStrings() => 'Mushukistandagi soʻnggi yangiliklar',
          _RussianStrings() => 'Новое в Mushukistan',
          _ => 'Latest from Mushukistan',
        },
    };
  }

  String feedEmptyTitle(String mode) => switch (mode) {
        'lost_pets' || 'needs_help' => emptyCalmTitle,
        _ => emptyListTitle,
      };

  /// The muted message under [feedEmptyTitle].
  String feedEmptyMessage(String mode) => switch (mode) {
        'lost_pets' => switch (this) {
            _UzbekStrings() => 'Hozir yoʻqolgan hayvonlar haqida eʼlon yoʻq.',
            _RussianStrings() => 'Сейчас нет объявлений о пропаже.',
            _ => 'No lost-pet alerts right now.',
          },
        'adoption' => switch (this) {
            _UzbekStrings() => 'Hozir yangi uy topish eʼlonlari yoʻq.',
            _RussianStrings() => 'Сейчас нет объявлений о пристройстве.',
            _ => 'No rehoming posts right now.',
          },
        'needs_help' => switch (this) {
            _UzbekStrings() => 'Hozir yordam soʻralgan postlar yoʻq.',
            _RussianStrings() => 'Сейчас нет постов с просьбой о помощи.',
            _ => 'No cats need help here right now.',
          },
        'popular' => switch (this) {
            _UzbekStrings() => 'Bu davrda mashhur postlar yoʻq.',
            _RussianStrings() => 'За этот период популярных постов нет.',
            _ => 'No popular posts for this period.',
          },
        'friends' => friendsFeedEmpty,
        _ => emptyFeedMessage,
      };

  String get previousPhoto => switch (this) {
        _UzbekStrings() => 'Oldingi surat',
        _RussianStrings() => 'Предыдущее фото',
        _ => 'Previous photo',
      };

  String get nextPhoto => switch (this) {
        _UzbekStrings() => 'Keyingi surat',
        _RussianStrings() => 'Следующее фото',
        _ => 'Next photo',
      };

  String get emptyFeedMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Hamjamiyatni boshlash uchun mushuk posti, yoʻqolgan jonivor eʼloni yoki yangi uy topish postini ulashing.',
      _RussianStrings() =>
        'Поделитесь фоткой кошки, расскажите о пропавшем питомце или о том, кому нужен дом.',
      _ =>
        'Share a cat post, lost-pet alert, or rehoming post to get the community started.',
    };
  }

  /// Shown under the last Feed post once every page has been loaded.
  String get noMorePosts => switch (this) {
        _UzbekStrings() => 'Boshqa postlar yoʻq.',
        _RussianStrings() => 'Больше публикаций нет.',
        _ => 'No more posts.',
      };

  String get newPosts => switch (this) {
        _UzbekStrings() => 'Yangi postlar',
        _RussianStrings() => 'Новые публикации',
        _ => 'New posts',
      };

  /// Shown while the app waits to retry after the server said it is busy (429 / 503).
  String busyRetryingIn(int seconds) => switch (this) {
        _UzbekStrings() =>
          'Xizmat band. $seconds soniyadan keyin qayta urinamiz',
        _RussianStrings() => 'Сервер занят. Попробуем снова через $seconds с',
        _ => 'Busy right now. Retrying in $seconds s',
      };

  /// One message for "the request never reached the server", on every screen (QA P13: the Feed
  /// and a Forum topic said it two different ways).
  String get noConnection => switch (this) {
        _UzbekStrings() =>
          'Aloqa yoʻq. Internetni tekshirib, qayta urinib koʻring.',
        _RussianStrings() =>
          'Нет связи. Проверьте интернет и попробуйте ещё раз.',
        _ => 'No connection. Check your internet and try again.',
      };

  /// A failed request in the user's language (QA P2, APP-02): the server's own message is English
  /// and was shown as it came. Known codes get their own text; sign-in codes and everything else
  /// go to [AuthMessageStrings], which also covers rate limits, validation and server errors.
  String apiError(Object? error) {
    if (error is! MushukistanApiException) return couldNotSaveChanges;
    if (error.kind == ApiFailureKind.network) return noConnection;
    String pick({required String uz, required String ru, required String en}) =>
        switch (this) {
          _UzbekStrings() => uz,
          _RussianStrings() => ru,
          _ => en,
        };
    switch (error.code) {
      case 'POST_NOT_FOUND':
      case 'COMMENT_NOT_FOUND':
      case 'CAT_NOT_FOUND':
      case 'LOST_PET_NOT_FOUND':
      case 'ADOPTION_POST_NOT_FOUND':
      case 'FORUM_TOPIC_NOT_FOUND':
      case 'PLACE_NOT_FOUND':
      case 'REPORT_NOT_FOUND':
      case 'NOTIFICATION_NOT_FOUND':
        return pick(
          uz: 'Bu sahifa oʻchirilgan yoki endi mavjud emas.',
          ru: 'Это удалено или больше недоступно.',
          en: 'This was removed or is no longer available.',
        );
      case 'LOST_PET_NOT_ACTIVE':
      case 'ADOPTION_POST_NOT_ACTIVE':
        return pick(
          uz: 'Bu post allaqachon yopilgan.',
          ru: 'Это объявление уже закрыто.',
          en: 'This listing is already closed.',
        );
      case 'CONTACT_REVEAL_LIMIT':
        return contactRevealLimit;
      case 'ALREADY_LIKED':
        return pick(
          uz: 'Siz allaqachon layk bosgansiz.',
          ru: 'Вы уже поставили лайк.',
          en: 'You already liked this.',
        );
      case 'CANNOT_SAVE_OWN_POST':
        return pick(
          uz: 'Oʻz postlaringiz profilingizda turadi, ularni saqlash shart emas.',
          ru: 'Свои посты сохранять не нужно: они есть в вашем профиле.',
          en: 'Your own posts are already in your profile.',
        );
      case 'POST_NOT_SAVEABLE':
        return pick(
          uz: 'Bu postni saqlab boʻlmaydi.',
          ru: 'Этот пост нельзя сохранить.',
          en: 'This post cannot be saved.',
        );
      case 'COMMENT_EDIT_WINDOW_EXPIRED':
        return pick(
          uz: 'Bu izohni tahrirlash vaqti tugagan.',
          ru: 'Время для изменения этого комментария истекло.',
          en: 'The time to edit this comment has passed.',
        );
      case 'INVALID_PARENT_COMMENT':
        return pick(
          uz: 'Siz javob berayotgan izoh oʻchirilgan.',
          ru: 'Комментарий, на который вы отвечаете, удалён.',
          en: 'The comment you are replying to was removed.',
        );
      case 'REPORT_ALREADY_HANDLED':
        return pick(
          uz: 'Bu shikoyat allaqachon koʻrib chiqilgan.',
          ru: 'Эту жалобу уже рассмотрели.',
          en: 'This report has already been handled.',
        );
      case 'ACTIVITY_PRIVATE':
        return pick(
          uz: 'Foydalanuvchi faoliyatini yashirgan.',
          ru: 'Пользователь скрыл свою активность.',
          en: 'This user keeps their activity private.',
        );
      case 'INVALID_PHONE_NUMBER':
        return invalidUzbekPhone;
      case 'INVALID_IMAGE':
        return invalidPhoto;
      case 'PAYLOAD_TOO_LARGE':
        return photoTooLarge;
      case 'FORBIDDEN':
      case 'ADOPTION_POST_FORBIDDEN':
      case 'FOLLOW_UP_FORBIDDEN':
      case 'CONTACT_OWNER_FORBIDDEN':
        return pick(
          uz: 'Bu amal siz uchun mavjud emas.',
          ru: 'Это действие вам недоступно.',
          en: 'You cannot do this.',
        );
      case 'UNAUTHORIZED':
      case 'SESSION_CHANGED':
      case 'INVALID_REFRESH_TOKEN':
        return pick(
          uz: 'Qaytadan kiring.',
          ru: 'Войдите снова.',
          en: 'Please sign in again.',
        );
    }
    if (error.statusCode == 413) return photoTooLarge;
    return AuthMessageStrings.forLanguage(
      switch (this) {
        _UzbekStrings() => AppLanguage.uzbek,
        _RussianStrings() => AppLanguage.russian,
        _ => AppLanguage.english,
      },
      this,
    ).apiError(error);
  }

  /// [noConnection] for a network failure, otherwise [otherwise] (the screen's own message) or
  /// [couldNotLoadSection].
  String loadFailed(Object? error, {String? otherwise}) =>
      error is MushukistanApiException && error.kind == ApiFailureKind.network
          ? noConnection
          : otherwise ?? couldNotLoadSection;

  String get couldNotLoadSection {
    return switch (this) {
      _UzbekStrings() => 'Bu boʻlimni yuklab boʻlmadi',
      _RussianStrings() => 'Не удалось загрузить. Попробуйте ещё раз.',
      _ => 'Could not load this section',
    };
  }

  String get confirmSignInPassword => switch (this) {
        _UzbekStrings() => 'Parolingizni tasdiqlang',
        _RussianStrings() => 'Подтвердите пароль',
        _ => 'Confirm your password',
      };

  String get confirmSignInPasswordHelp => switch (this) {
        _UzbekStrings() =>
          'Davom etish uchun Mushukistan parolingizni bir marta kiriting.',
        _RussianStrings() => 'Введите пароль от Mushukistan, чтобы продолжить.',
        _ => 'Enter your Mushukistan password once to continue with Google.',
      };

  String get orContinueWithEmail {
    return switch (this) {
      _UzbekStrings() => 'yoki email bilan',
      _RussianStrings() => 'или войдите по почте',
      _ => 'or continue with email',
    };
  }

  /// The register screen's divider (QA P16: it said "или войдите по почте", "or sign in").
  String get orRegisterWithEmail => switch (this) {
        _RussianStrings() => 'или зарегистрируйтесь по почте',
        _ => orContinueWithEmail,
      };

  String get agreementBetween {
    return switch (this) {
      _UzbekStrings() => ' va ',
      _RussianStrings() => ' и ',
      _ => ' and ',
    };
  }

  String get registrationLegalLeading {
    return switch (this) {
      _UzbekStrings() => 'Men ',
      _RussianStrings() => 'Я принимаю ',
      _ => 'I agree to the ',
    };
  }

  String get registrationLegalTrailing {
    return switch (this) {
      _UzbekStrings() => 'ni qabul qilaman.',
      _ => '.',
    };
  }

  String get googleLegalLeading {
    return switch (this) {
      _UzbekStrings() => 'Google bilan davom etish orqali ',
      _RussianStrings() => 'Продолжая с Google, вы соглашаетесь с ',
      _ => 'By continuing with Google, you agree to the ',
    };
  }

  String get googleLegalTrailing {
    return switch (this) {
      // The link before it is "Maxfiylik siyosati": "...siyosatiga rozilik bildirasiz."
      _UzbekStrings() => 'ga rozilik bildirasiz.',
      _ => '.',
    };
  }

  /// A picker returned more photos than the form takes (QA P12).
  String photoLimitNotice(int max) => switch (this) {
        _UzbekStrings() =>
          'Koʻpi bilan $max ta rasm qoʻshish mumkin. Ortiqchalari qoʻshilmadi.',
        _RussianStrings() => 'Можно до $max фото. Лишние не добавлены.',
        _ => 'You can add up to $max photos. The extra ones were not added.',
      };

  /// The two legal links inside a consent sentence (QA P16): Russian needs "с Условиями
  /// использования и Политикой конфиденциальности" after "соглашаетесь" and "Политику" after
  /// "принимаю"; other languages use the titles as they are.
  String get googleConsentTermsLink => switch (this) {
        _RussianStrings() => 'Условиями использования',
        _ => termsOfService,
      };

  String get googleConsentPrivacyLink => switch (this) {
        _RussianStrings() => 'Политикой конфиденциальности',
        _ => privacyPolicy,
      };

  String get registrationConsentPrivacyLink => switch (this) {
        _RussianStrings() => 'Политику конфиденциальности',
        _ => privacyPolicy,
      };

  /// The sign-in screen title (QA P16: "С возвращением" greeted people who had no account yet).
  String get signInTitle => switch (this) {
        _UzbekStrings() => 'Kirish',
        _RussianStrings() => 'Вход',
        _ => 'Sign in',
      };

  /// Under the heading of the forgot-password page: what the page does next.
  String get forgotPasswordIntro => switch (this) {
        _UzbekStrings() =>
          'Email manzilingizni kiriting — parolni tiklash havolasini yuboramiz.',
        _RussianStrings() =>
          'Введите почту — мы отправим ссылку для сброса пароля.',
        _ => 'Enter your email and we’ll send a link to reset your password.',
      };

  String get termsOfService {
    return switch (this) {
      _UzbekStrings() => 'Foydalanish shartlari',
      _RussianStrings() => 'Условия использования',
      _ => 'Terms of Service',
    };
  }

  /// Legal pages (QA P3): Russian and Uzbek are translations of the English original.
  String legalEffectiveDate(String version) => switch (this) {
        _UzbekStrings() => 'Kuchga kirish sanasi: $version',
        _RussianStrings() => 'Дата вступления в силу: $version',
        _ => 'Effective date: $version',
      };

  String get legalTranslationNote => switch (this) {
        _UzbekStrings() => 'Bu tarjima. Hujjatning asl nusxasi ingliz tilida.',
        _RussianStrings() => 'Это перевод. Оригинал документа — на английском.',
        _ => '',
      };

  String get legalShowOriginal => switch (this) {
        _UzbekStrings() => 'Asl nusxani ingliz tilida koʻrsatish',
        _RussianStrings() => 'Показать оригинал на английском',
        _ => 'Show the English original',
      };

  String get legalShowTranslation => switch (this) {
        _UzbekStrings() => 'Oʻzbek tilida koʻrsatish',
        _RussianStrings() => 'Показать на русском',
        _ => 'Show the translation',
      };

  String get privacyPolicy {
    return switch (this) {
      _UzbekStrings() => 'Maxfiylik siyosati',
      _RussianStrings() => 'Политика конфиденциальности',
      _ => 'Privacy Policy',
    };
  }

  /// Account security: the account has a password (the row above «Изменить
  /// пароль»). An account without one (Google sign-in only) has no password
  /// section at all.
  String get passwordIsSet => switch (this) {
        _UzbekStrings() => 'Parol oʻrnatilgan',
        _RussianStrings() => 'Пароль задан',
        _ => 'Password is set',
      };

  /// One line under «Политика конфиденциальности» in About account: what the
  /// document is. The document itself opens from the row.
  String get privacyPolicyRowHint => switch (this) {
        _UzbekStrings() => 'Qaysi maʼlumotlarni saqlaymiz va nima uchun',
        _RussianStrings() => 'Какие данные мы храним и зачем',
        _ => 'What data we keep and why',
      };

  /// One line under «Условия использования» in About account.
  String get termsOfServiceRowHint => switch (this) {
        _UzbekStrings() => 'Ilovadan foydalanish qoidalari',
        _RussianStrings() => 'Правила пользования приложением',
        _ => 'The rules for using the app',
      };

  String get aboutAccount {
    return switch (this) {
      _UzbekStrings() => 'Hisob haqida',
      _RussianStrings() => 'Об аккаунте',
      _ => 'About account',
    };
  }

  String get phoneNumber {
    return switch (this) {
      _UzbekStrings() => 'Telefon raqami',
      _RussianStrings() => 'Номер телефона',
      _ => 'Phone number',
    };
  }

  String get notAdded {
    return switch (this) {
      _UzbekStrings() => 'Qoʻshilmagan',
      _RussianStrings() => 'Не добавлен',
      _ => 'Not added',
    };
  }

  /// About account: the privacy summary in plain words (UX-21: no "SDK", "operator" jargon).
  /// The full policy stays the reference.
  String get privacyPolicySummary {
    return switch (this) {
      _UzbekStrings() =>
        'Mushukistan xarita va lenta ishlashi uchun kerakli maʼlumotlarni saqlaydi: hisob va profil, postlaringiz, rasmlar, izohlar, shikoyatlar va xaritadagi joylar. Ilovada reklama, boshqa kompaniyalarning kuzatuv yoki xatolik hisoboti vositalari va sunʼiy intellekt yoʻq. Agar biz statistika xizmatini (PostHog) yoqsak, serverimiz unga ilovaning qaysi qismlaridan foydalanilganini email va ismingizsiz, shartli raqam bilan yuborishi mumkin. Android bildirishnomalari Google kompaniyasining Firebase xizmati orqali va faqat siz ruxsat berganingizdan keyin keladi. Aloqa maʼlumotlaringizni faqat tizimga kirgan foydalanuvchilar koʻradi va koʻrishlar soni cheklangan.',
      _RussianStrings() =>
        'Mushukistan хранит то, что нужно для работы карты и ленты: данные аккаунта и профиля, ваши публикации, фото, комментарии, жалобы и места на карте. В приложении нет рекламы, нет чужих программ для слежки или отчётов о сбоях и нет искусственного интеллекта. Если мы включим сервис статистики (PostHog), наш сервер сможет сообщать ему, какими частями приложения пользуются, под условным номером, без вашего email и имени. Уведомления на Android приходят через сервис Google Firebase и только после вашего разрешения. Ваши контакты видят только вошедшие пользователи, и число просмотров ограничено.',
      _ =>
        'Mushukistan keeps what the map and feed need: your account and profile, your posts, photos, comments, reports and places on the map. The app has no ads, no tracking or crash-report tools from other companies, and no AI. If we turn on our statistics service (PostHog), our server may tell it which parts of the app are used, under a code number instead of your email or name. Android notifications come through Firebase, a Google service, and only after you allow them. Your contact details are shown only to signed-in users, and how often they can be viewed is limited.',
    };
  }

  String get termsOfServiceSummary {
    return switch (this) {
      _UzbekStrings() =>
        'Mushukistanʼdan faqat qonuniy mushuk va yoʻqolgan jonivor kontenti uchun foydalaning. Shaxsiy maʼlumotlar, haqorat, spam, noqonuniy kontent yoki ruxsatsiz mualliflik materiallarini joylamang.',
      _RussianStrings() =>
        'Используйте Mushukistan только для законного контента о кошках и потерянных питомцах, которым вы вправе делиться. Не публикуйте личные данные, оскорбления, спам, незаконный контент или материалы без разрешения правообладателя.',
      _ =>
        'Use Mushukistan only for lawful cat and lost-pet content you have permission to share. Do not post private personal data, harassment, spam, illegal content, or copyrighted material without permission.',
    };
  }

  String get accountDeletion {
    return switch (this) {
      _UzbekStrings() => 'Hisobni oʻchirish',
      _RussianStrings() => 'Удаление аккаунта',
      _ => 'Account deletion',
    };
  }

  // A one-line hint like the other rows; the confirmation dialog says what is deleted.
  String get accountDeletionRowHint => switch (this) {
        _UzbekStrings() => 'Butunlay, tasdiqlaganingizdan keyin',
        _RussianStrings() => 'Навсегда, после подтверждения',
        _ => 'Permanent, after you confirm',
      };

  String get chooseYourLanguage {
    return switch (this) {
      _UzbekStrings() => 'Tilni tanlang',
      _RussianStrings() => 'Выберите язык',
      _ => 'Choose your language',
    };
  }

  String get chooseLanguageSubtitle {
    return switch (this) {
      _UzbekStrings() =>
        'Mushukistan ichida ishlatmoqchi boʻlgan tilni tanlang.',
      _RussianStrings() => 'На каком языке показывать Mushukistan?',
      _ => 'Set the language you want to use inside Mushukistan.',
    };
  }

  String get continueAction {
    return switch (this) {
      _UzbekStrings() => 'Davom etish',
      _RussianStrings() => 'Продолжить',
      _ => 'Continue',
    };
  }

  /// The donation button on the user's own profile. It used to say "author", which read as
  /// the user's own account (UX-16).
  String get donateToAuthor {
    return switch (this) {
      _UzbekStrings() => 'Ilovani qoʻllab-quvvatlash',
      _RussianStrings() => 'Поддержать приложение',
      _ => 'Support the app',
    };
  }

  String get supportCardNumber => '5614 6810 1028 4564';

  String get supportRecipient {
    return switch (this) {
      _UzbekStrings() => 'Qabul qiluvchi: Sardor Muxtorov',
      _RussianStrings() =>
        '\u{041F}\u{043E}\u{043B}\u{0443}\u{0447}\u{0430}\u{0442}\u{0435}\u{043B}\u{044C}: Sardor Muxtorov',
      _ => 'Recipient: Sardor Muxtorov',
    };
  }

  String get supportCardIntro {
    return switch (this) {
      _UzbekStrings() =>
        'Agar ishimni qoʻllab-quvvatlamoqchi boʻlsangiz, kartam:',
      _RussianStrings() => 'Если хотите поддержать мою работу, вот моя карта:',
      _ => 'If you’d like to support my work, here’s my card:',
    };
  }

  String get copyCardNumber {
    return switch (this) {
      _UzbekStrings() => 'Karta raqamini nusxalash',
      _RussianStrings() =>
        '\u{421}\u{43a}\u{43e}\u{43f}\u{438}\u{440}\u{43e}\u{432}\u{430}\u{442}\u{44c} \u{43d}\u{43e}\u{43c}\u{435}\u{440} \u{43a}\u{430}\u{440}\u{442}\u{44b}',
      _ => 'Copy card number',
    };
  }

  String get cardNumberCopied {
    return switch (this) {
      _UzbekStrings() => 'Karta raqami nusxalandi.',
      _RussianStrings() =>
        '\u{41d}\u{43e}\u{43c}\u{435}\u{440} \u{43a}\u{430}\u{440}\u{442}\u{44b} \u{441}\u{43a}\u{43e}\u{43f}\u{438}\u{440}\u{43e}\u{432}\u{430}\u{43d}.',
      _ => 'Card number copied.',
    };
  }

  String get startExploring {
    return switch (this) {
      _UzbekStrings() => 'Boshlash',
      _RussianStrings() => 'Начать',
      _ => 'Start exploring',
    };
  }

  String get lostPet {
    return switch (this) {
      _UzbekStrings() => 'Yoʻqolgan jonivor',
      _RussianStrings() => 'Потерянный питомец',
      _ => 'Lost pet',
    };
  }

  /// Short status words of the badge on a Feed photo.
  String get feedStatusLost => switch (this) {
        _UzbekStrings() => 'Yoʻqolgan',
        _RussianStrings() => 'Потерялся',
        _ => 'Lost',
      };

  String get feedStatusNeedsHelp => switch (this) {
        _UzbekStrings() => 'Yordam kerak',
        _RussianStrings() => 'Нужна помощь',
        _ => 'Needs help',
      };

  String get feedStatusLookingForHome => switch (this) {
        _UzbekStrings() => 'Uy izlayapti',
        _RussianStrings() => 'Ищет дом',
        _ => 'Looking for a home',
      };

  String get create {
    return switch (this) {
      _UzbekStrings() => 'Yaratish',
      _RussianStrings() => 'Создать',
      _ => 'Create',
    };
  }

  String get catObservation {
    return switch (this) {
      _UzbekStrings() => 'Mushuk posti',
      _RussianStrings() => 'Пост о кошке',
      _ => 'Cat post',
    };
  }

  String get shareCatPost => switch (this) {
        _UzbekStrings() => 'Mushuk haqida post ulashing',
        _RussianStrings() => 'Поделитесь постом о кошке',
        _ => 'Share a cat post',
      };

  String get shareCatPostSubtitle => switch (this) {
        _UzbekStrings() => 'Mushuk haqida rasm, lahza yoki yangilik ulashing.',
        _RussianStrings() => 'Поделитесь фото, моментом или новостью о кошке.',
        _ => 'Share a photo, moment, or update about a cat.',
      };

  String get helpThisCat => switch (this) {
        _UzbekStrings() => 'Bu mushukka yordam bering',
        _RussianStrings() => 'Помогите этой кошке',
        _ => 'Help this cat',
      };

  String get helpThisCatSubtitle => switch (this) {
        _UzbekStrings() =>
          'Mushuk qayerdaligini va unga qanday yordam kerakligini ayting.',
        _RussianStrings() =>
          'Покажите, где кошка, и расскажите, какая помощь ей нужна.',
        _ => 'Show where the cat is and tell the community what help it needs.',
      };

  String get catPostLocationHelp => switch (this) {
        _UzbekStrings() => 'Post xaritada chiqishi uchun joylashuv qoʻshing.',
        _RussianStrings() => 'Добавьте место, чтобы пост появился на карте.',
        _ => 'Add a location to show this post on the Map.',
      };

  String get locationSelected => switch (this) {
        _UzbekStrings() => 'Joylashuv tanlandi',
        _RussianStrings() => 'Место выбрано',
        _ => 'Location selected',
      };

  /// A picked point as a place name (QA P15): its Tashkent district from offline OSM boundaries,
  /// or the coordinates outside them.
  String placeName(double latitude, double longitude) {
    final district = tashkentDistrictAt(latitude, longitude);
    if (district == null) {
      return '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
    }
    return switch (this) {
      _UzbekStrings() => district.uz,
      _RussianStrings() => district.ru,
      _ => district.en,
    };
  }

  /// Location could not be used (QA P5).
  String get locationAccessTitle => switch (this) {
        _UzbekStrings() => 'Joylashuvni aniqlab boʻlmadi',
        _RussianStrings() => 'Не удалось определить место',
        _ => 'Could not find your location',
      };

  String get locationDeniedMessage => switch (this) {
        _UzbekStrings() =>
          'Mushukistanga joylashuvni aniqlashga ruxsat berilmadi. Keyingi urinishda ruxsat berishingiz mumkin.',
        _RussianStrings() =>
          'Вы не разрешили Mushukistan определять местоположение. Разрешить можно при следующей попытке.',
        _ =>
          'Mushukistan was not allowed to use your location. You can allow it on the next try.',
      };

  String get locationDeniedForeverMessage => switch (this) {
        _UzbekStrings() =>
          'Telefon sozlamalarida Mushukistan uchun joylashuvga ruxsat oʻchirilgan. Uni sozlamalarda yoqish mumkin.',
        _RussianStrings() =>
          'Доступ к геолокации для Mushukistan выключен в настройках телефона. Его можно включить там.',
        _ =>
          'Location access for Mushukistan is turned off in your phone settings. You can turn it on there.',
      };

  /// On the web the browser, not the phone settings, holds the permission (UX-13).
  String get locationBlockedInBrowserMessage => switch (this) {
        _UzbekStrings() =>
          'Brauzer bu saytga joylashuvni aniqlashga ruxsat bermadi. Ruxsat berish uchun sayt manzili yonidagi belgini bosing, «Joylashuv»ni yoqing va qayta urinib koʻring.',
        _RussianStrings() =>
          'Браузер запретил этому сайту определять местоположение. Чтобы разрешить, нажмите на значок рядом с адресом сайта, включите «Геолокация» и попробуйте ещё раз.',
        _ =>
          'Your browser blocked location for this site. To allow it, tap the icon next to the site address, turn on Location and try again.',
      };

  String get locationServicesOffMessage => switch (this) {
        _UzbekStrings() =>
          'Telefoningizda joylashuv xizmati oʻchirilgan. Uni sozlamalarda yoqish mumkin.',
        _RussianStrings() =>
          'Геолокация на телефоне выключена. Её можно включить в настройках.',
        _ =>
          'Location is turned off on your phone. You can turn it on in settings.',
      };

  String get locationUnavailableMessage => switch (this) {
        _UzbekStrings() =>
          'Telefon joylashuvni aniqlay olmadi. Qayta urinib koʻring.',
        _RussianStrings() =>
          'Телефон не смог определить местоположение. Попробуйте ещё раз.',
        _ => 'Your phone could not determine the location. Try again.',
      };

  String get openPhoneSettings => switch (this) {
        _UzbekStrings() => 'Sozlamalarni ochish',
        _RussianStrings() => 'Открыть настройки',
        _ => 'Open settings',
      };

  String get chooseOnMap => switch (this) {
        _UzbekStrings() => 'Xaritadan tanlash',
        _RussianStrings() => 'Выбрать на карте',
        _ => 'Choose on map',
      };

  String get tapMapForLocation => switch (this) {
        _UzbekStrings() => 'Joylashuvni tanlash uchun xaritaga bosing.',
        _RussianStrings() => 'Нажмите на карту, чтобы выбрать место.',
        _ => 'Tap the map to choose a location.',
      };

  String get addNoteOptional => switch (this) {
        _UzbekStrings() => 'Izoh qoʻshish (ixtiyoriy)',
        _RussianStrings() => 'Добавить заметку (необязательно)',
        _ => 'Add a note (optional)',
      };

  String get helpDetailsLabel => switch (this) {
        _UzbekStrings() => 'Mushukka qanday yordam kerak?',
        _RussianStrings() => 'Какая помощь нужна кошке?',
        _ => 'What help does the cat need?',
      };

  String get helpNeededSection => switch (this) {
        _UzbekStrings() => 'Qanday yordam kerak',
        _RussianStrings() => 'Какая помощь нужна',
        _ => 'What help is needed',
      };

  String get helpDetailsRequired => switch (this) {
        _UzbekStrings() => 'Mushukka qanday yordam kerakligini yozing.',
        _RussianStrings() => 'Расскажите, какая помощь нужна кошке.',
        _ => 'Describe what help the cat needs.',
      };

  String get helpRequestPublished => switch (this) {
        _UzbekStrings() => 'Yordam soʻrovi joylandi',
        _RussianStrings() => 'Просьба о помощи опубликована',
        _ => 'Help request published',
      };

  String get removePhoto => switch (this) {
        _UzbekStrings() => 'Rasmni olib tashlash',
        _RussianStrings() => 'Удалить фото',
        _ => 'Remove photo',
      };

  /// Names one photo of a draft, so several removal buttons stay distinct.
  String removePhotoNumber(int position, int total) => switch (this) {
        _UzbekStrings() => '$position-rasmni olib tashlash ($total tadan)',
        _RussianStrings() => 'Удалить фото $position из $total',
        _ => 'Remove photo $position of $total',
      };

  String get showPassword => switch (this) {
        _UzbekStrings() => 'Parolni koʻrsatish',
        _RussianStrings() => 'Показать пароль',
        _ => 'Show password',
      };

  String get hidePassword => switch (this) {
        _UzbekStrings() => 'Parolni yashirish',
        _RussianStrings() => 'Скрыть пароль',
        _ => 'Hide password',
      };

  String get needsHelpCreateSubtitle => switch (this) {
        _UzbekStrings() =>
          'Yordamga muhtoj mushukni va uning joylashuvini ulashing.',
        _RussianStrings() =>
          'Расскажите о кошке, которой нужна помощь, и покажите, где она.',
        _ => 'Share a cat that needs help and show where it is.',
      };

  String get needsHelpLocationRequired {
    return switch (this) {
      _UzbekStrings() => 'Mushukka yordam kerak posti uchun joylashuv kerak.',
      _RussianStrings() => 'Укажите на карте, где кошка.',
      _ => 'A location is required for a Cat needs help post.',
    };
  }

  String get needsHelpLocationHelp {
    return switch (this) {
      _UzbekStrings() =>
        'Odamlar mushukni topa olishi uchun joylashuvni tasdiqlang.',
      _RussianStrings() => 'Укажите место, чтобы кошку могли найти.',
      _ => 'Confirm the location so people can find the cat.',
    };
  }

  String get publishNeedsHelp {
    return switch (this) {
      _UzbekStrings() => 'Yordam soʻrovini joylash',
      _RussianStrings() => 'Опубликовать просьбу о помощи',
      _ => 'Publish help request',
    };
  }

  String get lostPetAlertSubtitle => switch (this) {
        _UzbekStrings() =>
          'Yoʻqolgan jonivor va u oxirgi marta qayerda koʻrilgani haqida xabar bering.',
        _RussianStrings() => 'Расскажите, где питомца видели в последний раз.',
        _ => 'Report a missing pet and where it was last seen.',
      };

  String get findANewHome {
    return switch (this) {
      _UzbekStrings() => 'Yangi uy topish',
      _RussianStrings() => 'Найти новый дом',
      _ => 'Find a new home',
    };
  }

  String get findANewHomeSubtitle => switch (this) {
        _UzbekStrings() =>
          'Rasm va maʼlumotlar bilan jonivorga yangi uy topishga yordam bering.',
        _RussianStrings() => 'Добавьте фото и расскажите о питомце.',
        _ => 'Help a pet find a new home with a photo and details.',
      };

  String get preparingPhotoForUpload {
    return switch (this) {
      _UzbekStrings() => 'Rasm yuklashga tayyorlanmoqda...',
      _RussianStrings() => 'Фото готовится к загрузке...',
      _ => 'Preparing photo for upload...',
    };
  }

  String get couldNotPreparePhoto {
    return switch (this) {
      _UzbekStrings() =>
        'Rasmni tayyorlab boʻlmadi. Boshqa JPEG yoki PNG rasmni tanlang.',
      _RussianStrings() =>
        'Не получилось обработать фото. Выберите другое (JPEG или PNG).',
      _ => 'Could not prepare the photo. Choose another JPEG or PNG image.',
    };
  }

  String get unsupportedPhotoFormat {
    return switch (this) {
      _UzbekStrings() => 'Faqat JPEG yoki PNG rasmlarni tanlang.',
      _RussianStrings() => 'Выберите изображение в формате JPEG или PNG.',
      _ => 'Choose a JPEG or PNG image.',
    };
  }

  String get heifPhotoUnsupported {
    return switch (this) {
      _UzbekStrings() =>
        'HEIC/HEIF rasmni ochib boʻlmadi. Uni JPEG formatida saqlab, qayta tanlang.',
      _RussianStrings() =>
        'Не удалось открыть HEIC/HEIF. Сохраните фото как JPEG и выберите его снова.',
      _ =>
        'Could not open this HEIC/HEIF photo. Save it as JPEG and select it again.',
    };
  }

  String get photoUploadTimedOut {
    return switch (this) {
      _UzbekStrings() =>
        'Rasm yuklash juda uzoq davom etdi. Internetni tekshirib, qayta urinib koʻring.',
      _RussianStrings() =>
        'Фото загружалось слишком долго. Проверьте интернет и попробуйте ещё раз.',
      _ => 'Photo upload timed out. Check your connection and try again.',
    };
  }

  String get photoUploadNetworkError {
    return switch (this) {
      _UzbekStrings() =>
        'Rasm yuklanmadi. Internetni tekshirib, qayta urinib koʻring.',
      _RussianStrings() =>
        'Не удалось загрузить фото. Проверьте интернет и попробуйте ещё раз.',
      _ => 'Photo upload failed. Check your connection and try again.',
    };
  }

  String get photoUploadStorageError {
    return switch (this) {
      _UzbekStrings() => 'Rasm yuklanmadi. Keyinroq qayta urinib koʻring.',
      _RussianStrings() =>
        'Не удалось загрузить фото. Повторите попытку позже.',
      _ => 'Photo upload failed. Try again later.',
    };
  }

  String get publicationOutcomeUnknown => switch (this) {
        _RussianStrings() =>
          'Возможно, публикация уже создана. Проверьте это, прежде чем отправлять снова. Черновик сохранён на этом экране.',
        _UzbekStrings() =>
          'Post saqlangan boʻlishi mumkin. Qayta yuborishdan oldin holatini tekshiring. Qoralama shu ekranda saqlanadi.',
        _ =>
          'Your post may already be saved. Check its status before resending. Your draft is kept on this screen.',
      };

  /// The publish request never reached the server (E2E-16). The button keeps the same
  /// publication key, so pressing it again cannot publish twice.
  String get publicationNotConnected => switch (this) {
        _RussianStrings() =>
          'Не удалось связаться с сервером. Проверьте интернет. Черновик сохранён на этом экране: когда связь появится, нажмите «Проверить, опубликовано ли». Публикация не появится дважды.',
        _UzbekStrings() =>
          'Server bilan bogʻlanib boʻlmadi. Internetni tekshiring. Qoralama shu ekranda saqlandi: aloqa tiklangach, «Post holatini tekshirish» tugmasini bosing. Post ikki marta chiqmaydi.',
        _ =>
          'Could not reach the server. Check your internet connection. Your draft is kept on this screen: when you are back online, tap "Check publication status". The post will not be published twice.',
      };

  String get publicationCompletedUnavailable => switch (this) {
        _RussianStrings() =>
          'Публикация уже создана, но открыть её отсюда нельзя. Чтобы создать новую, начните заново.',
        _UzbekStrings() =>
          'Post allaqachon chop etilgan, lekin uni bu yerda ochib boʻlmaydi. Boshqa post uchun yangi qoralama boshlang.',
        _ =>
          'This post was already published and cannot be opened here. To create another post, start a new draft.',
      };

  String get publicationAlreadyPublished => switch (this) {
        _RussianStrings() => 'Уже опубликовано',
        _UzbekStrings() => 'Allaqachon chop etilgan',
        _ => 'Already published',
      };

  String get checkPublicationStatus => switch (this) {
        _RussianStrings() => 'Проверить, опубликовано ли',
        _UzbekStrings() => 'Post holatini tekshirish',
        _ => 'Check publication status',
      };

  String get photoUploadRequiresSignIn {
    return switch (this) {
      _UzbekStrings() => 'Rasm yuklash uchun qayta kiring.',
      _RussianStrings() => 'Войдите снова, чтобы загрузить фото.',
      _ => 'Sign in again to upload the photo.',
    };
  }

  String get invalidPhoto {
    return switch (this) {
      _UzbekStrings() =>
        'Rasm buzilgan yoki uni oʻqib boʻlmaydi. Boshqa rasmni tanlang.',
      _RussianStrings() =>
        'Изображение повреждено или не читается. Выберите другое фото.',
      _ => 'The image is damaged or unreadable. Choose another photo.',
    };
  }

  String get photoTooLarge {
    return switch (this) {
      _UzbekStrings() => 'Rasm juda katta. Kichikroq rasmni tanlang.',
      _RussianStrings() =>
        'Изображение слишком большое. Выберите фото меньшего размера.',
      _ => 'The image is too large. Choose a smaller photo.',
    };
  }

  String get couldNotReadPhoto {
    return switch (this) {
      _UzbekStrings() =>
        'Rasmni qurilmadan oʻqib boʻlmadi. Qayta urinib koʻring.',
      _RussianStrings() =>
        'Не удалось прочитать фото с устройства. Попробуйте ещё раз.',
      _ => 'Could not read the photo from this device. Try again.',
    };
  }

  String get continueDraft {
    return switch (this) {
      _UzbekStrings() => 'Qoralamani davom ettirish',
      _RussianStrings() => 'Продолжить черновик',
      _ => 'Continue draft',
    };
  }

  String get deleteDraft {
    return switch (this) {
      _UzbekStrings() => 'Qoralamani oʻchirish',
      _RussianStrings() => 'Удалить черновик',
      _ => 'Delete draft',
    };
  }

  String get draftDeleted {
    return switch (this) {
      _UzbekStrings() => 'Qoralama oʻchirildi.',
      _RussianStrings() => 'Черновик удалён.',
      _ => 'Draft deleted.',
    };
  }

  /// Singular place types, used after a place's own name on Map markers
  /// ("Elvet, veterinary clinic").
  String get placeTypeVeterinary => switch (this) {
        _UzbekStrings() => 'veterinariya klinikasi',
        _RussianStrings() => 'ветклиника',
        _ => 'veterinary clinic',
      };

  String get placeTypeVetPharmacy => switch (this) {
        _UzbekStrings() => 'veterinariya dorixonasi',
        _RussianStrings() => 'ветаптека',
        _ => 'vet pharmacy',
      };

  String get placeTypePetShop => switch (this) {
        _UzbekStrings() => 'zoodoʻkon',
        _RussianStrings() => 'зоомагазин',
        _ => 'pet shop',
      };

  String get placeTypeShelter => switch (this) {
        _UzbekStrings() => 'boshpana',
        _RussianStrings() => 'приют',
        _ => 'shelter',
      };

  String get addCatPhotos {
    return switch (this) {
      _UzbekStrings() => 'Mushuk rasmlarini qoʻshish',
      _RussianStrings() => 'Добавить фото кошки',
      _ => 'Add cat photos',
    };
  }

  String get selectUpToFivePhotos {
    return switch (this) {
      _UzbekStrings() => 'Besh tagacha rasm tanlang.',
      _RussianStrings() => 'Выберите до пяти фото.',
      _ => 'Select up to five photos.',
    };
  }

  String get takeAPhoto {
    return switch (this) {
      _UzbekStrings() => 'Rasmga olish',
      _RussianStrings() => 'Сделать фото',
      _ => 'Take a photo',
    };
  }

  String get useCameraThenChooseLocation {
    return switch (this) {
      _UzbekStrings() => 'Kameradan foydalaning, keyin joylashuvni tanlang.',
      _RussianStrings() => 'Используйте камеру, затем выберите место.',
      _ => 'Use the camera, then choose location.',
    };
  }

  String get deleteDraftTitle {
    return switch (this) {
      _UzbekStrings() => 'Qoralama oʻchirilsinmi?',
      _RussianStrings() => 'Удалить черновик?',
      _ => 'Delete draft?',
    };
  }

  String get deleteDraftMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Bu qoralamadagi tanlangan rasmlar, joylashuv, mushuk ismi va tavsifni olib tashlaydi.',
      _RussianStrings() =>
        'Это удалит из черновика выбранные фото, место, имя кошки и описание.',
      _ =>
        'This removes the selected photos, location, cat name, and description from this draft.',
    };
  }

  String get deleteLostPetDraftMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Bu qoralamadagi tanlangan rasmlar, oxirgi koʻrilgan joy, jonivor nomi va qoʻshimcha maʼlumotni olib tashlaydi.',
      _RussianStrings() =>
        'Это удалит из черновика выбранные фото, место, где питомца видели последний раз, имя питомца и дополнительную информацию.',
      _ =>
        'This removes the selected photos, last-seen location, pet name, and additional information from this draft.',
    };
  }

  String get deleteRehomingDraftMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Bu qoralamadagi tanlangan rasmlar, jonivor nomi va qoʻshimcha maʼlumotni olib tashlaydi.',
      _RussianStrings() =>
        'Это удалит из черновика выбранные фото, имя питомца и дополнительную информацию.',
      _ =>
        'This removes the selected photos, pet name, and additional information from this draft.',
    };
  }

  /// The Cat post draft card on Create (UX-17): what the draft is and how many photos it has,
  /// instead of «Статус черновика».
  String catPostDraftLabel({required bool needsHelp, required int photoCount}) {
    return switch (this) {
      _UzbekStrings() =>
        '${needsHelp ? 'Yordam soʻrovi qoralamasi' : 'Mushuk posti qoralamasi'}, '
            '${photoCount == 0 ? 'rasmsiz' : '$photoCount ta rasm'}',
      _RussianStrings() =>
        'Черновик: ${needsHelp ? 'кошке нужна помощь' : 'пост о кошке'}, '
            '${photoCount == 0 ? 'без фото' : '$photoCount фото'}',
      _ => '${needsHelp ? 'Cat needs help draft' : 'Cat post draft'}, '
          '${photoCount == 0 ? 'no photos' : photoCount == 1 ? '1 photo' : '$photoCount photos'}',
    };
  }

  String get lostPetDraftLabel {
    return switch (this) {
      _UzbekStrings() => 'Yoʻqolgan jonivor qoralamasi',
      _RussianStrings() => 'Черновик: потерянный питомец',
      _ => 'Lost pet draft',
    };
  }

  String get rehomingDraftLabel {
    return switch (this) {
      _UzbekStrings() => 'Uy topish qoralamasi',
      _RussianStrings() => 'Черновик: пристройство',
      _ => 'Rehoming draft',
    };
  }

  String get delete {
    return switch (this) {
      _UzbekStrings() => 'Oʻchirish',
      _RussianStrings() => 'Удалить',
      _ => 'Delete',
    };
  }

  String get useCurrentLocationTitle {
    return switch (this) {
      _UzbekStrings() => 'Joriy joylashuv ishlatilsinmi?',
      _RussianStrings() => 'Использовать текущее местоположение?',
      _ => 'Use current location?',
    };
  }

  String get useCurrentLocationMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Mushukistan joriy joylashuvingizni oʻqib, uni ushbu postga biriktiradi. Postni joylasangiz, mushuk joylashuvi boshqa foydalanuvchilarga koʻrinishi mumkin.',
      _RussianStrings() =>
        'Мы добавим к посту ваше текущее местоположение. После публикации место кошки может быть видно другим пользователям.',
      _ =>
        'Mushukistan will read your current location and attach it to this post. If you publish the post, that cat location can be visible to other users.',
    };
  }

  String get draftStatus {
    return switch (this) {
      _UzbekStrings() => 'Qoralama holati',
      _RussianStrings() => 'Статус черновика',
      _ => 'Draft status',
    };
  }

  String get photo {
    return switch (this) {
      _UzbekStrings() => 'Rasm',
      _RussianStrings() => 'Фото',
      _ => 'Photo',
    };
  }

  String get selected {
    return switch (this) {
      _UzbekStrings() => 'Tanlangan',
      _RussianStrings() => 'Выбрано',
      _ => 'Selected',
    };
  }

  String get missing {
    return switch (this) {
      _UzbekStrings() => 'Yetishmayapti',
      _RussianStrings() => 'Не указано',
      _ => 'Missing',
    };
  }

  String get location {
    return switch (this) {
      _UzbekStrings() => 'Joylashuv',
      _RussianStrings() => 'Местоположение',
      _ => 'Location',
    };
  }

  String get set {
    return switch (this) {
      _UzbekStrings() => 'Belgilangan',
      _RussianStrings() => 'Указано',
      _ => 'Set',
    };
  }

  String get catChoice {
    return switch (this) {
      _UzbekStrings() => 'Mushuk tanlovi',
      _RussianStrings() => 'Выбор кошки',
      _ => 'Cat choice',
    };
  }

  String get newCat {
    return switch (this) {
      _UzbekStrings() => 'Yangi mushuk',
      _RussianStrings() => 'Новая кошка',
      _ => 'New cat',
    };
  }

  String get existingCat {
    return switch (this) {
      _UzbekStrings() => 'Mavjud mushuk',
      _RussianStrings() => 'Существующая кошка',
      _ => 'Existing cat',
    };
  }

  String get visibility {
    return switch (this) {
      _UzbekStrings() => 'Koʻrinish',
      _RussianStrings() => 'Видимость',
      _ => 'Visibility',
    };
  }

  String get public {
    return switch (this) {
      _UzbekStrings() => 'Ochiq',
      _RussianStrings() => 'Публично',
      _ => 'Public',
    };
  }

  String get choosePhotoFirst {
    return switch (this) {
      _UzbekStrings() => 'Avval rasm tanlang.',
      _RussianStrings() => 'Сначала выберите фото.',
      _ => 'Choose a photo first.',
    };
  }

  String get attachLocationHelp {
    return switch (this) {
      _UzbekStrings() => 'Post xaritada chiqishi uchun joylashuv qoʻshing.',
      _RussianStrings() => 'Добавьте место, чтобы пост появился на карте.',
      _ => 'Add a location to show this post on the Map.',
    };
  }

  String get useMyCurrentLocation {
    return switch (this) {
      _UzbekStrings() => 'Joriy joylashuvimdan foydalanish',
      _RussianStrings() => 'Использовать моё местоположение',
      _ => 'Use my current location',
    };
  }

  String get markOnMap {
    return switch (this) {
      _UzbekStrings() => 'Xaritada belgilash',
      _RussianStrings() => 'Отметить на карте',
      _ => 'Mark on map',
    };
  }

  String get continueWithoutLocation {
    return switch (this) {
      _UzbekStrings() => 'Joylashuvsiz davom etish',
      _RussianStrings() => 'Продолжить без места',
      _ => 'Continue without location',
    };
  }

  String get couldNotResolveYourLocation {
    return switch (this) {
      _UzbekStrings() => 'Joylashuvingizni aniqlab boʻlmadi.',
      _RussianStrings() => 'Не удалось определить ваше местоположение.',
      _ => 'Could not resolve your location.',
    };
  }

  String get useThisLocation {
    return switch (this) {
      _UzbekStrings() => 'Shu joylashuvdan foydalanish',
      _RussianStrings() => 'Использовать это место',
      _ => 'Use this location',
    };
  }

  String get locatedObservation {
    return switch (this) {
      _UzbekStrings() => 'Joylashuv qoʻshildi',
      _RussianStrings() => 'Место добавлено',
      _ => 'Location added',
    };
  }

  /// Neutral wording for a publication that cannot be shown: it never says
  /// whether it was deleted, removed by a moderator, hidden or blocked.
  String get publicationUnavailableTitle => switch (this) {
        _UzbekStrings() => 'Bu nashr mavjud emas',
        _RussianStrings() => 'Публикация недоступна',
        _ => 'This publication is not available',
      };

  String get publicationUnavailableMessage => switch (this) {
        _UzbekStrings() =>
          'U olib tashlangan yoki endi siz uchun koʻrinmaydigan boʻlishi mumkin.',
        _RussianStrings() => 'Возможно, его удалили или скрыли.',
        _ => 'It may have been removed or is no longer visible to you.',
      };

  String get goToFeed => switch (this) {
        _UzbekStrings() => 'Lentaga oʻtish',
        _RussianStrings() => 'Перейти в ленту',
        _ => 'Go to Feed',
      };

  String get changeLocation {
    return switch (this) {
      _UzbekStrings() => 'Joylashuvni oʻzgartirish',
      _RussianStrings() => 'Изменить место',
      _ => 'Change location',
    };
  }

  String get addLocation {
    return switch (this) {
      _UzbekStrings() => 'Joylashuv qoʻshish',
      _RussianStrings() => 'Добавить место',
      _ => 'Add location',
    };
  }

  String get matchCatAndAddDetails {
    return switch (this) {
      _UzbekStrings() => 'Mushukni moslang va tafsilot qoʻshing',
      _RussianStrings() => 'Сопоставьте кошку и добавьте детали',
      _ => 'Match the cat and add details',
    };
  }

  String get feedOnlyObservationHelp {
    return switch (this) {
      _UzbekStrings() => 'Post xaritada chiqishi uchun joylashuv qoʻshing.',
      _RussianStrings() => 'Добавьте место, чтобы пост появился на карте.',
      _ => 'Add a location to show this post on the Map.',
    };
  }

  String get newCatNameOptional {
    return switch (this) {
      _UzbekStrings() => 'Yangi mushuk nomi (ixtiyoriy)',
      _RussianStrings() => 'Имя новой кошки (необязательно)',
      _ => 'New cat name (optional)',
    };
  }

  String get unknown {
    return switch (this) {
      _UzbekStrings() => 'Nomaʼlum',
      _RussianStrings() => 'Неизвестно',
      _ => 'Unknown',
    };
  }

  String get healthy {
    return switch (this) {
      _UzbekStrings() => 'Sogʻlom',
      _RussianStrings() => 'Здорова',
      _ => 'Healthy',
    };
  }

  String get catStatus {
    return switch (this) {
      _UzbekStrings() => 'Mushuk holati',
      _RussianStrings() => 'Состояние кошки',
      _ => 'Cat status',
    };
  }

  String get publishObservation {
    return switch (this) {
      _UzbekStrings() => 'Postni joylash',
      _RussianStrings() => 'Опубликовать пост',
      _ => 'Publish post',
    };
  }

  String get nearbyCats {
    return switch (this) {
      _UzbekStrings() => 'Yaqindagi mushuklar',
      _RussianStrings() => 'Кошки рядом',
      _ => 'Nearby cats',
    };
  }

  String get noNearbyCatsFound {
    return switch (this) {
      _UzbekStrings() => 'Yaqinda mushuk topilmadi.',
      _RussianStrings() => 'Кошек рядом не найдено.',
      _ => 'No nearby cats found.',
    };
  }

  String get thisIsNewCat {
    return switch (this) {
      _UzbekStrings() => 'Bu yangi mushuk',
      _RussianStrings() => 'Это новая кошка',
      _ => 'This is a new cat',
    };
  }

  String get published {
    return switch (this) {
      _UzbekStrings() => 'Joylandi',
      _RussianStrings() => 'Опубликовано',
      _ => 'Published',
    };
  }

  String get observationPublished {
    return switch (this) {
      _UzbekStrings() => 'Post joylandi',
      _RussianStrings() => 'Пост опубликован',
      _ => 'Post published',
    };
  }

  String get observationSentToBackend {
    return switch (this) {
      _UzbekStrings() => 'Postingiz joylandi.',
      _RussianStrings() => 'Ваш пост опубликован.',
      _ => 'Your post was published.',
    };
  }

  String get viewFeed {
    return switch (this) {
      _UzbekStrings() => 'Lentani koʻrish',
      _RussianStrings() => 'Открыть ленту',
      _ => 'View feed',
    };
  }

  String get addAnother {
    return switch (this) {
      _UzbekStrings() => 'Yana qoʻshish',
      _RussianStrings() => 'Добавить ещё',
      _ => 'Add another',
    };
  }

  String addPhotosCount(int count) {
    return switch (this) {
      _UzbekStrings() => 'Rasm qoʻshish ($count/5)',
      _RussianStrings() => 'Добавить фото ($count/5)',
      _ => 'Add photos ($count/5)',
    };
  }

  String get rehoming {
    return switch (this) {
      _UzbekStrings() => 'Uy topish',
      _RussianStrings() => 'Пристройство',
      _ => 'Rehoming',
    };
  }

  String get createRehomingPost {
    return switch (this) {
      _UzbekStrings() => 'Uy topish postini yaratish',
      _RussianStrings() => 'Объявление о поиске нового дома',
      _ => 'Create a rehoming post',
    };
  }

  String get createRehomingPostHelp {
    return switch (this) {
      _UzbekStrings() =>
        'Mushuk va unga qanday uy kerakligini tasvirlang. Bu yoʻqolgan jonivor eʼlonlaridan alohida va xarita joylashuvini talab qilmaydi.',
      _RussianStrings() => 'Расскажите о питомце и о том, какой дом ему нужен.',
      _ =>
        'Describe the cat and the kind of home they need. This is separate from lost-pet alerts and does not require a map location.',
    };
  }

  String get petName {
    return switch (this) {
      _UzbekStrings() => 'Jonivor nomi',
      _RussianStrings() => 'Имя питомца',
      _ => "Pet's name",
    };
  }

  /// An example name in the pet name field; it was the English 'Mittens' everywhere (APP-09).
  String get petNameHint {
    return switch (this) {
      _UzbekStrings() => 'Masalan, Barsik',
      _RussianStrings() => 'Например, Барсик',
      _ => 'For example, Mittens',
    };
  }

  String get petNameRequired {
    return switch (this) {
      _UzbekStrings() => 'Jonivor nomini kiriting.',
      _RussianStrings() => 'Введите имя питомца.',
      _ => "Enter the pet's name.",
    };
  }

  String get additionalInformation {
    return switch (this) {
      _UzbekStrings() => 'Qoʻshimcha maʼlumot',
      _RussianStrings() => 'Дополнительная информация',
      _ => 'Additional information',
    };
  }

  String get adoptionInfoHint {
    return switch (this) {
      _UzbekStrings() => 'Yoshi, xarakteri, salomatligi va qanday uy maʼqul.',
      _RussianStrings() => 'Возраст, характер, здоровье и какой дом подойдёт.',
      _ => 'Age, personality, health notes, and preferred home.',
    };
  }

  String get addAtLeastOnePhoto {
    return switch (this) {
      _UzbekStrings() => 'Kamida bitta rasm qoʻshing.',
      _RussianStrings() => 'Добавьте хотя бы одно фото.',
      _ => 'Add at least one photo.',
    };
  }

  String get legalUpdateTitle {
    return switch (this) {
      _UzbekStrings() =>
        'Foydalanish shartlari va Maxfiylik siyosatini yangiladik',
      _RussianStrings() => 'Мы обновили Условия и Политику конфиденциальности',
      _ => 'We updated our Terms and Privacy Policy',
    };
  }

  String get legalUpdateBody {
    return switch (this) {
      _UzbekStrings() =>
        'Mushukistanʼdan foydalanishni davom ettirish uchun yangilangan Foydalanish shartlari va Maxfiylik siyosati bilan tanishing. Oʻzgarishlar, jumladan, egalarining kontaktlari koʻrsatilishiga (faqat tizimga kirgan foydalanuvchilarga va cheklov bilan) hamda ixtiyoriy analitika va bildirishnomalar ishlashiga tegishli. «Qabul qilish va davom etish» tugmasini bosish orqali ikkala hujjatni oʻqiganingizni va qabul qilishingizni tasdiqlaysiz.',
      _RussianStrings() =>
        'Чтобы продолжить пользоваться Mushukistan, ознакомьтесь с обновлёнными Условиями использования и Политикой конфиденциальности. Изменения касаются в том числе показа контактов владельцев (только вошедшим пользователям и с ограничениями) и работы необязательной аналитики и уведомлений. Нажимая «Принять и продолжить», вы подтверждаете, что прочитали оба документа и принимаете их.',
      _ =>
        'To keep using Mushukistan, please review the updated Terms of Service and Privacy Policy. Changes include how owner contact details are shared (only with signed-in users, within limits) and how optional analytics and notifications work. Tapping Accept and continue confirms that you have read and accept both documents.',
    };
  }

  String get legalUpdateAccept {
    return switch (this) {
      _UzbekStrings() => 'Qabul qilish va davom etish',
      _RussianStrings() => 'Принять и продолжить',
      _ => 'Accept and continue',
    };
  }

  String get legalUpdateFailed {
    return switch (this) {
      _UzbekStrings() =>
        'Roziligingizni saqlab boʻlmadi. Ulanishni tekshirib, qayta urinib koʻring.',
      _RussianStrings() =>
        'Не удалось сохранить согласие. Проверьте соединение и попробуйте ещё раз.',
      _ =>
        'Could not save your acceptance. Check your connection and try again.',
    };
  }

  String get legalUpdateChanged {
    return switch (this) {
      _UzbekStrings() =>
        'Hujjatlar yana oʻzgardi. Joriy versiyalarni koʻrib chiqing va qaytadan qabul qiling.',
      _RussianStrings() =>
        'Документы снова изменились. Ознакомьтесь с актуальными версиями и примите их ещё раз.',
      _ =>
        'The documents changed again. Review the current versions and accept again.',
    };
  }

  String get contactRevealLimit {
    return switch (this) {
      _UzbekStrings() =>
        'Siz hozircha ruxsat etilgan maksimal miqdordagi kontaktni koʻrdingiz. Keyinroq urinib koʻring.',
      _RussianStrings() => 'Вы открыли максимум контактов. Попробуйте позже.',
      _ =>
        'You have viewed the maximum number of owner contacts for now. Try again later.',
    };
  }

  String get publishAdoptionPost {
    return switch (this) {
      _UzbekStrings() => 'Asrab olish postini joylash',
      _RussianStrings() => 'Опубликовать объявление',
      _ => 'Publish adoption post',
    };
  }

  /// "1 post", "2 posts"; Russian "1 пост / 2 поста / 5 постов"; Uzbek uses
  /// the singular after a number ("5 ta post").
  String postCount(int count) => switch (this) {
        _UzbekStrings() => '$count ta post',
        _RussianStrings() =>
          '$count ${_russianPlural(count, 'пост', 'поста', 'постов')}',
        _ => '$count ${count == 1 ? 'post' : 'posts'}',
      };

  /// The word under a post counter: "post" / "posts"; Russian "пост / поста / постов" (QA P11).
  /// Uzbek uses the singular after a number ("3 post").
  String postCountLabel(int count) => switch (this) {
        _UzbekStrings() => 'post',
        _RussianStrings() => _russianPlural(count, 'пост', 'поста', 'постов'),
        _ => count == 1 ? 'post' : 'posts',
      };

  /// The word under the profile's likes counter: "like" / "likes"; Russian
  /// "лайк / лайка / лайков"; Uzbek "layk". Screen readers hear [likesReceived].
  String likeCountLabel(int count) => switch (this) {
        _UzbekStrings() => 'layk',
        _RussianStrings() => _russianPlural(count, 'лайк', 'лайка', 'лайков'),
        _ => count == 1 ? 'like' : 'likes',
      };

  /// The word under the profile's comments counter: "comment" / "comments";
  /// Russian "комментарий / комментария / комментариев"; Uzbek "izoh".
  String commentCountLabel(int count) => switch (this) {
        _UzbekStrings() => 'izoh',
        _RussianStrings() => _russianPlural(
            count, 'комментарий', 'комментария', 'комментариев'),
        _ => count == 1 ? 'comment' : 'comments',
      };

  /// "1 like", "2 likes"; Russian "1 лайк / 2 лайка / 5 лайков"; Uzbek
  /// "5 ta layk".
  String likeCount(int count) => switch (this) {
        _UzbekStrings() => '$count ta layk',
        _RussianStrings() =>
          '$count ${_russianPlural(count, 'лайк', 'лайка', 'лайков')}',
        _ => '$count ${count == 1 ? 'like' : 'likes'}',
      };

  /// Marks the signed-in user's own row in the leaderboard.
  String get leaderboardYou => switch (this) {
        _UzbekStrings() => 'siz',
        _RussianStrings() => 'вы',
        _ => 'you',
      };

  /// Russian noun form for [count]: one (1, 21, 101), few (2-4, 22-24) or
  /// many (0, 5-20, 25, 111-114).
  static String _russianPlural(int count, String one, String few, String many) {
    final n = count.abs();
    final lastTwo = n % 100;
    final last = n % 10;
    if (last == 1 && lastTwo != 11) return one;
    if (last >= 2 && last <= 4 && (lastTwo < 12 || lastTwo > 14)) return few;
    return many;
  }

  String get adoption {
    return switch (this) {
      _UzbekStrings() => 'Asrab olish',
      _RussianStrings() => 'Пристройство',
      _ => 'Adoption',
    };
  }

  String get addComment {
    return switch (this) {
      _UzbekStrings() => 'Izoh qoʻshish',
      _RussianStrings() => 'Добавить комментарий',
      _ => 'Add a comment',
    };
  }

  String get postComment {
    return switch (this) {
      _UzbekStrings() => 'Izohni joylash',
      _RussianStrings() => 'Опубликовать комментарий',
      _ => 'Post comment',
    };
  }

  String get reply {
    return switch (this) {
      _UzbekStrings() => 'Javob berish',
      _RussianStrings() => 'Ответить',
      _ => 'Reply',
    };
  }

  String get replyingTo {
    return switch (this) {
      _UzbekStrings() => 'Javob:',
      _RussianStrings() => 'Ответ пользователю:',
      _ => 'Replying to',
    };
  }

  String get cancelReply {
    return switch (this) {
      _UzbekStrings() => 'Javobni bekor qilish',
      _RussianStrings() => 'Отменить ответ',
      _ => 'Cancel reply',
    };
  }

  String get readMore {
    return switch (this) {
      _UzbekStrings() => 'Batafsil',
      _RussianStrings() => 'Читать далее',
      _ => 'Read more',
    };
  }

  String get showLess {
    return switch (this) {
      _UzbekStrings() => 'Kamroq koʻrsatish',
      _RussianStrings() => 'Свернуть',
      _ => 'Show less',
    };
  }

  String get hide {
    return switch (this) {
      _UzbekStrings() => 'Yashirish',
      _RussianStrings() => 'Скрыть',
      _ => 'Hide',
    };
  }

  String get noPublicPostFoundForCat {
    return switch (this) {
      _UzbekStrings() => 'Bu mushuk uchun ochiq post topilmadi.',
      _RussianStrings() => 'Публичный пост для этой кошки не найден.',
      _ => 'No public post found for this cat.',
    };
  }

  String couldNotOpenPost(Object error) {
    return switch (this) {
      _UzbekStrings() => 'Postni ochib boʻlmadi: $error',
      _RussianStrings() => 'Не удалось открыть пост. Попробуйте ещё раз.',
      _ => 'Could not open post: $error',
    };
  }

  String get observation {
    return switch (this) {
      _UzbekStrings() => 'Mushuk posti',
      _RussianStrings() => 'Пост о кошке',
      _ => 'Cat post',
    };
  }

  String get report {
    return switch (this) {
      _UzbekStrings() => 'Shikoyat qilish',
      _RussianStrings() => 'Пожаловаться',
      _ => 'Report',
    };
  }

  String get reportTargetUnavailable {
    return switch (this) {
      _UzbekStrings() => 'Shikoyat qilish uchun kontentni tanlang.',
      _RussianStrings() => 'Выберите контент для жалобы.',
      _ => 'Choose content to report.',
    };
  }

  String get reportTargetSummary {
    return switch (this) {
      _UzbekStrings() => 'Tanlangan kontent haqida shikoyat qilyapsiz.',
      _RussianStrings() => 'Вы жалуетесь на выбранный контент.',
      _ => 'You are reporting the selected content.',
    };
  }

  String get couldNotSubmitReport {
    return switch (this) {
      _UzbekStrings() => 'Shikoyatni yuborib boʻlmadi. Qayta urinib koʻring.',
      _RussianStrings() => 'Не удалось отправить жалобу. Повторите попытку.',
      _ => 'Could not submit the report. Please try again.',
    };
  }

  String get couldNotLoadProfile {
    return switch (this) {
      _UzbekStrings() => 'Profilni yuklab boʻlmadi. Qayta urinib koʻring.',
      _RussianStrings() => 'Не удалось загрузить профиль. Повторите попытку.',
      _ => 'Could not load your profile. Please try again.',
    };
  }

  String get locationOutsideMap {
    return switch (this) {
      _UzbekStrings() =>
        'Joylashuvingiz Toshkent xaritasi hududidan tashqarida.',
      _RussianStrings() =>
        'Вы за пределами карты: пока она охватывает только Ташкент.',
      _ => 'Your location is outside the Tashkent map area.',
    };
  }

  String get changeProfilePicture {
    return switch (this) {
      _UzbekStrings() => 'Profil rasmini oʻzgartirish',
      _RussianStrings() => 'Изменить фото профиля',
      _ => 'Change profile picture',
    };
  }

  String get profilePhoto => switch (this) {
        _UzbekStrings() => 'Profil rasmi',
        _RussianStrings() => 'Фото профиля',
        _ => 'Profile photo',
      };

  String get changePhoto => switch (this) {
        _UzbekStrings() => 'Rasmni oʻzgartirish',
        _RussianStrings() => 'Изменить фото',
        _ => 'Change photo',
      };

  String get openPhoto => switch (this) {
        _UzbekStrings() => 'Rasmni ochish',
        _RussianStrings() => 'Открыть фото',
        _ => 'Open photo',
      };

  String get deletePhoto => switch (this) {
        _UzbekStrings() => 'Rasmni oʻchirish',
        _RussianStrings() => 'Удалить фото',
        _ => 'Remove photo',
      };

  String get deletePhotoTitle => switch (this) {
        _UzbekStrings() => 'Profil rasmi oʻchirilsinmi?',
        _RussianStrings() => 'Удалить фото профиля?',
        _ => 'Remove profile photo?',
      };

  String get deletePhotoMessage => switch (this) {
        _UzbekStrings() => 'Profilingizda ismingiz bosh harflari koʻrinadi.',
        _RussianStrings() => 'Вместо фото будут видны ваши инициалы.',
        _ => 'Your initials will show instead.',
      };

  String get photoUpdated => switch (this) {
        _UzbekStrings() => 'Rasm yangilandi.',
        _RussianStrings() => 'Фото обновлено.',
        _ => 'Photo updated.',
      };

  String get photoRemoved => switch (this) {
        _UzbekStrings() => 'Rasm oʻchirildi.',
        _RussianStrings() => 'Фото удалено.',
        _ => 'Photo removed.',
      };

  String get couldNotRemovePhoto => switch (this) {
        _UzbekStrings() => 'Rasmni oʻchirib boʻlmadi. Qayta urinib koʻring.',
        _RussianStrings() => 'Не удалось удалить фото. Попробуйте ещё раз.',
        _ => 'Could not remove the photo. Try again.',
      };

  String get cropDone => switch (this) {
        _UzbekStrings() => 'Tayyor',
        _RussianStrings() => 'Готово',
        _ => 'Done',
      };

  String get cropRotate => switch (this) {
        _UzbekStrings() => 'Burish',
        _RussianStrings() => 'Повернуть',
        _ => 'Rotate',
      };

  String get cropZoom => switch (this) {
        _UzbekStrings() => 'Kattalashtirish',
        _RussianStrings() => 'Масштаб',
        _ => 'Zoom',
      };

  String get cropReset => switch (this) {
        _UzbekStrings() => 'Asl holiga',
        _RussianStrings() => 'Сбросить',
        _ => 'Reset',
      };

  String get cropHint => switch (this) {
        _UzbekStrings() =>
          'Suring, kattalashtiring yoki ikki barmoq bilan buring',
        _RussianStrings() => 'Двигайте, приближайте, вращайте двумя пальцами',
        _ => 'Drag, zoom, or rotate with two fingers',
      };

  String get personalInformation => switch (this) {
        _UzbekStrings() => 'Shaxsiy maʼlumotlar',
        _RussianStrings() => 'Личные данные',
        _ => 'Personal information',
      };

  String get invalidUzbekPhone => switch (this) {
        _UzbekStrings() => 'Oʻzbekiston telefon formati: +998 XX XXX XXXX.',
        _RussianStrings() => 'Введите номер в формате +998 XX XXX XX XX.',
        _ => 'Use Uzbekistan phone format: +998 XX XXX XXXX.',
      };

  String get useCamera {
    return switch (this) {
      _UzbekStrings() => 'Kameradan foydalanish',
      _RussianStrings() => 'Использовать камеру',
      _ => 'Use camera',
    };
  }

  String get telegramUsername {
    return switch (this) {
      _UzbekStrings() => 'Telegram foydalanuvchi nomi',
      _RussianStrings() => 'Ник в Telegram',
      _ => 'Telegram username',
    };
  }

  String get bio {
    return switch (this) {
      _UzbekStrings() => 'Bio',
      _RussianStrings() => 'О себе',
      _ => 'Bio',
    };
  }

  String get uzbekPhoneFormatHelp {
    return switch (this) {
      _UzbekStrings() => 'Oʻzbekiston formati: +998 xx xxx xx xx',
      _RussianStrings() => 'Например: +998 90 123 45 67',
      _ => 'Uzbekistan format: +998 xx xxx xx xx',
    };
  }

  String get telegramValidation {
    return switch (this) {
      _UzbekStrings() =>
        '5-32 ta harf, raqam yoki pastki chiziqdan foydalaning.',
      _RussianStrings() =>
        'От 5 до 32 символов: латинские буквы, цифры и символы подчёркивания.',
      _ => 'Use 5-32 letters, numbers, or underscores.',
    };
  }

  String get profileNotFound {
    return switch (this) {
      _UzbekStrings() => 'Profil topilmadi.',
      _RussianStrings() => 'Профиль не найден.',
      _ => 'Profile not found.',
    };
  }

  String get blockUser {
    return switch (this) {
      _UzbekStrings() => 'Foydalanuvchini bloklash',
      _RussianStrings() => 'Заблокировать пользователя',
      _ => 'Block user',
    };
  }

  String get userBlocked {
    return switch (this) {
      _UzbekStrings() => 'Foydalanuvchi bloklandi.',
      _RussianStrings() => 'Пользователь заблокирован.',
      _ => 'User blocked.',
    };
  }

  String get blockUserTitle {
    return switch (this) {
      _UzbekStrings() => 'Foydalanuvchi bloklansinmi?',
      _RussianStrings() => 'Заблокировать пользователя?',
      _ => 'Block user?',
    };
  }

  String get blockUserMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Siz bu foydalanuvchining eʼlonlari va izohlarini koʻrmaysiz, u ham sizniki bilan muloqot qila olmaydi va sizga bildirishnoma yubora olmaydi. Blokdan chiqarish: Sozlamalar > Bloklangan foydalanuvchilar.',
      _RussianStrings() =>
        'Вы не будете видеть публикации и комментарии этого пользователя, а он не сможет взаимодействовать с вашим контентом и отправлять вам уведомления. Разблокировать можно в «Настройки» → «Заблокированные пользователи».',
      _ =>
        'You will no longer see this user\'s posts or comments, and they cannot interact with your content or send you notifications. You can unblock them in Settings > Blocked users.',
    };
  }

  String get unblockUser {
    return switch (this) {
      _UzbekStrings() => 'Blokdan chiqarish',
      _RussianStrings() => 'Разблокировать',
      _ => 'Unblock',
    };
  }

  /// On the profile of a user the viewer blocked, above the Unblock button (E2E-12).
  String get blockedProfileNotice {
    return switch (this) {
      _UzbekStrings() =>
        'Siz bu foydalanuvchini blokladingiz. Uning eʼlonlari va izohlari sizga koʻrsatilmaydi.',
      _RussianStrings() =>
        'Вы заблокировали этого пользователя. Его публикации и комментарии от вас скрыты.',
      _ =>
        'You blocked this user. Their posts and comments are hidden from you.',
    };
  }

  String get userUnblocked {
    return switch (this) {
      _UzbekStrings() => 'Foydalanuvchi blokdan chiqarildi.',
      _RussianStrings() => 'Пользователь разблокирован.',
      _ => 'User unblocked.',
    };
  }

  String get sessionUnavailableTitle {
    return switch (this) {
      _UzbekStrings() => 'Serverga ulanib boʻlmadi',
      _RussianStrings() => 'Не удаётся связаться с сервером',
      _ => 'Can’t reach the server',
    };
  }

  String get sessionUnavailableMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Siz hisobingizdan chiqmadingiz. Aloqa tiklanishi bilan avtomatik qayta urinamiz.',
      _RussianStrings() =>
        'Вы по-прежнему вошли в аккаунт. Как только связь восстановится, мы проверим сессию автоматически.',
      _ =>
        'You are still signed in. We will check again automatically when the connection is back.',
    };
  }

  String get sessionReconnecting {
    return switch (this) {
      _UzbekStrings() => 'Ulanmoqda...',
      _RussianStrings() => 'Подключаемся...',
      _ => 'Reconnecting...',
    };
  }

  String get blockedUsers {
    return switch (this) {
      _UzbekStrings() => 'Bloklangan foydalanuvchilar',
      _RussianStrings() => 'Заблокированные пользователи',
      _ => 'Blocked users',
    };
  }

  String get blockedUsersEmpty {
    return switch (this) {
      _UzbekStrings() => 'Siz hech kimni bloklamagansiz.',
      _RussianStrings() => 'Вы никого не блокировали.',
      _ => 'You have not blocked anyone.',
    };
  }

  String get couldNotUpdateBlock {
    return switch (this) {
      _UzbekStrings() => 'Blokni oʻzgartirib boʻlmadi. Qayta urinib koʻring.',
      _RussianStrings() =>
        'Не удалось изменить блокировку. Попробуйте ещё раз.',
      _ => 'Could not update the block. Please try again.',
    };
  }

  String get block {
    return switch (this) {
      _UzbekStrings() => 'Bloklash',
      _RussianStrings() => 'Заблокировать',
      _ => 'Block',
    };
  }

  String get confirmingEmail {
    return switch (this) {
      _UzbekStrings() => 'Email tasdiqlanmoqda...',
      _RussianStrings() => 'Подтверждаем почту…',
      _ => 'Confirming your email...',
    };
  }

  String get emailVerifiedSignInNow {
    return switch (this) {
      _UzbekStrings() => 'Email tasdiqlandi. Endi kirishingiz mumkin.',
      _RussianStrings() => 'Почта подтверждена. Теперь можно войти.',
      _ => 'Email verified. You can sign in now.',
    };
  }

  String get couldNotVerifyEmailLink {
    return switch (this) {
      _UzbekStrings() => 'Bu email havolasini tasdiqlab boʻlmadi.',
      _RussianStrings() =>
        'Ссылка не сработала. Возможно, она устарела — запросите новое письмо.',
      _ => 'Could not verify this email link.',
    };
  }

  String get googleSignInNoIdToken {
    return switch (this) {
      _UzbekStrings() => 'Google kirishi ID token qaytarmadi.',
      _RussianStrings() => 'Не удалось войти через Google. Попробуйте ещё раз.',
      _ => 'Google sign-in did not return an ID token.',
    };
  }

  String get googleSignInFailed {
    return switch (this) {
      _UzbekStrings() => 'Google orqali kirish amalga oshmadi.',
      _RussianStrings() => 'Не удалось войти через Google.',
      _ => 'Google sign-in failed.',
    };
  }

  String get googleSignInNotConfigured {
    return switch (this) {
      _UzbekStrings() => 'Bu build uchun Google orqali kirish sozlanmagan.',
      _RussianStrings() => 'Вход через Google в этой версии недоступен.',
      _ => 'Google sign-in is not configured for this build.',
    };
  }

  String get googleSignInUnavailable {
    return switch (this) {
      _UzbekStrings() => 'Google orqali kirish hozir mavjud emas.',
      _RussianStrings() => 'Вход через Google сейчас недоступен.',
      _ => 'Google sign-in is unavailable.',
    };
  }

  String get landOfCats {
    return switch (this) {
      _UzbekStrings() => 'Mushuklar yurti',
      _RussianStrings() => 'Страна кошек',
      _ => 'The land of cats',
    };
  }

  String get everythingCatsMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Mushuklar haqida postlar ulashing, yordamga muhtoj mushuklarni koʻrsating, yoʻqolgan jonivorlarni qidiring va mushuklarga yangi uy toping.',
      _RussianStrings() =>
        'Делитесь постами о кошках, помогайте кошкам в беде, ищите потерянных питомцев и находите кошкам новый дом.',
      _ =>
        'Share sightings, create Needs help posts, search for lost pets, rehome cats, and discover useful places nearby.',
    };
  }

  String get urgentAlerts {
    return switch (this) {
      _UzbekStrings() => 'Shoshilinch eʼlonlar',
      _RussianStrings() => 'Срочные объявления',
      _ => 'Urgent alerts',
    };
  }

  String get newHomes {
    return switch (this) {
      _UzbekStrings() => 'Yangi uylar',
      _RussianStrings() => 'Новые дома',
      _ => 'New homes',
    };
  }

  String get usefulPlaces {
    return switch (this) {
      _UzbekStrings() => 'Foydali joylar',
      _RussianStrings() => 'Полезные места',
      _ => 'Useful places',
    };
  }

  String get vetsShopsShelters {
    return switch (this) {
      _UzbekStrings() => 'Veterinarlar, doʻkonlar, shelterlar',
      _RussianStrings() => 'Ветклиники, магазины, приюты',
      _ => 'Vets, shops, shelters',
    };
  }

  String get useYourLocation {
    return switch (this) {
      _UzbekStrings() => 'Joylashuvingizdan foydalanish',
      _RussianStrings() => 'Использовать ваше местоположение',
      _ => 'Use your location',
    };
  }

  String get feedStatus {
    return switch (this) {
      _UzbekStrings() => 'Lenta',
      _RussianStrings() => 'Лента',
      _ => 'Feed',
    };
  }

  String get moderationReports {
    return switch (this) {
      _UzbekStrings() => 'Moderatsiya shikoyatlari',
      _RussianStrings() => 'Жалобы модерации',
      _ => 'Moderation reports',
    };
  }

  String get noOpenReports {
    return switch (this) {
      _UzbekStrings() => 'Ochiq shikoyatlar yoʻq.',
      _RussianStrings() => 'Открытых жалоб нет.',
      _ => 'No open reports.',
    };
  }

  String get noReasonProvided {
    return switch (this) {
      _UzbekStrings() => 'Sabab kiritilmagan.',
      _RussianStrings() => 'Причина не указана.',
      _ => 'No reason provided.',
    };
  }

  String get reportDetail {
    return switch (this) {
      _UzbekStrings() => 'Shikoyat tafsiloti',
      _RussianStrings() => 'Детали жалобы',
      _ => 'Report detail',
    };
  }

  String get reportUnavailable {
    return switch (this) {
      _UzbekStrings() => 'Bu shikoyat endi mavjud emas.',
      _RussianStrings() => 'Эта жалоба больше недоступна.',
      _ => 'This report is no longer available.',
    };
  }

  String get couldNotLoadReports {
    return switch (this) {
      _UzbekStrings() => 'Shikoyatlarni yuklab boʻlmadi.',
      _RussianStrings() => 'Не удалось загрузить жалобы.',
      _ => 'Could not load reports.',
    };
  }

  String get backToReports {
    return switch (this) {
      _UzbekStrings() => 'Shikoyatlarga qaytish',
      _RussianStrings() => 'К жалобам',
      _ => 'Back to reports',
    };
  }

  String targetId(String id) {
    return switch (this) {
      _UzbekStrings() => 'Nishon ID: $id',
      _RussianStrings() => 'ID объекта: $id',
      _ => 'Target ID: $id',
    };
  }

  String get reportStatus {
    return switch (this) {
      _UzbekStrings() => 'Shikoyat holati',
      _RussianStrings() => 'Статус жалобы',
      _ => 'Report status',
    };
  }

  String get note {
    return switch (this) {
      _UzbekStrings() => 'Eslatma',
      _RussianStrings() => 'Заметка',
      _ => 'Note',
    };
  }

  String get saveModerationDecision {
    return switch (this) {
      _UzbekStrings() => 'Moderatsiya qarorini saqlash',
      _RussianStrings() => 'Сохранить решение модерации',
      _ => 'Save moderation decision',
    };
  }

  // --- Moderation workflow (AUTH-208/210/213/214/215/216) ---------------------

  String get reportFilterOpen => switch (this) {
        _UzbekStrings() => 'Ochiq',
        _RussianStrings() => 'Открытые',
        _ => 'Open',
      };

  String get reportFilterResolved => switch (this) {
        _UzbekStrings() => 'Hal qilingan',
        _RussianStrings() => 'Решённые',
        _ => 'Resolved',
      };

  String get reportFilterDismissed => switch (this) {
        _UzbekStrings() => 'Rad etilgan',
        _RussianStrings() => 'Отклонённые',
        _ => 'Dismissed',
      };

  String get noResolvedReports => switch (this) {
        _UzbekStrings() => 'Hal qilingan shikoyatlar yoʻq.',
        _RussianStrings() => 'Решённых жалоб нет.',
        _ => 'No resolved reports.',
      };

  String get noDismissedReports => switch (this) {
        _UzbekStrings() => 'Rad etilgan shikoyatlar yoʻq.',
        _RussianStrings() => 'Отклонённых жалоб нет.',
        _ => 'No dismissed reports.',
      };

  String get reportStatusOpen => switch (this) {
        _UzbekStrings() => 'Ochiq',
        _RussianStrings() => 'Открыта',
        _ => 'Open',
      };

  String get reportStatusResolved => switch (this) {
        _UzbekStrings() => 'Hal qilingan',
        _RussianStrings() => 'Решена',
        _ => 'Resolved',
      };

  String get reportStatusDismissed => switch (this) {
        _UzbekStrings() => 'Rad etilgan',
        _RussianStrings() => 'Отклонена',
        _ => 'Dismissed',
      };

  String get reportStatusUnknown => switch (this) {
        _UzbekStrings() => 'Nomaʼlum holat',
        _RussianStrings() => 'Неизвестный статус',
        _ => 'Unknown status',
      };

  String get reportTargetPost => switch (this) {
        _UzbekStrings() => 'Post',
        _RussianStrings() => 'Пост',
        _ => 'Post',
      };

  String get reportTargetComment => switch (this) {
        _UzbekStrings() => 'Izoh',
        _RussianStrings() => 'Комментарий',
        _ => 'Comment',
      };

  String get reportTargetUser => switch (this) {
        _UzbekStrings() => 'Foydalanuvchi profili',
        _RussianStrings() => 'Профиль пользователя',
        _ => 'User profile',
      };

  String get reportTargetCat => switch (this) {
        _UzbekStrings() => 'Mushuk',
        _RussianStrings() => 'Кошка',
        _ => 'Cat',
      };

  String get reportTargetLostPet => switch (this) {
        _UzbekStrings() => 'Yoʻqolgan hayvon eʼloni',
        _RussianStrings() => 'Объявление о пропаже',
        _ => 'Lost pet post',
      };

  String get reportTargetAdoptionPost => switch (this) {
        _UzbekStrings() => 'Asrab olish eʼloni',
        _RussianStrings() => 'Объявление о пристройстве',
        _ => 'Rehoming post',
      };

  String get reportTargetForumTopic => switch (this) {
        _UzbekStrings() => 'Forum mavzusi',
        _RussianStrings() => 'Тема на форуме',
        _ => 'Forum topic',
      };

  /// Bottom-navigation label of the Forum tab (ADR-0026).
  String get forum => switch (this) {
        _UzbekStrings() => 'Forum',
        _RussianStrings() => 'Форум',
        _ => 'Forum',
      };

  String get reportTargetOther => switch (this) {
        _UzbekStrings() => 'Boshqa kontent',
        _RussianStrings() => 'Другой контент',
        _ => 'Other content',
      };

  String get targetStateVisible => switch (this) {
        _UzbekStrings() => 'Koʻrinadi',
        _RussianStrings() => 'Виден',
        _ => 'Visible',
      };

  String get targetStatePrivate => switch (this) {
        _UzbekStrings() => 'Yopiq',
        _RussianStrings() => 'Скрыт владельцем',
        _ => 'Private',
      };

  String get targetStateDeleted => switch (this) {
        _UzbekStrings() => 'Oʻchirilgan',
        _RussianStrings() => 'Удалён',
        _ => 'Deleted',
      };

  String get targetStateSuspended => switch (this) {
        _UzbekStrings() => 'Bloklangan',
        _RussianStrings() => 'Заблокирован',
        _ => 'Suspended',
      };

  String get targetStateUnavailable => switch (this) {
        _UzbekStrings() => 'Mavjud emas',
        _RussianStrings() => 'Недоступен',
        _ => 'Unavailable',
      };

  String targetDeletedExplanation(String time) => switch (this) {
        _UzbekStrings() =>
          '$time da oʻchirilgan. Foydalanuvchilar uni endi koʻrmaydi.',
        _RussianStrings() => 'Удалено $time. Пользователи больше его не видят.',
        _ => 'Deleted $time. It is no longer visible to users.',
      };

  String get targetDeletedNoTime => switch (this) {
        _UzbekStrings() =>
          'Kontent oʻchirilgan. Foydalanuvchilar uni endi koʻrmaydi.',
        _RussianStrings() =>
          'Контент удалён. Пользователи больше его не видят.',
        _ => 'This content was deleted. It is no longer visible to users.',
      };

  String get targetUnavailableExplanation => switch (this) {
        _UzbekStrings() => 'Shikoyat qilingan kontent endi mavjud emas.',
        _RussianStrings() => 'Контента, на который пожаловались, больше нет.',
        _ => 'The reported content no longer exists.',
      };

  String get targetSuspendedExplanation => switch (this) {
        _UzbekStrings() => 'Bu akkaunt bloklangan.',
        _RussianStrings() => 'Этот аккаунт заблокирован.',
        _ => 'This account is suspended.',
      };

  String get targetPrivateExplanation => switch (this) {
        _UzbekStrings() => 'Faqat egasi va moderatorlar koʻradi.',
        _RussianStrings() => 'Видят только владелец и модераторы.',
        _ => 'Only its owner and moderators can see it.',
      };

  String get reportedByLabel => switch (this) {
        _UzbekStrings() => 'Shikoyatchi',
        _RussianStrings() => 'Автор жалобы',
        _ => 'Reported by',
      };

  String get deletedAccount => switch (this) {
        _UzbekStrings() => 'Oʻchirilgan akkaunt',
        _RussianStrings() => 'Удалённый аккаунт',
        _ => 'Deleted account',
      };

  String get submittedLabel => switch (this) {
        _UzbekStrings() => 'Yuborilgan',
        _RussianStrings() => 'Отправлена',
        _ => 'Submitted',
      };

  String get reasonLabel => switch (this) {
        _UzbekStrings() => 'Sabab',
        _RussianStrings() => 'Причина',
        _ => 'Reason',
      };

  String get reportedContentLabel => switch (this) {
        _UzbekStrings() => 'Shikoyat qilingan kontent',
        _RussianStrings() => 'На что пожаловались',
        _ => 'Reported content',
      };

  String get contentStateLabel => switch (this) {
        _UzbekStrings() => 'Kontent holati',
        _RussianStrings() => 'Состояние контента',
        _ => 'Content state',
      };

  String get contentTypeLabel => switch (this) {
        _UzbekStrings() => 'Turi',
        _RussianStrings() => 'Тип',
        _ => 'Type',
      };

  String get handledByLabel => switch (this) {
        _UzbekStrings() => 'Koʻrib chiqqan',
        _RussianStrings() => 'Обработал',
        _ => 'Handled by',
      };

  String get handledAtLabel => switch (this) {
        _UzbekStrings() => 'Koʻrib chiqilgan vaqt',
        _RussianStrings() => 'Время обработки',
        _ => 'Handled',
      };

  String reportedByLine(String name, String time) => switch (this) {
        _UzbekStrings() => '$name · $time',
        _RussianStrings() => '$name · $time',
        _ => '$name · $time',
      };

  String handledByLine(String name, String time) => switch (this) {
        _UzbekStrings() => 'Koʻrib chiqdi: $name · $time',
        _RussianStrings() => 'Обработал: $name · $time',
        _ => 'Handled by $name · $time',
      };

  String get decisionTitle => switch (this) {
        _UzbekStrings() => 'Qaror',
        _RussianStrings() => 'Решение',
        _ => 'Decision',
      };

  String get decisionDismiss => switch (this) {
        _UzbekStrings() => 'Shikoyatni rad etish',
        _RussianStrings() => 'Отклонить жалобу',
        _ => 'Dismiss report',
      };

  String get decisionDismissHint => switch (this) {
        _UzbekStrings() => 'Qoidabuzarlik yoʻq. Kontent oʻzgarishsiz qoladi.',
        _RussianStrings() => 'Нарушения нет. Контент остаётся без изменений.',
        _ => 'No rule was broken. The content stays as it is.',
      };

  String get decisionResolveKeep => switch (this) {
        _UzbekStrings() => 'Oʻchirmasdan hal qilish',
        _RussianStrings() => 'Решить без удаления',
        _ => 'Resolve, keep content',
      };

  String get decisionResolveKeepHint => switch (this) {
        _UzbekStrings() =>
          'Hech narsani oʻchirmasdan shikoyatni koʻrib chiqilgan deb belgilash.',
        _RussianStrings() =>
          'Отметить жалобу как обработанную, ничего не удаляя.',
        _ => 'Mark the report as handled without removing anything.',
      };

  String get decisionRemove => switch (this) {
        _UzbekStrings() => 'Hal qilish va oʻchirish',
        _RussianStrings() => 'Решить и удалить',
        _ => 'Resolve and remove',
      };

  String get decisionRemovePublicationHint => switch (this) {
        _UzbekStrings() =>
          'Eʼlon hammadan yashiriladi, egasiga bildirishnoma yuboriladi.',
        _RussianStrings() =>
          'Публикация будет скрыта от всех, владелец получит уведомление.',
        _ => 'Removes the publication from public view and notifies its owner.',
      };

  String get decisionRemoveCommentHint => switch (this) {
        _UzbekStrings() => 'Izoh muhokamadan oʻchiriladi.',
        _RussianStrings() => 'Комментарий будет удалён из обсуждения.',
        _ => 'Removes the comment from the discussion.',
      };

  String get decisionSuspend => switch (this) {
        _UzbekStrings() => 'Hal qilish va akkauntni bloklash',
        _RussianStrings() => 'Решить и заблокировать аккаунт',
        _ => 'Resolve and suspend account',
      };

  String get decisionSuspendHint => switch (this) {
        _UzbekStrings() => 'Akkauntdan endi foydalanib boʻlmaydi.',
        _RussianStrings() => 'Аккаунтом больше нельзя будет пользоваться.',
        _ => 'The account can no longer be used.',
      };

  String get removalUnavailableHint => switch (this) {
        _UzbekStrings() =>
          'Kontent allaqachon mavjud emas, uni qayta oʻchirib boʻlmaydi. Shikoyatni hal qiling yoki rad eting.',
        _RussianStrings() =>
          'Контент уже недоступен, удалить его повторно нельзя. Решите или отклоните жалобу.',
        _ =>
          'The content is already gone, so it cannot be removed again. Resolve or dismiss the report.',
      };

  /// [targetType] is the report's target type code, [type] its label: Russian names the
  /// content in the right case and gender («Удалить тему?»), not «Удалить: Тема на форуме?».
  String confirmRemovalTitle(String targetType, String type) => switch (this) {
        _UzbekStrings() => '$type oʻchirilsinmi?',
        _RussianStrings() => 'Удалить ${_ruRemovalNoun(targetType).$2}?',
        _ => 'Remove this ${type.toLowerCase()}?',
      };

  /// [title] is the reported text or name; without it the content is named by its type.
  String confirmRemovalBody(String targetType, String type, String? title) {
    final subject = title == null || title.isEmpty ? type : title;
    switch (this) {
      case _UzbekStrings():
        return '«$subject» oddiy koʻrinishdan olib tashlanadi va shikoyat hal qilingan deb belgilanadi.';
      case _RussianStrings():
        final (noun, _, hidden) = _ruRemovalNoun(targetType);
        final named = title == null || title.isEmpty ? noun : '$noun «$title»';
        return '$named будет $hidden из обычного просмотра, а жалоба будет отмечена как решённая.';
      default:
        return '“$subject” will be removed from normal visibility, and the report will be marked resolved.';
    }
  }

  /// Russian (nominative, accusative, "hidden" in the matching gender) for removable content.
  static (String, String, String) _ruRemovalNoun(String targetType) =>
      switch (targetType) {
        'post' => ('Пост', 'пост', 'скрыт'),
        'comment' => ('Комментарий', 'комментарий', 'скрыт'),
        'lost_pet' => (
            'Объявление о пропаже',
            'объявление о пропаже',
            'скрыто'
          ),
        'adoption_post' => (
            'Объявление о пристройстве',
            'объявление о пристройстве',
            'скрыто'
          ),
        'forum_topic' => ('Тема', 'тему', 'скрыта'),
        _ => ('Публикация', 'публикацию', 'скрыта'),
      };

  String get liftSuspension => switch (this) {
        _UzbekStrings() => 'Blokdan chiqarish',
        _RussianStrings() => 'Снять блокировку',
        _ => 'Lift suspension',
      };

  String get confirmLiftSuspensionTitle => switch (this) {
        _UzbekStrings() => 'Akkaunt blokdan chiqarilsinmi?',
        _RussianStrings() => 'Снять блокировку с аккаунта?',
        _ => 'Lift this suspension?',
      };

  String confirmLiftSuspensionBody(String name) => switch (this) {
        _UzbekStrings() =>
          '$name yana akkauntdan foydalana oladi, uning postlari, izohlari va kontaktlari yana koʻrinadi.',
        _RussianStrings() =>
          '$name снова сможет пользоваться аккаунтом, а его публикации, комментарии и контакты снова станут видны.',
        _ =>
          '$name will be able to use the account again, and their posts, comments and contacts become visible again.',
      };

  String get suspensionLifted => switch (this) {
        _UzbekStrings() => 'Akkaunt blokdan chiqarildi.',
        _RussianStrings() => 'Блокировка снята.',
        _ => 'Suspension lifted.',
      };

  String get couldNotLiftSuspension => switch (this) {
        _UzbekStrings() => 'Blokdan chiqarib boʻlmadi. Qayta urinib koʻring.',
        _RussianStrings() => 'Не удалось снять блокировку. Попробуйте ещё раз.',
        _ => 'Could not lift the suspension. Try again.',
      };

  String get confirmSuspendTitle => switch (this) {
        _UzbekStrings() => 'Bu akkaunt bloklansinmi?',
        _RussianStrings() => 'Заблокировать этот аккаунт?',
        _ => 'Suspend this account?',
      };

  String confirmSuspendBody(String name) => switch (this) {
        _UzbekStrings() =>
          '$name endi akkauntdan foydalana olmaydi, uning postlari, izohlari va kontaktlari blok olib tashlanmaguncha yashiriladi. Shikoyat hal qilingan deb belgilanadi.',
        _RussianStrings() =>
          '$name больше не сможет пользоваться аккаунтом, а его публикации, комментарии и контакты будут скрыты, пока блокировку не снимут. Жалоба будет отмечена как решённая.',
        _ =>
          '$name will no longer be able to use the account, and their posts, comments and contacts are hidden until the suspension is lifted. The report will be marked resolved.',
      };

  String get confirmRemove => switch (this) {
        _UzbekStrings() => 'Oʻchirish',
        _RussianStrings() => 'Удалить',
        _ => 'Remove',
      };

  String get confirmSuspend => switch (this) {
        _UzbekStrings() => 'Bloklash',
        _RussianStrings() => 'Заблокировать',
        _ => 'Suspend',
      };

  String get moderationDecisionSaved => switch (this) {
        _UzbekStrings() => 'Qaror saqlandi.',
        _RussianStrings() => 'Решение сохранено.',
        _ => 'Decision saved.',
      };

  String get reportAlreadyHandledTitle => switch (this) {
        _UzbekStrings() => 'Allaqachon koʻrib chiqilgan',
        _RussianStrings() => 'Жалоба уже обработана',
        _ => 'Already handled',
      };

  String get reportAlreadyHandledMessage => switch (this) {
        _UzbekStrings() =>
          'Siz koʻrib chiqayotganingizda boshqa moderator bu shikoyatni hal qildi. Joriy qaror quyida koʻrsatilgan.',
        _RussianStrings() =>
          'Другой модератор обработал эту жалобу, пока вы её просматривали. Ниже показано текущее решение.',
        _ =>
          'Another moderator handled this report while you were reviewing it. Its current decision is shown below.',
      };

  String get decisionNetworkError => switch (this) {
        _UzbekStrings() =>
          'Qarorni saqlab boʻlmadi. Internet aloqasini tekshirib, qayta urinib koʻring.',
        _RussianStrings() =>
          'Не удалось сохранить решение. Проверьте подключение и попробуйте снова.',
        _ =>
          'Could not save the decision. Check your connection and try again.',
      };

  String get decisionForbidden => switch (this) {
        _UzbekStrings() => 'Sizda endi moderator huquqi yoʻq.',
        _RussianStrings() => 'У вас больше нет прав модератора.',
        _ => 'You no longer have moderator access.',
      };

  String get decisionInvalid => switch (this) {
        _UzbekStrings() => 'Bu amal ushbu shikoyat uchun mavjud emas.',
        _RussianStrings() => 'Это действие недоступно для этой жалобы.',
        _ => 'This action is not available for this report.',
      };

  String get decisionFailed => switch (this) {
        _UzbekStrings() => 'Qarorni saqlab boʻlmadi. Qayta urinib koʻring.',
        _RussianStrings() => 'Не удалось сохранить решение. Попробуйте снова.',
        _ => 'Could not save the decision. Try again.',
      };

  String get moderatorAccessRequired => switch (this) {
        _UzbekStrings() => 'Moderator huquqi talab qilinadi.',
        _RussianStrings() => 'Требуются права модератора.',
        _ => 'Moderator access is required.',
      };

  String get reportsNetworkError => switch (this) {
        _UzbekStrings() =>
          'Shikoyatlarni yuklab boʻlmadi. Internet aloqasini tekshiring.',
        _RussianStrings() =>
          'Не удалось загрузить жалобы. Проверьте подключение.',
        _ => 'Could not load reports. Check your connection.',
      };

  String get openReportedContent => switch (this) {
        _UzbekStrings() => 'Kontentni ochish',
        _RussianStrings() => 'Открыть контент',
        _ => 'Open content',
      };

  String get viewPostHistory => switch (this) {
        _UzbekStrings() => 'Post tarixini koʻrish',
        _RussianStrings() => 'История изменений',
        _ => 'View post history',
      };

  String get loadMoreReports => switch (this) {
        _UzbekStrings() => 'Yana shikoyatlarni yuklash',
        _RussianStrings() => 'Загрузить ещё жалобы',
        _ => 'Load more reports',
      };

  String get noMoreReports => switch (this) {
        _UzbekStrings() => 'Boshqa shikoyatlar yoʻq.',
        _RussianStrings() => 'Больше жалоб нет.',
        _ => 'No more reports.',
      };

  String get reportClosedNote => switch (this) {
        _UzbekStrings() => 'Shikoyat yopilgan. Qarorni oʻzgartirib boʻlmaydi.',
        _RussianStrings() => 'Жалоба закрыта. Решение изменить нельзя.',
        _ => 'This report is closed. Its decision cannot be changed.',
      };

  String get optionalModeratorNote => switch (this) {
        _UzbekStrings() => 'Izoh (ixtiyoriy)',
        _RussianStrings() => 'Заметка (необязательно)',
        _ => 'Note (optional)',
      };

  String get reportContent {
    return switch (this) {
      _UzbekStrings() => 'Kontentdan shikoyat qilish',
      _RussianStrings() => 'Пожаловаться на контент',
      _ => 'Report content',
    };
  }

  String get post {
    return switch (this) {
      _UzbekStrings() => 'Post',
      _RussianStrings() => 'Пост',
      _ => 'Post',
    };
  }

  String get comment {
    return switch (this) {
      _UzbekStrings() => 'Izoh',
      _RussianStrings() => 'Комментарий',
      _ => 'Comment',
    };
  }

  String get user {
    return switch (this) {
      _UzbekStrings() => 'Foydalanuvchi',
      _RussianStrings() => 'Пользователь',
      _ => 'User',
    };
  }

  String get cat {
    return switch (this) {
      _UzbekStrings() => 'Mushuk',
      _RussianStrings() => 'Кошка',
      _ => 'Cat',
    };
  }

  String get targetType {
    return switch (this) {
      _UzbekStrings() => 'Nishon turi',
      _RussianStrings() => 'Тип объекта',
      _ => 'Target type',
    };
  }

  String get targetIdLabel {
    return switch (this) {
      _UzbekStrings() => 'Nishon ID',
      _RussianStrings() => 'ID объекта',
      _ => 'Target ID',
    };
  }

  String get targetIdRequired {
    return switch (this) {
      _UzbekStrings() => 'Nishon ID kiritilishi kerak.',
      _RussianStrings() => 'Укажите ID объекта.',
      _ => 'Target ID is required.',
    };
  }

  String get reason {
    return switch (this) {
      _UzbekStrings() => 'Sabab',
      _RussianStrings() => 'Причина',
      _ => 'Reason',
    };
  }

  String get reasonRequired {
    return switch (this) {
      _UzbekStrings() => 'Iltimos, sababni kiriting.',
      _RussianStrings() => 'Пожалуйста, укажите причину.',
      _ => 'Please provide a reason.',
    };
  }

  String get childSafetyReportReason {
    return switch (this) {
      _UzbekStrings() => 'Bolalar xavfsizligi / ekspluatatsiya',
      _RussianStrings() => 'Безопасность детей / эксплуатация',
      _ => 'Child safety / exploitation',
    };
  }

  String get inappropriateContentReportReason {
    return switch (this) {
      _UzbekStrings() => 'Nomaqbul kontent',
      _RussianStrings() => 'Неприемлемый контент',
      _ => 'Inappropriate content',
    };
  }

  String get harassmentReportReason {
    return switch (this) {
      _UzbekStrings() => 'Tazyiq yoki haqorat',
      _RussianStrings() => 'Травля или оскорбления',
      _ => 'Harassment or abuse',
    };
  }

  String get spamReportReason {
    return switch (this) {
      _UzbekStrings() => 'Spam',
      _RussianStrings() => 'Спам',
      _ => 'Spam',
    };
  }

  String get otherReportReason {
    return switch (this) {
      _UzbekStrings() => 'Boshqa',
      _RussianStrings() => 'Другое',
      _ => 'Other',
    };
  }

  String get reportDetails {
    return switch (this) {
      _UzbekStrings() => 'Tafsilotlar',
      _RussianStrings() => 'Подробности',
      _ => 'Details',
    };
  }

  String get reportSubmitted {
    return switch (this) {
      _UzbekStrings() => 'Shikoyat yuborildi.',
      _RussianStrings() => 'Жалоба отправлена.',
      _ => 'Report submitted.',
    };
  }

  /// After a report: back to the page it was sent from (UX-08).
  String get reportGoBack {
    return switch (this) {
      _UzbekStrings() => 'Orqaga qaytish',
      _RussianStrings() => 'Вернуться',
      _ => 'Go back',
    };
  }

  String get submitReport {
    return switch (this) {
      _UzbekStrings() => 'Shikoyatni yuborish',
      _RussianStrings() => 'Отправить жалобу',
      _ => 'Submit report',
    };
  }

  String get catNameLabel {
    return switch (this) {
      _UzbekStrings() => 'Mushuk nomi',
      _RussianStrings() => '\u0418\u043c\u044f \u043a\u043e\u0448\u043a\u0438',
      _ => 'Cat name',
    };
  }

  String get catNameOptionalLabel {
    return switch (this) {
      _UzbekStrings() => 'Mushuk nomi (ixtiyoriy)',
      _RussianStrings() => 'Имя кошки (необязательно)',
      _ => 'Cat name (optional)',
    };
  }

  String get descriptionLabel {
    return switch (this) {
      _UzbekStrings() => 'Tavsif',
      _RussianStrings() => '\u041e\u043f\u0438\u0441\u0430\u043d\u0438\u0435',
      _ => 'Description',
    };
  }

  String get phoneNumberRequired {
    return switch (this) {
      _UzbekStrings() => 'Telefon raqami kerak',
      _RussianStrings() => 'Нужен номер телефона',
      _ => 'Phone number required',
    };
  }

  String get phoneNumberRequiredForLostPet {
    return switch (this) {
      _UzbekStrings() =>
        'Yoʻqolgan jonivorni joylashdan oldin toʻgʻri Oʻzbekiston telefon raqamini qoʻshing. Masalan: +998 99 142 1314.',
      _RussianStrings() =>
        'Чтобы с вами могли связаться, добавьте в профиль номер Узбекистана, например +998 90 123 45 67.',
      _ =>
        'Add a valid Uzbekistan phone number before posting a lost pet. Example: +998 99 142 1314.',
    };
  }

  String get photos {
    return switch (this) {
      _UzbekStrings() => 'Rasmlar',
      _RussianStrings() => 'Фото',
      _ => 'Photos',
    };
  }

  String get addPhotos {
    return switch (this) {
      _UzbekStrings() => 'Rasm qoʻshish',
      _RussianStrings() => 'Добавить фото',
      _ => 'Add photos',
    };
  }

  String get petsName {
    return switch (this) {
      _UzbekStrings() => 'Jonivorning ismi',
      _RussianStrings() => 'Имя питомца',
      _ => "Pet's name",
    };
  }

  String get enterPetsName {
    return switch (this) {
      _UzbekStrings() => 'Jonivorning ismini kiriting.',
      _RussianStrings() => 'Введите имя питомца.',
      _ => "Enter the pet's name.",
    };
  }

  String get lastSeen {
    return switch (this) {
      _UzbekStrings() => 'Oxirgi koʻrilgan joy',
      _RussianStrings() => 'Где видели в последний раз',
      _ => 'Last seen',
    };
  }

  String get publishLostPet {
    return switch (this) {
      _UzbekStrings() => 'Yoʻqolgan jonivorni joylash',
      _RussianStrings() => 'Опубликовать объявление',
      _ => 'Publish lost pet',
    };
  }

  String get createLostPetAlert => switch (this) {
        _UzbekStrings() => 'Yoʻqolgan jonivor haqida eʼlon yaratish',
        _RussianStrings() => 'Объявление о пропаже',
        _ => 'Create a lost-pet alert',
      };

  String get createLostPetAlertHelp => switch (this) {
        _UzbekStrings() =>
          'Aniq suratlar qoʻshing va jonivor oxirgi marta qayerda koʻrilganini belgilang — shunda uni tezroq tanib olishadi.',
        _RussianStrings() =>
          'Добавьте чёткие фото и отметьте, где питомца видели в последний раз, — так его быстрее узнают.',
        _ =>
          'Add clear photos and mark where your pet was last seen, so people recognise it faster.',
      };

  String get pointLastSeenLocation {
    return switch (this) {
      _UzbekStrings() => 'Xaritada oxirgi koʻrilgan joyni belgilang.',
      _RussianStrings() =>
        'Укажите на карте, где питомца видели в последний раз.',
      _ => 'Point the last-seen location on the map.',
    };
  }

  /// Above Publish on Lost Pet and Rehoming posts: the profile phone is the
  /// consent, so the form names what signed-in users will see.
  String contactNoticePhone(String phone) => switch (this) {
        _UzbekStrings() =>
          '$phone raqamingizni faqat tizimga kirganlar koʻradi.',
        _RussianStrings() =>
          'Ваш номер $phone увидят только вошедшие пользователи.',
        _ => 'Only signed-in users will see your number $phone.',
      };

  String contactNoticePhoneAndTelegram(String phone) => switch (this) {
        _UzbekStrings() =>
          '$phone raqamingiz va Telegramingizni faqat tizimga kirganlar koʻradi.',
        _RussianStrings() =>
          'Ваш номер $phone и Telegram увидят только вошедшие пользователи.',
        _ => 'Only signed-in users will see your number $phone and Telegram.',
      };

  String get tapMapForLastSeen {
    return switch (this) {
      _UzbekStrings() => 'Jonivor oxirgi koʻrilgan joyni xaritada bosing.',
      _RussianStrings() =>
        'Нажмите на карту, где питомца видели в последний раз.',
      _ => 'Tap the map to point where the pet was last seen.',
    };
  }

  String get lastSeenLocationSelected {
    return switch (this) {
      _UzbekStrings() => 'Oxirgi koʻrilgan joy tanlandi.',
      _RussianStrings() => 'Место отмечено.',
      _ => 'Last-seen location selected.',
    };
  }

  String get contactOwner {
    return switch (this) {
      _UzbekStrings() => 'Egasi bilan bogʻlanish',
      _RussianStrings() => 'Связаться с владельцем',
      _ => 'Contact owner',
    };
  }

  String get didYouFindYourPet => switch (this) {
        _UzbekStrings() => 'Uy hayvoningizni topdingizmi?',
        _RussianStrings() => 'Вы нашли своего питомца?',
        _ => 'Did you find your pet?',
      };

  String get didYourPetFindNewHome => switch (this) {
        _UzbekStrings() => 'Uy hayvoningiz yangi uy topdimi?',
        _RussianStrings() => 'Ваш питомец нашёл новый дом?',
        _ => 'Did your pet find a new home?',
      };

  String get markLostPetFound => switch (this) {
        _UzbekStrings() => 'Topildi deb belgilash',
        _RussianStrings() => 'Питомец нашёлся',
        _ => 'Mark as found',
      };

  String get reopenLostPet => switch (this) {
        _UzbekStrings() => 'Qidiruvni qayta boshlash',
        _RussianStrings() => 'Возобновить поиск',
        _ => 'Reopen search',
      };

  String get markRehomed => switch (this) {
        _UzbekStrings() => 'Yangi uy topdi deb belgilash',
        _RussianStrings() => 'Отметить, что питомец нашёл дом',
        _ => 'Mark as rehomed',
      };

  String get reopenRehoming => switch (this) {
        _UzbekStrings() => 'Uy qidirishni qayta boshlash',
        _RussianStrings() => 'Возобновить поиск дома',
        _ => 'Reopen rehoming post',
      };

  String get lostPetResolutionMessage => switch (this) {
        _UzbekStrings() =>
          'Bu eʼlon lenta va xaritadan olib tashlanadi, ammo havola orqali ochiq qoladi. Uni profilingizda qayta ochishingiz yoki oʻchirishingiz mumkin.',
        _RussianStrings() =>
          'Мы уберём объявление из ленты и с карты, но по ссылке оно откроется. Вернуть или удалить его можно в профиле.',
        _ =>
          'This post will leave Feed and Map but remain accessible by link. You can reopen or delete it from your profile.',
      };

  String get adoptionResolutionMessage => switch (this) {
        _UzbekStrings() =>
          'Bu eʼlon lentadan olib tashlanadi, ammo havola orqali ochiq qoladi. Uni profilingizda qayta ochishingiz yoki oʻchirishingiz mumkin.',
        _RussianStrings() =>
          'Мы уберём объявление из ленты, но по ссылке оно откроется. Вернуть или удалить его можно в профиле.',
        _ =>
          'This post will leave Feed but remain accessible by link. You can reopen or delete it from your profile.',
      };

  String get foundPostPrivateDetails => switch (this) {
        _UzbekStrings() =>
          'Jonivor topilganidan soʻng telefon raqami va oxirgi koʻrilgan joy boshqalarga koʻrsatilmaydi.',
        _RussianStrings() =>
          'После того как питомец найден, номер телефона и точное место последнего обнаружения скрыты от других.',
        _ =>
          'Now that the pet is found, the phone number and last-seen location are hidden from others.',
      };

  String get rehomedPostPrivateDetails => switch (this) {
        _UzbekStrings() =>
          'Jonivor yangi uy topganidan soʻng aloqa maʼlumotlari boshqalarga koʻrsatilmaydi.',
        _RussianStrings() =>
          'Питомец уже дома, поэтому контакты теперь скрыты.',
        _ =>
          'Now that the pet has a new home, contact details are hidden from others.',
      };

  String get myAdoptionPosts => switch (this) {
        _UzbekStrings() => 'Mening asrab olish postlarim',
        _RussianStrings() => 'Мои объявления о пристройстве',
        _ => 'My rehoming posts',
      };

  String get editAdoptionPost => switch (this) {
        _UzbekStrings() => 'Asrab olish postini tahrirlash',
        _RussianStrings() => 'Изменить объявление',
        _ => 'Edit rehoming post',
      };

  String get deleteAdoptionPost => switch (this) {
        _UzbekStrings() => 'Asrab olish postini oʻchirish',
        _RussianStrings() => 'Удалить объявление о пристройстве',
        _ => 'Delete rehoming post',
      };

  String get deleteAdoptionPostMessage => switch (this) {
        _UzbekStrings() => 'Bu asrab olish posti olib tashlanadi.',
        _RussianStrings() => 'Объявление удалится навсегда.',
        _ => 'This rehoming post will be removed.',
      };

  String get activeAdoptionPost => switch (this) {
        _UzbekStrings() => 'Yangi uy qidirmoqda',
        _RussianStrings() => 'Ищет новый дом',
        _ => 'Looking for a home',
      };

  String get rehomedAdoptionPost => switch (this) {
        _UzbekStrings() => 'Yangi uy topdi',
        _RussianStrings() => 'Нашёл новый дом',
        _ => 'Rehomed',
      };

  String get noAdoptionPostsYet => switch (this) {
        _UzbekStrings() => 'Hozircha asrab olish postlari yoʻq.',
        _RussianStrings() => 'У вас пока нет объявлений о пристройстве.',
        _ => 'No rehoming posts yet.',
      };

  String get loadMoreAdoptionPosts => switch (this) {
        _UzbekStrings() => 'Yana postlarni yuklash',
        _RussianStrings() => 'Загрузить ещё объявления',
        _ => 'Load more rehoming posts',
      };

  String get followUpYes => switch (this) {
        _UzbekStrings() => 'Ha',
        _RussianStrings() => 'Да',
        _ => 'Yes',
      };

  String get followUpNo => switch (this) {
        _UzbekStrings() => 'Yoʻq',
        _RussianStrings() => 'Нет',
        _ => 'No',
      };

  String get locationOptional => switch (this) {
        _UzbekStrings() => 'Joylashuv (ixtiyoriy)',
        _RussianStrings() => 'Местоположение (необязательно)',
        _ => 'Location (optional)',
      };

  String get optionalCatPostLocationHelp => switch (this) {
        _UzbekStrings() => 'Post xaritada chiqishi uchun joylashuv qoʻshing.',
        _RussianStrings() => 'Добавьте место, чтобы пост появился на карте.',
        _ => 'Add a location to show this post on the Map.',
      };

  String get myCatPosts => switch (this) {
        _UzbekStrings() => 'Mening mushuk postlarim',
        _RussianStrings() => 'Мои посты о кошках',
        _ => 'My cat posts',
      };

  String get myNeedsHelpPosts => switch (this) {
        _UzbekStrings() => 'Mening «Mushukka yordam kerak» postlarim',
        _RussianStrings() => 'Мои посты «Кошке нужна помощь»',
        _ => 'My “Cat needs help” posts',
      };

  String get noCatPostsYet => switch (this) {
        _UzbekStrings() => 'Hali mushuk postlari yoʻq.',
        _RussianStrings() => 'Пока нет постов о кошках.',
        _ => 'No cat posts yet.',
      };

  String get noNeedsHelpPostsYet => switch (this) {
        _UzbekStrings() => 'Hali «Mushukka yordam kerak» postlari yoʻq.',
        _RussianStrings() => 'Пока нет постов «Кошке нужна помощь».',
        _ => 'No “Cat needs help” posts yet.',
      };

  String get loadMorePosts => switch (this) {
        _UzbekStrings() => 'Yana postlarni yuklash',
        _RussianStrings() => 'Загрузить ещё посты',
        _ => 'Load more posts',
      };

  String get myLostPets => switch (this) {
        _UzbekStrings() => 'Mening yoʻqolgan uy hayvonlarim',
        _RussianStrings() => 'Мои объявления о пропаже',
        _ => 'My lost pets',
      };

  String get editLostPet => switch (this) {
        _UzbekStrings() => 'Yoʻqolgan jonivor postini tahrirlash',
        _RussianStrings() => 'Изменить объявление',
        _ => 'Edit lost pet',
      };

  String get deleteLostPet => switch (this) {
        _UzbekStrings() => 'Yoʻqolgan jonivor postini oʻchirish',
        _RussianStrings() => 'Удалить объявление о питомце',
        _ => 'Delete lost pet',
      };

  String get deleteLostPetMessage => switch (this) {
        _UzbekStrings() => 'Bu yoʻqolgan jonivor posti olib tashlanadi.',
        _RussianStrings() => 'Объявление удалится навсегда.',
        _ => 'This lost pet post will be removed.',
      };

  String get activeLostPet => switch (this) {
        _UzbekStrings() => 'Qidirilmoqda',
        _RussianStrings() => 'Поиск продолжается',
        _ => 'Missing',
      };

  String get reunitedLostPet => switch (this) {
        _UzbekStrings() => 'Topildi',
        _RussianStrings() => 'Найден',
        _ => 'Reunited',
      };

  String get noLostPetsYet => switch (this) {
        _UzbekStrings() => 'Hozircha yoʻqolgan uy hayvonlari yoʻq.',
        _RussianStrings() => 'У вас пока нет объявлений о пропаже.',
        _ => 'No lost pets yet.',
      };

  String get loadMoreLostPets => switch (this) {
        _UzbekStrings() => 'Yana koʻrsatish',
        _RussianStrings() => 'Показать ещё',
        _ => 'Show more',
      };

  String get ownerPhone {
    return switch (this) {
      _UzbekStrings() => 'Egasining telefoni',
      _RussianStrings() => 'Телефон владельца',
      _ => 'Owner phone',
    };
  }

  String get viewOnMap {
    return switch (this) {
      _UzbekStrings() => 'Xaritada koʻrish',
      _RussianStrings() => 'Показать на карте',
      _ => 'View on map',
    };
  }

  String get route {
    return switch (this) {
      _UzbekStrings() => "Yo'nalish",
      _RussianStrings() => 'Маршрут',
      _ => 'Route',
    };
  }

  /// The contact sheet (QA P26).
  String get copyPhoneNumber => switch (this) {
        _UzbekStrings() => 'Raqamni nusxalash',
        _RussianStrings() => 'Скопировать номер',
        _ => 'Copy number',
      };

  String get phoneNumberCopied => switch (this) {
        _UzbekStrings() => 'Raqam nusxalandi',
        _RussianStrings() => 'Номер скопирован',
        _ => 'Number copied',
      };

  String get call {
    return switch (this) {
      _UzbekStrings() => 'Qoʻngʻiroq qilish',
      _RussianStrings() => 'Позвонить',
      _ => 'Call',
    };
  }

  String get googleMaps {
    return 'Google Maps';
  }

  String get yandexMaps {
    return 'Yandex Maps';
  }

  String get couldNotOpenDirections {
    return switch (this) {
      _UzbekStrings() => 'Yoʻnalishlarni ochib boʻlmadi.',
      _RussianStrings() => 'Не удалось открыть маршрут.',
      _ => 'Could not open directions.',
    };
  }

  String get couldNotOpenPhone {
    return switch (this) {
      _UzbekStrings() => 'Telefon ilovasini ochib boʻlmadi.',
      _RussianStrings() => 'Не удалось открыть приложение телефона.',
      _ => 'Could not open the phone app.',
    };
  }

  String get adoptionHelp {
    return switch (this) {
      _UzbekStrings() => 'Mushuk asrab olish boʻyicha yordam',
      _RussianStrings() => 'Как взять кошку домой',
      _ => 'Cat adoption help',
    };
  }

  String get adoptionHelpTooltip {
    return switch (this) {
      _UzbekStrings() => 'Mushukni qonuniy va xavfsiz asrab olish',
      _RussianStrings() => 'Как законно и безопасно взять кошку',
      _ => 'How to adopt a cat legally and safely',
    };
  }

  String get adoptionHelpDisclaimer {
    return switch (this) {
      _UzbekStrings() =>
        'Bu umumiy maʼlumot. Shaxsiy vaziyatingiz uchun tuman/shahar davlat veterinariya xizmati yoki yurist bilan tekshiring.',
      _RussianStrings() =>
        'Это общая информация. Для вашего случая уточните правила в районной или городской госветслужбе или у юриста.',
      _ =>
        'This is general information. Confirm requirements for your situation with your district/city state veterinary service or a lawyer.',
    };
  }

  String get adoptionBeforeYouTakeCat {
    return switch (this) {
      _UzbekStrings() => 'Mushukni olib ketishdan oldin',
      _RussianStrings() => 'Перед тем как забрать кошку',
      _ => 'Before you take the cat',
    };
  }

  String get adoptionVetProcedure {
    return switch (this) {
      _UzbekStrings() => 'Veterinariya jarayoni',
      _RussianStrings() => 'Визит к ветеринару',
      _ => 'Veterinary procedure',
    };
  }

  String get adoptionLegalCareRules {
    return switch (this) {
      _UzbekStrings() => 'Uyda saqlash qoidalari',
      _RussianStrings() => 'Как содержать кошку дома',
      _ => 'Home-keeping rules',
    };
  }

  String get adoptionOfficialSources {
    return switch (this) {
      _UzbekStrings() => 'Rasmiy manbalar',
      _RussianStrings() => 'Официальные источники',
      _ => 'Official sources',
    };
  }

  String get adoptionSourceKeepingRules {
    return switch (this) {
      _UzbekStrings() => 'Itlar va mushuklarni saqlash qoidalari',
      _RussianStrings() => 'Правила содержания собак и кошек',
      _ => 'Rules for keeping dogs and cats',
    };
  }

  String get adoptionSourceVetPassport {
    return switch (this) {
      _UzbekStrings() => 'Veterinariya pasporti va identifikatsiya',
      _RussianStrings() => 'Ветеринарный паспорт и идентификация',
      _ => 'Veterinary passport and identification',
    };
  }

  String get adoptionSourceStrayAnimals {
    return switch (this) {
      _UzbekStrings() => 'Qarovsiz hayvonlarni tutish xizmatlari',
      _RussianStrings() => 'Службы отлова безнадзорных животных',
      _ => 'Stray animal catching services',
    };
  }

  String get deleteAccount {
    return switch (this) {
      _UzbekStrings() => 'Hisobni oʻchirish',
      _RussianStrings() => 'Удалить аккаунт',
      _ => 'Delete account',
    };
  }

  String get confirmDeleteAccountTitle {
    return switch (this) {
      _UzbekStrings() => 'Hisob oʻchirilsinmi?',
      _RussianStrings() => 'Удалить аккаунт?',
      _ => 'Delete account?',
    };
  }

  String get confirmDeleteAccountMessage {
    return switch (this) {
      // E2E-20: says what About account says (content hidden and anonymized), not that it stays.
      _UzbekStrings() =>
        'Hisobingiz oʻchiriladi va siz undan chiqasiz. Postlaringiz, mavzularingiz, izohlaringiz va eʼlonlaringiz yashiriladi va anonimlashtiriladi; ayrim anonim yozuvlar moderatsiya va xavfsizlik uchun saqlanishi mumkin. Buni bekor qilib boʻlmaydi.',
      _RussianStrings() =>
        'Аккаунт будет удалён, и вы выйдете из него. Ваши посты, темы, комментарии и объявления будут скрыты и анонимизированы; часть анонимизированных записей может сохраниться для модерации и безопасности. Отменить это нельзя.',
      _ =>
        'Your account will be deleted and you will be signed out. Your posts, topics, comments and listings will be hidden and anonymized; some anonymized records may be kept for moderation and safety. This cannot be undone.',
    };
  }

  String get accountDeleted {
    return switch (this) {
      _UzbekStrings() => 'Hisob oʻchirildi.',
      _RussianStrings() => 'Аккаунт удалён.',
      _ => 'Account deleted.',
    };
  }

  String get couldNotDeleteAccount {
    return switch (this) {
      _UzbekStrings() => 'Hisobni oʻchirib boʻlmadi.',
      _RussianStrings() => 'Не удалось удалить аккаунт. Попробуйте ещё раз.',
      _ => 'Could not delete account.',
    };
  }

  String get filters {
    return switch (this) {
      _UzbekStrings() => 'Filtrlar',
      _RussianStrings() => 'Фильтры',
      _ => 'Filters',
    };
  }

  String get mapAnimals => switch (this) {
        _UzbekStrings() => 'Hayvonlar',
        _RussianStrings() => 'Животные',
        _ => 'Animals',
      };

  String get mapPlaces => switch (this) {
        _UzbekStrings() => 'Joylar',
        _RussianStrings() => 'Места',
        _ => 'Places',
      };

  String get mapShowAll => switch (this) {
        _UzbekStrings() => 'Barchasini koʻrsatish',
        _RussianStrings() => 'Показать все',
        _ => 'Show all',
      };

  String get mapHideAll => switch (this) {
        _UzbekStrings() => 'Barchasini yashirish',
        _RussianStrings() => 'Скрыть все',
        _ => 'Hide all',
      };

  String get mapPostedOn => switch (this) {
        _UzbekStrings() => 'Eʼlon qilingan',
        _RussianStrings() => 'Опубликовано',
        _ => 'Posted',
      };

  String get mapMoreDetails => switch (this) {
        _UzbekStrings() => 'Batafsil',
        _RussianStrings() => 'Подробнее',
        _ => 'More details',
      };

  String get applyFilters {
    return switch (this) {
      _UzbekStrings() => 'Filtrlarni qoʻllash',
      _RussianStrings() => 'Применить фильтры',
      _ => 'Apply filters',
    };
  }

  String showingMapItems({
    required int catCount,
    required int placeCount,
    required double latitude,
    required double longitude,
  }) {
    return switch (this) {
      _UzbekStrings() =>
        '$catCount ta mushuk va $placeCount ta joy koʻrsatilmoqda: '
            '${latitude.toStringAsFixed(3)}, ${longitude.toStringAsFixed(3)}',
      _RussianStrings() =>
        'Показано кошек: $catCount, мест: $placeCount рядом с '
            '${latitude.toStringAsFixed(3)}, ${longitude.toStringAsFixed(3)}',
      _ => 'Showing $catCount cats and $placeCount places near '
          '${latitude.toStringAsFixed(3)}, ${longitude.toStringAsFixed(3)}',
    };
  }

  String viewComments(int count) {
    return '$viewCommentsPrefix$count$viewCommentsSuffix';
  }

  String get signInRequiredTitle {
    return switch (this) {
      _UzbekStrings() => 'Hisob kerak',
      _RussianStrings() => 'Требуется аккаунт',
      _ => 'Account required',
    };
  }

  /// A like asked for before signing in, applied after it (PLAN_BATCH3B 0.4, text 0.5).
  String get likeApplied => switch (this) {
        _UzbekStrings() => 'Layk bosildi',
        _RussianStrings() => 'Лайк поставлен',
        _ => 'Liked',
      };

  /// A like or its removal failed without a server message; the heart is back as it was.
  String get likeFailed => switch (this) {
        _UzbekStrings() =>
          'Laykni saqlab boʻlmadi. Internetni tekshirib, qayta urinib koʻring.',
        _RussianStrings() =>
          'Не удалось сохранить лайк. Проверьте интернет и попробуйте ещё раз.',
        _ => 'Could not save the like. Check your connection and try again.',
      };

  /// The gate's text for what the guest was about to do (PLAN_BATCH3B 0.4, texts 0.5).
  String signInRequiredFor(AuthGateReason? reason) => switch (reason) {
        null => signInRequiredMessage,
        AuthGateReason.like => switch (this) {
            _UzbekStrings() => 'Layk bosish uchun tizimga kiring',
            _RussianStrings() => 'Войдите, чтобы поставить лайк',
            _ => 'Sign in to like',
          },
        AuthGateReason.reply => switch (this) {
            _UzbekStrings() => 'Javob yozish uchun tizimga kiring',
            _RussianStrings() => 'Войдите, чтобы ответить',
            _ => 'Sign in to reply',
          },
        AuthGateReason.comment => switch (this) {
            _UzbekStrings() => 'Izoh yozish uchun tizimga kiring',
            _RussianStrings() => 'Войдите, чтобы написать комментарий',
            _ => 'Sign in to comment',
          },
        AuthGateReason.newTopic => switch (this) {
            _UzbekStrings() => 'Mavzu ochish uchun tizimga kiring',
            _RussianStrings() => 'Войдите, чтобы создать тему',
            _ => 'Sign in to start a topic',
          },
        AuthGateReason.contact => switch (this) {
            _UzbekStrings() => 'Kontaktni koʻrish uchun tizimga kiring',
            _RussianStrings() => 'Войдите, чтобы увидеть контакт',
            _ => 'Sign in to see the contact',
          },
        AuthGateReason.block => switch (this) {
            _UzbekStrings() => 'Foydalanuvchini bloklash uchun tizimga kiring',
            _RussianStrings() => 'Войдите, чтобы заблокировать пользователя',
            _ => 'Sign in to block this user',
          },
        AuthGateReason.friend => switch (this) {
            _UzbekStrings() => 'Doʻst qoʻshish uchun tizimga kiring',
            _RussianStrings() => 'Войдите, чтобы добавить в друзья',
            _ => 'Sign in to add a friend',
          },
      };

  String get signInRequiredMessage {
    return switch (this) {
      _UzbekStrings() =>
        'Koʻrishni hisobsiz davom ettirishingiz mumkin. Bu amal uchun tizimga kiring.',
      _RussianStrings() =>
        'Смотреть можно без входа. Чтобы сделать это, войдите.',
      _ =>
        'You can keep browsing without an account. Sign in to complete this action.',
    };
  }

  String get feedIntroTitle {
    return switch (this) {
      _UzbekStrings() => 'Bu yerda nima qilish mumkin',
      _RussianStrings() => 'Что здесь можно делать',
      _ => 'What you can do here',
    };
  }

  String get feedIntroMap {
    return switch (this) {
      _UzbekStrings() => 'Xarita – yaqin atrofdagi mushuklar va joylar',
      _RussianStrings() => 'Карта — кошки и полезные места рядом',
      _ => 'Map – cats and pet places nearby',
    };
  }

  /// The map's (i) button that opens the OpenStreetMap credits, and its close button.
  String get mapCreditsOpen => switch (this) {
        _UzbekStrings() => 'Xarita manbalari',
        _RussianStrings() => 'Источники карты',
        _ => 'Map credits',
      };

  String get mapCreditsClose => switch (this) {
        _UzbekStrings() => 'Xarita manbalarini yopish',
        _RussianStrings() => 'Скрыть источники карты',
        _ => 'Hide map credits',
      };

  /// The Forum line of the guest intro card (UX-04).
  String get feedIntroForum {
    return switch (this) {
      _UzbekStrings() => 'Forum – savol bering yoki maslahat bering',
      _RussianStrings() => 'Форум — задайте вопрос или помогите советом',
      _ => 'Forum – ask and answer questions',
    };
  }

  String get feedIntroAdd {
    return switch (this) {
      _UzbekStrings() => 'Qoʻshish – koʻrgan mushugingizni joylang',
      _RussianStrings() => 'Добавить — расскажите о кошке, которую встретили',
      _ => 'Add – post a cat you saw',
    };
  }

  String get feedIntroLostPets {
    return switch (this) {
      _UzbekStrings() =>
        'Yoʻqolgan uy hayvonlari – uyga qaytishiga yordam bering',
      _RussianStrings() => 'Потерянные питомцы — помогите им вернуться домой',
      _ => 'Lost pets – help them get home',
    };
  }

  String get feedIntroAdoption {
    return switch (this) {
      _UzbekStrings() => 'Asrab olish – uy toping yoki uy bering',
      _RussianStrings() =>
        'Пристройство — найдите питомцу дом или возьмите к себе',
      _ => 'Adoption – find or give a home',
    };
  }

  String get close => feedIntroClose;

  String get feedIntroClose {
    return switch (this) {
      _UzbekStrings() => 'Yopish',
      _RussianStrings() => 'Закрыть',
      _ => 'Close',
    };
  }

  String get continueBrowsing {
    return switch (this) {
      _UzbekStrings() => 'Koʻrishni davom ettirish',
      _RussianStrings() => 'Продолжить просмотр',
      _ => 'Continue browsing',
    };
  }

  /// Confirmation before a found / rehomed post is reopened (QA P23).
  String get reopenPublicationMessage => switch (this) {
        _UzbekStrings() =>
          'Post yana tasmada paydo boʻladi va siz bilan yana bogʻlanishlari mumkin.',
        _RussianStrings() =>
          'Объявление снова появится в ленте, и с вами снова смогут связаться.',
        _ =>
          'The post will appear in the Feed again and people will be able to contact you.',
      };

  /// Moderator removal dialog (QA P9).
  String get removalReasonTitle => switch (this) {
        _UzbekStrings() => 'Olib tashlash sababi',
        _RussianStrings() => 'Причина удаления',
        _ => 'Reason for removal',
      };

  String get removalReasonHint => switch (this) {
        _UzbekStrings() => 'Muallif bu sababni koʻradi.',
        _RussianStrings() => 'Автор увидит эту причину.',
        _ => 'The author will see this reason.',
      };

  /// Under the embedded map of the lost-pet form (QA P8).
  String get twoFingersMoveMap => switch (this) {
        _UzbekStrings() => 'Xaritani ikki barmoq bilan surish mumkin.',
        _RussianStrings() => 'Карту можно двигать двумя пальцами.',
        _ => 'Move the map with two fingers.',
      };

  // --- Not-found page (QA W2, E2E-13) ---------------------------------------------------------

  String get pageNotFoundTitle => switch (this) {
        _UzbekStrings() => 'Sahifa topilmadi',
        _RussianStrings() => 'Страница не найдена',
        _ => 'Page not found',
      };

  String get pageNotFoundBody => switch (this) {
        _UzbekStrings() =>
          'Havola eskirgan yoki notoʻgʻri boʻlishi mumkin. Lentaga qayting.',
        _RussianStrings() =>
          'Возможно, ссылка устарела или в ней ошибка. Вернитесь в ленту.',
        _ => 'The link may be outdated or mistyped. Go back to the Feed.',
      };

  String get openFeed => switch (this) {
        _UzbekStrings() => 'Lentaga oʻtish',
        _RussianStrings() => 'Открыть ленту',
        _ => 'Open the Feed',
      };

  // ---------------------------------------------------------------- Friends
  // docs/FRIENDS.md. Russian per docs/RU_STYLE_GUIDE.md.

  String get friends => switch (this) {
        _UzbekStrings() => 'Doʻstlar',
        _RussianStrings() => 'Друзья',
        _ => 'Friends',
      };

  /// "5 friends"; Russian "1 друг / 2 друга / 5 друзей"; Uzbek "5 ta doʻst".
  String friendCount(int count) => switch (this) {
        _UzbekStrings() => '$count ta doʻst',
        _RussianStrings() =>
          '$count ${_russianPlural(count, 'друг', 'друга', 'друзей')}',
        _ => '$count ${count == 1 ? 'friend' : 'friends'}',
      };

  String get addFriend => switch (this) {
        _UzbekStrings() => 'Doʻst qoʻshish',
        _RussianStrings() => 'Добавить в друзья',
        _ => 'Add friend',
      };

  String get friendRequestSent => switch (this) {
        _UzbekStrings() => 'Soʻrov yuborildi',
        _RussianStrings() => 'Заявка отправлена',
        _ => 'Request sent',
      };

  String get acceptFriendRequest => switch (this) {
        _UzbekStrings() => 'Soʻrovni qabul qilish',
        _RussianStrings() => 'Принять заявку',
        _ => 'Accept request',
      };

  String get declineFriendRequest => switch (this) {
        _UzbekStrings() => 'Rad etish',
        _RussianStrings() => 'Отклонить',
        _ => 'Decline',
      };

  /// The profile button when you are friends.
  String get inFriends => switch (this) {
        _UzbekStrings() => 'Doʻstingiz',
        _RussianStrings() => 'В друзьях',
        _ => 'Friends',
      };

  String get cancelFriendRequestTitle => switch (this) {
        _UzbekStrings() => 'Soʻrovni bekor qilasizmi?',
        _RussianStrings() => 'Отменить заявку?',
        _ => 'Withdraw your friend request?',
      };

  String get cancelFriendRequestConfirm => switch (this) {
        _UzbekStrings() => 'Bekor qilish',
        _RussianStrings() => 'Отменить заявку',
        _ => 'Withdraw',
      };

  /// Dismisses a confirmation without changing anything.
  String get keepAsIs => switch (this) {
        _UzbekStrings() => 'Qoldirish',
        _RussianStrings() => 'Оставить',
        _ => 'Keep',
      };

  String get removeFriendTitle => switch (this) {
        _UzbekStrings() => 'Doʻstlardan olib tashlaysizmi?',
        _RussianStrings() => 'Удалить из друзей?',
        _ => 'Remove from friends?',
      };

  String get removeFriendMessage => switch (this) {
        _UzbekStrings() => 'Bu haqda unga xabar bermaymiz.',
        _RussianStrings() => 'Мы не сообщим об этом.',
        _ => 'We will not tell them.',
      };

  String get removeFriend => switch (this) {
        _UzbekStrings() => 'Olib tashlash',
        _RussianStrings() => 'Удалить',
        _ => 'Remove',
      };

  String get nowFriends => switch (this) {
        _UzbekStrings() => 'Endi siz doʻstsiz',
        _RussianStrings() => 'Теперь вы друзья',
        _ => 'You are now friends',
      };

  String get friendRequestDeclined => switch (this) {
        _UzbekStrings() => 'Soʻrov rad etildi',
        _RussianStrings() => 'Заявка отклонена',
        _ => 'Request declined',
      };

  String get friendRemoved => switch (this) {
        _UzbekStrings() => 'Doʻstlardan olib tashlandi',
        _RussianStrings() => 'Вы больше не друзья',
        _ => 'Removed from friends',
      };

  String get couldNotUpdateFriendship => switch (this) {
        _UzbekStrings() => 'Saqlab boʻlmadi. Qayta urinib koʻring.',
        _RussianStrings() => 'Не удалось сохранить. Попробуйте ещё раз.',
        _ => 'Could not save. Try again.',
      };

  String get friendRequestLimit => switch (this) {
        _UzbekStrings() =>
          'Siz juda koʻp soʻrov yubordingiz. Keyinroq urinib koʻring.',
        _RussianStrings() => 'Вы отправили много заявок. Попробуйте позже.',
        _ => 'You have sent a lot of friend requests. Try again later.',
      };

  String get friendRequestsTitle => switch (this) {
        _UzbekStrings() => 'Doʻstlik soʻrovlari',
        _RussianStrings() => 'Заявки в друзья',
        _ => 'Friend requests',
      };

  String get yourFriends => switch (this) {
        _UzbekStrings() => 'Doʻstlaringiz',
        _RussianStrings() => 'Ваши друзья',
        _ => 'Your friends',
      };

  String get friendsEmpty => switch (this) {
        _UzbekStrings() =>
          'Hozircha doʻstlar yoʻq. Doʻstni uning profilida qoʻshish mumkin.',
        _RussianStrings() =>
          'Пока нет друзей. Добавить в друзья можно в профиле пользователя.',
        _ => 'No friends yet. You can add a friend from their profile.',
      };

  String get loadMoreFriends => switch (this) {
        _UzbekStrings() => 'Yana doʻstlarni yuklash',
        _RussianStrings() => 'Загрузить ещё',
        _ => 'Load more friends',
      };

  /// The Friends feed with nothing to show.
  String get friendsFeedEmpty => switch (this) {
        _UzbekStrings() =>
          'Bu yerda doʻstlaringizning postlari va eʼlonlari chiqadi. Doʻstni uning profilida qoʻshish mumkin.',
        _RussianStrings() =>
          'Здесь появятся посты и объявления ваших друзей. Добавить в друзья можно в профиле пользователя.',
        _ =>
          'Posts and listings from your friends will appear here. You can add a friend from their profile.',
      };

  static AppStrings forLanguage(AppLanguage language) {
    return switch (language) {
      AppLanguage.uzbek => const _UzbekStrings(),
      AppLanguage.russian => const _RussianStrings(),
      AppLanguage.english => const _EnglishStrings(),
    };
  }
}

class _EnglishStrings extends AppStrings {
  const _EnglishStrings()
      : super(
          welcomeBack: 'Welcome back',
          signInToMushukistan: 'Sign in to Mushukistan',
          email: 'Email',
          emailHint: 'user@example.com',
          password: 'Password',
          login: 'Login',
          continueWithGoogle: 'Continue with Google',
          createAnAccount: 'Create an account',
          createAccount: 'Create account',
          joinMushukistan: 'Join Mushukistan',
          nameOptional: 'Name',
          register: 'Register',
          alreadyHaveAccount: 'Already have an account?',
          language: 'Language',
          emailRequired: 'Email is required.',
          invalidEmail: 'Enter a valid email address.',
          passwordRequired: 'Password is required.',
          passwordMin8: 'Password must be at least 8 characters.',
          nameTooLong: 'Name must be 100 characters or fewer.',
          verifyEmail: 'Verify email',
          confirmYourEmail: 'Confirm your email',
          verifyEmailWithoutAddress:
              'We need to confirm your email address before you can sign in.',
          verifyEmailWithAddress:
              'We need to confirm {email} before you can sign in.',
          devVerificationHelp:
              'Open the verification link from your email to finish confirming your account.',
          verifyNow: 'Verify now',
          resendVerification: 'Resend verification',
          backToLogin: 'Back to login',
          sessionCheckFailed: 'Session check failed.',
          retry: 'Retry',
          continueToLogin: 'Continue to login',
          restoringSession: 'Restoring session...',
          pressBackAgainToExit: 'Press Back again to exit',
          feed: 'Feed',
          map: 'Map',
          add: 'Add',
          leaders: 'Leaders',
          profile: 'Profile',
          addObservation: 'Add post',
          chooseFromGallery: 'Choose from gallery',
          takePhoto: 'Take photo',
          refresh: 'Refresh',
          centerOnUser: 'Center on user',
          cats: 'Cats',
          vets: 'Vets',
          vetPharmacies: 'Vet pharmacies',
          shops: 'Shops',
          shelters: 'Shelters',
          couldNotLoadPlaceMarkers: 'Could not load place markers.',
          couldNotLoadCatMarkers: 'Could not load cat markers.',
          couldNotResolveLocation: 'Could not resolve location.',
          sourceOpenStreetMap: 'Source: OpenStreetMap',
          sourceMushukistan: 'Source: Mushukistan verified data',
          recent: 'Recent',
          popular: 'Popular',
          nearby: 'Nearby',
          needsHelp: 'Cat needs help',
          injured: 'Injured',
          lostPets: 'Lost pets',
          today: 'Today',
          month: 'Month',
          allTime: 'All time',
          noObservationsYet: 'No posts yet.',
          anonymous: 'Anonymous',
          unnamedCat: 'Unnamed cat',
          openPost: 'Open post',
          like: 'Like',
          unlike: 'Unlike',
          comments: 'Comments',
          views: 'Views',
          myObservations: 'My posts',
          myComments: 'My comments',
          userObservations: 'Posts',
          userComments: 'Comments',
          noCommentsYet: 'No comments yet.',
          noActivityVisible: 'This user has hidden their activity.',
          noDescription: 'No description',
          privacy: 'Privacy',
          allowPublicActivityView: 'Allow others to view my activity',
          allowPublicActivityViewSubtitle:
              'People can open your posts and comments from your profile.',
          viewCommentsPrefix: 'View ',
          viewCommentsSuffix: ' comments',
          likes: 'likes',
          leaderboard: 'Leaderboard',
          mostActive: 'Active',
          mostPopular: 'Popular',
          day: 'Day',
          week: 'Week',
          thisMonth: 'This month',
          noLeaderboardData: 'No leaderboard data yet.',
          unnamedUser: 'Unnamed user',
          observations: 'posts',
          settings: 'Settings',
          editProfile: 'Edit profile',
          logout: 'Log out',
          confirmLogoutTitle: 'Log out?',
          confirmLogoutMessage:
              'You will need to sign in again to continue using your account.',
          cancel: 'Cancel',
          registered: 'Registered',
          likesReceived: 'Likes received',
          theme: 'Theme',
          themeAuto: 'Auto',
          themeDark: 'Dark',
          themeLight: 'Light',
          saveChanges: 'Save changes',
          changesSaved: 'Changes saved.',
          couldNotSaveChanges: 'Could not save changes.',
        );
}

class _UzbekStrings extends AppStrings {
  const _UzbekStrings()
      : super(
          welcomeBack: 'Xush kelibsiz',
          signInToMushukistan: 'Mushukistanga kiring',
          email: 'Email',
          emailHint: 'user@example.com',
          password: 'Parol',
          login: 'Kirish',
          continueWithGoogle: 'Google bilan davom etish',
          createAnAccount: 'Hisob yaratish',
          createAccount: 'Hisob yaratish',
          joinMushukistan: 'Mushukistanga qoʻshiling',
          nameOptional: 'Ism',
          register: 'Roʻyxatdan oʻtish',
          alreadyHaveAccount: 'Hisobingiz bormi?',
          language: 'Til',
          emailRequired: 'Email kiritilishi kerak.',
          invalidEmail: 'Toʻgʻri email manzil kiriting.',
          passwordRequired: 'Parol kiritilishi kerak.',
          passwordMin8: 'Parol kamida 8 ta belgidan iborat boʻlishi kerak.',
          nameTooLong: 'Ism 100 ta belgidan oshmasligi kerak.',
          verifyEmail: 'Emailni tasdiqlash',
          confirmYourEmail: 'Emailingizni tasdiqlang',
          verifyEmailWithoutAddress:
              'Kirishdan oldin email manzilingizni tasdiqlashimiz kerak.',
          verifyEmailWithAddress:
              'Kirishdan oldin {email} manzilini tasdiqlashimiz kerak.',
          devVerificationHelp:
              'Bu development versiyada tasdiqlash havolasi backend orqali chiqariladi. Token mavjud boʻlsa, quyidagi tezkor tasdiqlashdan foydalaning.',
          verifyNow: 'Hozir tasdiqlash',
          resendVerification: 'Tasdiqlashni qayta yuborish',
          backToLogin: 'Kirishga qaytish',
          sessionCheckFailed: 'Sessiyani tekshirib boʻlmadi.',
          retry: 'Qayta urinish',
          continueToLogin: 'Kirishga oʻtish',
          restoringSession: 'Sessiya tiklanmoqda...',
          pressBackAgainToExit: 'Chiqish uchun yana bir marta Orqaga bosing',
          feed: 'Lenta',
          map: 'Xarita',
          add: 'Qoʻshish',
          leaders: 'Yetakchilar',
          profile: 'Profil',
          addObservation: 'Post qoʻshish',
          chooseFromGallery: 'Galereyadan tanlash',
          takePhoto: 'Rasmga olish',
          refresh: 'Yangilash',
          centerOnUser: 'Joylashuvimga olib borish',
          cats: 'Mushuklar',
          vets: 'Veterinarlar',
          vetPharmacies: 'Veterinariya dorixonalari',
          shops: 'Doʻkonlar',
          shelters: 'Shelterlar',
          couldNotLoadPlaceMarkers: 'Joy markerlarini yuklab boʻlmadi.',
          couldNotLoadCatMarkers: 'Mushuk markerlarini yuklab boʻlmadi.',
          couldNotResolveLocation: 'Joylashuvni aniqlab boʻlmadi.',
          sourceOpenStreetMap: 'Manba: OpenStreetMap',
          sourceMushukistan: 'Manba: Mushukistan tasdiqlangan maʼlumotlari',
          recent: 'Yangi',
          popular: 'Mashhur',
          nearby: 'Yaqin',
          needsHelp: 'Mushukka yordam kerak',
          injured: 'Jarohatlangan',
          lostPets: 'Yoʻqolgan uy hayvonlari',
          today: 'Bugun',
          month: 'Oy',
          allTime: 'Hammasi',
          noObservationsYet: 'Hali postlar yoʻq.',
          anonymous: 'Anonim',
          unnamedCat: 'Nomsiz mushuk',
          openPost: 'Postni ochish',
          like: 'Layk',
          unlike: 'Laykni olish',
          comments: 'Izohlar',
          views: 'Koʻrishlar',
          myObservations: 'Postlarim',
          myComments: 'Izohlarim',
          userObservations: 'Postlar',
          userComments: 'Izohlar',
          noCommentsYet: 'Hali izohlar yoʻq.',
          noActivityVisible: 'Bu foydalanuvchi faolligini koʻrsatishni yopgan.',
          noDescription: 'Tavsif yoʻq',
          privacy: 'Maxfiylik',
          allowPublicActivityView:
              'Boshqalar faolligimni koʻrishiga ruxsat berish',
          allowPublicActivityViewSubtitle:
              'Odamlar profilingizdan postlaringiz va izohlaringizni ochishi mumkin.',
          viewCommentsPrefix: '',
          viewCommentsSuffix: ' ta izohni koʻrish',
          likes: 'layk',
          leaderboard: 'Yetakchilar',
          mostActive: 'Faol',
          mostPopular: 'Mashhur',
          day: 'Kun',
          week: 'Hafta',
          thisMonth: 'Shu oy',
          noLeaderboardData: 'Hali yetakchilar maʼlumoti yoʻq.',
          unnamedUser: 'Nomsiz foydalanuvchi',
          observations: 'postlar',
          settings: 'Sozlamalar',
          editProfile: 'Profilni tahrirlash',
          logout: 'Chiqish',
          confirmLogoutTitle: 'Chiqasizmi?',
          confirmLogoutMessage:
              'Hisobingizdan foydalanishda davom etish uchun qayta kirishingiz kerak boʻladi.',
          cancel: 'Bekor qilish',
          registered: 'Roʻyxatdan oʻtgan',
          likesReceived: 'Olingan layklar',
          theme: 'Mavzu',
          themeAuto: 'Avto',
          themeDark: 'Qorongʻi',
          themeLight: 'Yorugʻ',
          saveChanges: 'Oʻzgarishlarni saqlash',
          changesSaved: 'Oʻzgarishlar saqlandi.',
          couldNotSaveChanges: 'Oʻzgarishlarni saqlab boʻlmadi.',
        );
}

class _RussianStrings extends AppStrings {
  const _RussianStrings()
      : super(
          welcomeBack: 'С возвращением',
          signInToMushukistan: 'Войти в Mushukistan',
          email: 'Email',
          emailHint: 'user@example.com',
          password: 'Пароль',
          login: 'Войти',
          continueWithGoogle: 'Продолжить с Google',
          createAnAccount: 'Создать аккаунт',
          createAccount: 'Создать аккаунт',
          joinMushukistan: 'Присоединиться к Mushukistan',
          nameOptional: 'Имя',
          register: 'Зарегистрироваться',
          alreadyHaveAccount: 'Уже есть аккаунт?',
          language: 'Язык',
          emailRequired: 'Введите почту.',
          invalidEmail: 'Проверьте адрес почты.',
          passwordRequired: 'Укажите пароль.',
          passwordMin8: 'Пароль должен быть не короче 8 символов.',
          nameTooLong: 'Имя должно быть не длиннее 100 символов.',
          verifyEmail: 'Подтвердите email',
          confirmYourEmail: 'Подтвердите ваш email',
          verifyEmailWithoutAddress:
              'Чтобы войти, подтвердите почту по ссылке из письма.',
          verifyEmailWithAddress:
              'Чтобы войти, подтвердите {email} по ссылке из письма.',
          devVerificationHelp:
              'В этой development-сборке ссылка подтверждения выводится backend-ом. Если доступен token, используйте быстрое подтверждение ниже.',
          verifyNow: 'Подтвердить сейчас',
          resendVerification: 'Отправить подтверждение снова',
          backToLogin: 'Назад ко входу',
          sessionCheckFailed: 'Не удалось проверить сессию.',
          retry: 'Повторить',
          continueToLogin: 'Перейти ко входу',
          restoringSession: 'Восстановление сессии...',
          pressBackAgainToExit: 'Нажмите «Назад» ещё раз, чтобы выйти',
          feed: 'Лента',
          map: 'Карта',
          add: 'Добавить',
          leaders: 'Лидеры',
          profile: 'Профиль',
          addObservation: 'Добавить пост',
          chooseFromGallery: 'Выбрать из галереи',
          takePhoto: 'Сделать фото',
          refresh: 'Обновить',
          centerOnUser: 'К моему местоположению',
          cats: 'Кошки',
          vets: 'Ветклиники',
          vetPharmacies: 'Ветеринарные аптеки',
          shops: 'Магазины',
          shelters: 'Приюты',
          couldNotLoadPlaceMarkers: 'Не удалось загрузить места.',
          couldNotLoadCatMarkers: 'Не удалось загрузить кошек.',
          couldNotResolveLocation: 'Не удалось определить местоположение.',
          sourceOpenStreetMap: 'Источник: OpenStreetMap',
          sourceMushukistan: 'Источник: проверенные данные Mushukistan',
          recent: 'Новые',
          popular: 'Популярные',
          nearby: 'Рядом',
          needsHelp: 'Кошке нужна помощь',
          injured: 'Раненые',
          lostPets: 'Потерянные питомцы',
          today: 'Сегодня',
          month: 'Месяц',
          allTime: 'Всё время',
          noObservationsYet: 'Постов пока нет.',
          anonymous: 'Аноним',
          unnamedCat: 'Кошка без имени',
          openPost: 'Открыть пост',
          like: 'Лайк',
          unlike: 'Убрать лайк',
          comments: 'Комментарии',
          views: 'Просмотры',
          myObservations: 'Мои посты',
          myComments: 'Мои комментарии',
          userObservations: 'Посты',
          userComments: 'Комментарии',
          noCommentsYet: 'Комментариев пока нет.',
          noActivityVisible:
              'Пользователь скрыл из профиля свои посты и комментарии.',
          noDescription: 'Нет описания',
          privacy: 'Приватность',
          allowPublicActivityView:
              'Показывать в профиле мои посты и комментарии',
          allowPublicActivityViewSubtitle:
              'Люди смогут открывать ваши посты и комментарии из профиля.',
          viewCommentsPrefix: 'Показать комментарии: ',
          viewCommentsSuffix: '',
          likes: 'лайков',
          leaderboard: 'Лидеры',
          mostActive: 'Активные',
          mostPopular: 'Популярные',
          day: 'День',
          week: 'Неделя',
          thisMonth: 'В этом месяце',
          noLeaderboardData: 'Рейтинг пока пуст.',
          unnamedUser: 'Пользователь без имени',
          observations: 'постов',
          settings: 'Настройки',
          editProfile: 'Редактировать профиль',
          logout: 'Выйти',
          confirmLogoutTitle: 'Выйти?',
          confirmLogoutMessage:
              'Чтобы продолжить пользоваться аккаунтом, нужно будет войти снова.',
          cancel: 'Отмена',
          registered: 'Дата регистрации',
          likesReceived: 'Получено лайков',
          theme: 'Тема',
          themeAuto: 'Авто',
          themeDark: 'Тёмная',
          themeLight: 'Светлая',
          saveChanges: 'Сохранить изменения',
          changesSaved: 'Изменения сохранены.',
          couldNotSaveChanges:
              'Не удалось сохранить изменения. Попробуйте ещё раз.',
        );
}
