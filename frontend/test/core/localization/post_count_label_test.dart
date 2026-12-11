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
    expect(uz.postCountLabel(1), uz.observations);
  });
}
