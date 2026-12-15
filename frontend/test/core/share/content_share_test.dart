import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/analytics/app_analytics.dart';
import 'package:mushukistan_frontend/core/config/app_environment.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/share/content_share.dart';

class _Recorder extends AppAnalytics {
  _Recorder() : super.disabled();

  final events = <(String, Map<String, Object>)>[];

  @override
  void track(String name, [Map<String, Object> properties = const {}]) =>
      events.add((name, properties));
}

/// PLAN_BATCH3B 0.3: share through the system sheet, or copy the link without one.
void main() {
  final environment =
      AppEnvironment(apiBaseUri: Uri.parse('https://mushukistan.uz/api/v1'));

  test('links point at the public page and are marked as shared', () {
    expect(shareLink(environment, ShareTarget.lostPet, 'pet-1').toString(),
        'https://mushukistan.uz/lost-pets/pet-1?src=share');
    expect(shareLink(environment, ShareTarget.forumTopic, 't 1').toString(),
        'https://mushukistan.uz/forum/topics/t%201?src=share');
  });

  test('share texts name the content in each language', () {
    final ru = AppStrings.forLanguage(AppLanguage.russian);
    final uz = AppStrings.forLanguage(AppLanguage.uzbek);
    final en = AppStrings.forLanguage(AppLanguage.english);
    expect(ru.shareLostPetText('Барсик'), 'Пропал(а) Барсик. Помогите найти:');
    expect(uz.shareLostPetText('Barsik'),
        'Barsik yoʻqoldi. Topishga yordam bering:');
    expect(en.shareRehomingText('Murka'), 'Murka is looking for a home:');
    expect(
        ru.shareTopicText('Кот чихает'), '«Кот чихает» на форуме Mushukistan:');
    expect(ru.sharePostText(null), 'Кошка на карте Mushukistan:');
    expect(uz.sharePostText(' '), 'Mushukistan xaritasida Mushuk:');
    expect(en.sharePostText('Tom'), 'Tom on the Mushukistan map:');
  });

  Future<(_Recorder, List<String>)> pump(
    WidgetTester tester, {
    required bool sheetAvailable,
  }) async {
    final recorder = _Recorder();
    final shared = <String>[];
    String? clipboard;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appEnvironmentProvider.overrideWithValue(environment),
        appAnalyticsProvider.overrideWithValue(recorder),
        systemShareProvider.overrideWithValue((text, origin) async {
          if (!sheetAvailable) throw Exception('no share sheet');
          shared.add(text);
        }),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: ShareContentButton(
            target: ShareTarget.lostPet,
            id: 'pet-1',
            text: 'Rex is lost. Help find them:',
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('share-content')));
    await tester.pumpAndSettle();
    if (clipboard != null) shared.add('copied $clipboard');
    return (recorder, shared);
  }

  testWidgets('the share icon opens the system sheet with text and link',
      (tester) async {
    final (recorder, shared) = await pump(tester, sheetAvailable: true);
    expect(shared, [
      'Rex is lost. Help find them: https://mushukistan.uz/lost-pets/pet-1?src=share'
    ]);
    expect(recorder.events.map((e) => [e.$1, e.$2]), [
      [
        'content_shared',
        {'target': 'lost_pet', 'channel': 'system'}
      ],
    ]);
  });

  testWidgets('without a share sheet the link is copied', (tester) async {
    final (recorder, shared) = await pump(tester, sheetAvailable: false);
    expect(shared, ['copied https://mushukistan.uz/lost-pets/pet-1?src=share']);
    expect(find.text('Link copied'), findsOneWidget);
    expect(recorder.events.map((e) => [e.$1, e.$2]), [
      [
        'content_shared',
        {'target': 'lost_pet', 'channel': 'copy'}
      ],
    ]);
  });
}
