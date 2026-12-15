import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';

/// QA P11: the profile post counter read "1 постов" / "1 posts".
void main() {
  test('the post counter label agrees with the number', () {
    final ru = AppStrings.forLanguage(AppLanguage.russian);
    expect(ru.postCountLabel(1), 'пост');
    expect(ru.postCountLabel(3), 'поста');
    expect(ru.postCountLabel(5), 'постов');
    expect(ru.postCountLabel(11), 'постов');
    expect(ru.postCountLabel(21), 'пост');
    final en = AppStrings.forLanguage(AppLanguage.english);
    expect(en.postCountLabel(1), 'post');
    expect(en.postCountLabel(0), 'posts');
    expect(en.postCountLabel(2), 'posts');
    final uz = AppStrings.forLanguage(AppLanguage.uzbek);
    // Uzbek keeps the singular after a number.
    expect(uz.postCountLabel(1), 'post');
    expect(uz.postCountLabel(5), 'post');
  });

  test('the likes and comments labels agree with the number', () {
    final ru = AppStrings.forLanguage(AppLanguage.russian);
    expect(
      [for (final n in [1, 3, 5, 11, 21]) ru.likeCountLabel(n)],
      ['лайк', 'лайка', 'лайков', 'лайков', 'лайк'],
    );
    expect(
      [for (final n in [1, 3, 5, 11, 21]) ru.commentCountLabel(n)],
      ['комментарий', 'комментария', 'комментариев', 'комментариев', 'комментарий'],
    );
    final en = AppStrings.forLanguage(AppLanguage.english);
    expect(en.likeCountLabel(1), 'like');
    expect(en.likeCountLabel(2), 'likes');
    expect(en.commentCountLabel(1), 'comment');
    expect(en.commentCountLabel(0), 'comments');
    final uz = AppStrings.forLanguage(AppLanguage.uzbek);
    expect(uz.likeCountLabel(3), 'layk');
    expect(uz.commentCountLabel(3), 'izoh');
  });
}
