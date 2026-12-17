import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/analytics/app_analytics.dart';
import 'package:mushukistan_frontend/core/config/app_environment.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/share/content_share.dart';
import 'package:mushukistan_frontend/core/share/instagram_story.dart';
import 'package:mushukistan_frontend/core/share/story_card.dart';

class _Recorder extends AppAnalytics {
  _Recorder() : super.disabled();

  final events = <(String, Map<String, Object>)>[];

  @override
  void track(String name, [Map<String, Object> properties = const {}]) =>
      events.add((name, properties));
}

class _FakeInstagram extends InstagramStoryShare {
  _FakeInstagram({required this.available, this.opens = true})
      : super(
          config: const InstagramStoryConfig(
              enabled: true, appId: '123', android: true),
        );

  final bool available;
  final bool opens;
  final sent = <Uint8List>[];

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> share(Uint8List png) async {
    sent.add(png);
    return opens;
  }
}

const _phone = '+998901234567';
const _telegram = 'owner_tg';

/// A lost pet as the owner's own detail response returns it: with the contact, and with a
/// description that repeats the phone number.
LostPetData _lostPet() => LostPetData.fromJson({
      'id': 'pet-1',
      'pet_name': 'Rex',
      'owner_phone_number': _phone,
      'owner_telegram_username': _telegram,
      'contact_available': true,
      'photo_url': 'https://media.example/pet.jpg',
      'thumb_url': 'https://media.example/pet_thumb.jpg',
      'photo_urls': ['https://media.example/pet.jpg'],
      'last_seen_location': {'latitude': 41.311081, 'longitude': 69.240562},
      'additional_info': 'Call me at $_phone or @$_telegram',
      'created_at': '2026-12-01T09:00:00Z',
      'is_resolved': false,
      'comment_count': 0,
    });

AdoptionPostData _adoption() => AdoptionPostData.fromJson({
      'id': 'adopt-1',
      'pet_name': 'Murka',
      'owner_phone_number': _phone,
      'owner_telegram_username': _telegram,
      'contact_available': true,
      'photo_url': 'https://media.example/murka.jpg',
      'photo_urls': ['https://media.example/murka.jpg'],
      'additional_info': 'Пишите $_phone, @$_telegram',
      'created_at': '2026-12-01T09:00:00Z',
      'comment_count': 0,
    });

/// PLAN_BATCH3B 0.3: the share menu (Instagram Story, Telegram, WhatsApp, Copy link, More…).
void main() {
  final environment =
      AppEnvironment(apiBaseUri: Uri.parse('https://mushukistan.uz/api/v1'));
  final en = AppStrings.forLanguage(AppLanguage.english);
  final lostLink =
      Uri.parse('https://mushukistan.uz/lost-pets/pet-1?src=share');

  test('links point at the public page and are marked as shared', () {
    expect(shareLink(environment, ShareTarget.lostPet, 'pet-1').toString(),
        'https://mushukistan.uz/lost-pets/pet-1?src=share');
    expect(shareLink(environment, ShareTarget.forumTopic, 't 1').toString(),
        'https://mushukistan.uz/forum/topics/t%201?src=share');
    expect(shareLinkLabel(lostLink), 'mushukistan.uz/lost-pets/pet-1');
  });

  test('share texts name the content in each language', () {
    final ru = AppStrings.forLanguage(AppLanguage.russian);
    final uz = AppStrings.forLanguage(AppLanguage.uzbek);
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

  test('Telegram and WhatsApp addresses carry the encoded text and link', () {
    const text = 'Пропал(а) Рекс. Помогите найти:';
    expect(
      telegramShareUri(lostLink, text).toString(),
      'https://t.me/share/url'
      '?url=https%3A%2F%2Fmushukistan.uz%2Flost-pets%2Fpet-1%3Fsrc%3Dshare'
      '&text=${Uri.encodeComponent('Пропал(а) Рекс. Помогите найти')}',
    );
    final telegram = telegramShareUri(lostLink, 'A & B: 100%');
    expect(telegram.queryParameters,
        {'url': lostLink.toString(), 'text': 'A & B: 100%'});
    final whatsApp = whatsAppShareUri(lostLink, text);
    expect(whatsApp.toString(),
        'https://wa.me/?text=${Uri.encodeComponent('$text $lostLink')}');
    expect(whatsApp.toString(), isNot(contains(' ')));
    expect(whatsApp.toString(), isNot(contains('+')));
    expect(whatsApp.queryParameters['text'], '$text $lostLink');
  });

  test('shared content never carries the owner contact, text or location', () {
    for (final language in AppLanguage.values) {
      final strings = AppStrings.forLanguage(language);
      for (final content in [
        ShareContent.lostPet(_lostPet(), strings),
        ShareContent.adoptionPost(_adoption(), strings),
      ]) {
        final link = shareLink(environment, content.target, content.id);
        final story = storyCardData(content, strings, link);
        final everything = [
          content.text,
          content.title,
          content.photoUrl,
          content.thumbUrl,
          telegramShareUri(link, content.text).toString(),
          Uri.decodeFull(telegramShareUri(link, content.text).toString()),
          whatsAppShareUri(link, content.text).toString(),
          Uri.decodeFull(whatsAppShareUri(link, content.text).toString()),
          '${content.text} $link',
          story.headline,
          story.caption,
          story.linkLabel,
        ].join('\n');
        for (final secret in [
          _phone,
          '998901234567',
          '901234567',
          _telegram,
          '41.31',
          '69.24',
        ]) {
          expect(everything, isNot(contains(secret)),
              reason: '${content.target} in $language leaks $secret');
        }
      }
    }
    final lost = ShareContent.lostPet(_lostPet(), en);
    expect(lost.text, 'Rex is lost. Help find them:');
    expect(lost.title, 'Rex');
    expect(lost.photoUrl, 'https://media.example/pet.jpg');
    expect(lost.thumbUrl, 'https://media.example/pet_thumb.jpg');
    expect(ShareContent.adoptionPost(_adoption(), en).text,
        'Murka is looking for a home:');
  });

  group('the share menu', () {
    late _Recorder recorder;
    late List<String> systemShared;
    late List<Uri> launched;
    String? clipboard;

    Future<void> open(
      WidgetTester tester, {
      bool sheetAvailable = true,
      Object launcherResult = true,
      InstagramStoryShare? instagram,
      StoryCardComposer? composer,
    }) async {
      recorder = _Recorder();
      systemShared = [];
      launched = [];
      clipboard = null;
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
            systemShared.add(text);
          }),
          shareLauncherProvider.overrideWithValue((uri) async {
            launched.add(uri);
            if (launcherResult is Exception) throw launcherResult;
            return launcherResult as bool;
          }),
          if (instagram != null)
            instagramStoryShareProvider.overrideWithValue(instagram),
          if (composer != null)
            storyCardComposerProvider.overrideWithValue(composer),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => ShareContentButton(
                content: ShareContent.lostPet(
                    _lostPet(), ref.watch(appStringsProvider)),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const ValueKey('share-content')));
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, String channel) async {
      await tester.tap(find.byKey(ValueKey('share-sheet:$channel')));
      await tester.pumpAndSettle();
    }

    List<List<Object>> events() =>
        recorder.events.map((e) => <Object>[e.$1, e.$2]).toList();

    List<Object> selected(String channel) => [
          'share_target_selected',
          {'target': 'lost_pet', 'channel': channel}
        ];

    List<Object> shared(String channel) => [
          'content_shared',
          {'target': 'lost_pet', 'channel': channel}
        ];

    final opened = <Object>[
      'share_opened',
      {'target': 'lost_pet'}
    ];

    testWidgets('lists Telegram, WhatsApp, Copy link and More, in that order',
        (tester) async {
      await open(tester);
      expect(find.text('Rex'), findsOneWidget);
      expect(find.text('mushukistan.uz/lost-pets/pet-1'), findsOneWidget);
      final options = [
        for (final channel in ['telegram', 'whatsapp', 'copy', 'system'])
          tester.getTopLeft(find.byKey(ValueKey('share-sheet:$channel'))).dy,
      ];
      expect(options, orderedEquals([...options]..sort()));
      expect(find.text('Telegram'), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.text('More…'), findsOneWidget);
      // The default build has no Instagram flag.
      expect(find.byKey(const ValueKey('share-sheet:instagram_story')),
          findsNothing);
      expect(events(), [opened]);
    });

    testWidgets('closing the menu shares nothing', (tester) async {
      await open(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('share-sheet:copy')), findsNothing);
      expect(events(), [opened]);
      expect(clipboard, isNull);
    });

    testWidgets('Copy link copies the link and says so', (tester) async {
      await open(tester);
      await choose(tester, 'copy');
      expect(clipboard, lostLink.toString());
      expect(find.text('Link copied'), findsOneWidget);
      expect(events(), [opened, selected('copy'), shared('copy')]);
    });

    testWidgets('Telegram opens the share address with the text and link',
        (tester) async {
      await open(tester);
      await choose(tester, 'telegram');
      expect(launched,
          [telegramShareUri(lostLink, 'Rex is lost. Help find them:')]);
      expect(launched.single.queryParameters,
          {'url': lostLink.toString(), 'text': 'Rex is lost. Help find them'});
      expect(clipboard, isNull);
      expect(events(), [opened, selected('telegram'), shared('telegram')]);
    });

    testWidgets('WhatsApp opens wa.me with the text and the link',
        (tester) async {
      await open(tester);
      await choose(tester, 'whatsapp');
      expect(
          launched.single.toString(),
          'https://wa.me/?text='
          '${Uri.encodeComponent('Rex is lost. Help find them: $lostLink')}');
      expect(events(), [opened, selected('whatsapp'), shared('whatsapp')]);
    });

    testWidgets('a messenger that does not open copies the link instead',
        (tester) async {
      await open(tester, launcherResult: false);
      await choose(tester, 'whatsapp');
      expect(launched, hasLength(1));
      expect(clipboard, lostLink.toString());
      expect(find.text('Link copied'), findsOneWidget);
      expect(events(), [opened, selected('whatsapp'), shared('copy')]);
    });

    testWidgets('a launcher error copies the link too', (tester) async {
      await open(tester, launcherResult: Exception('no app'));
      await choose(tester, 'telegram');
      expect(clipboard, lostLink.toString());
      expect(find.text('Link copied'), findsOneWidget);
      expect(events(), [opened, selected('telegram'), shared('copy')]);
    });

    testWidgets('More opens the system sheet with text and link',
        (tester) async {
      await open(tester);
      await choose(tester, 'system');
      expect(systemShared, ['Rex is lost. Help find them: $lostLink']);
      expect(events(), [opened, selected('system'), shared('system')]);
    });

    testWidgets('More without a system sheet copies the link', (tester) async {
      await open(tester, sheetAvailable: false);
      await choose(tester, 'system');
      expect(clipboard, lostLink.toString());
      expect(find.text('Link copied'), findsOneWidget);
      expect(events(), [opened, selected('system'), shared('copy')]);
    });

    testWidgets('Instagram Story is hidden when Instagram is not installed',
        (tester) async {
      await open(tester, instagram: _FakeInstagram(available: false));
      expect(find.byKey(const ValueKey('share-sheet:instagram_story')),
          findsNothing);
      expect(
          find.byKey(const ValueKey('share-sheet:telegram')), findsOneWidget);
    });

    testWidgets('Instagram Story comes first and sends the story card',
        (tester) async {
      final instagram = _FakeInstagram(available: true);
      final cards = <(StoryCardData, String?)>[];
      await open(tester, instagram: instagram, composer: (data, photo) async {
        cards.add((data, photo));
        return Uint8List.fromList([1, 2, 3]);
      });
      expect(find.text('Instagram Story'), findsOneWidget);
      expect(
        tester
            .getTopLeft(
                find.byKey(const ValueKey('share-sheet:instagram_story')))
            .dy,
        lessThan(tester
            .getTopLeft(find.byKey(const ValueKey('share-sheet:telegram')))
            .dy),
      );
      await choose(tester, 'instagram_story');
      final (card, photo) = cards.single;
      expect(card.headline, 'Rex');
      expect(card.caption, 'Help find them');
      expect(card.linkLabel, 'mushukistan.uz/lost-pets/pet-1');
      expect(photo, 'https://media.example/pet.jpg');
      expect(instagram.sent.single, [1, 2, 3]);
      expect(clipboard, isNull);
      expect(events(), [
        opened,
        selected('instagram_story'),
        shared('instagram_story'),
      ]);
    });

    testWidgets('Instagram that does not open copies the link instead',
        (tester) async {
      await open(tester,
          instagram: _FakeInstagram(available: true, opens: false),
          composer: (_, __) async => Uint8List(1));
      await choose(tester, 'instagram_story');
      expect(clipboard, lostLink.toString());
      expect(events(), [opened, selected('instagram_story'), shared('copy')]);
    });
  });

  group('InstagramStoryShare', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('mushukistan/share');
    late List<MethodCall> calls;
    late bool installed;

    setUp(() {
      calls = [];
      installed = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'isInstagramInstalled' => installed,
          'shareInstagramStory' => true,
          _ => null,
        };
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    InstagramStoryShare share({
      bool enabled = true,
      String appId = '123456',
      bool android = true,
      Directory? cache,
    }) =>
        InstagramStoryShare(
          config: InstagramStoryConfig(
              enabled: enabled, appId: appId, android: android),
          cacheDirectory: cache == null ? null : () async => cache,
        );

    test('is offered only on Android with the flag, the App ID and Instagram',
        () async {
      expect(await share().isAvailable(), isTrue);
      expect(await share(enabled: false).isAvailable(), isFalse);
      expect(await share(appId: '').isAvailable(), isFalse);
      // The web build (and any other platform) never offers it.
      expect(await share(android: false).isAvailable(), isFalse);
      // Only the configured case asked the platform.
      expect(calls.map((c) => c.method), ['isInstagramInstalled']);
      installed = false;
      expect(await share().isAvailable(), isFalse);
    });

    test('the build default is off', () {
      expect(InstagramStoryConfig.fromBuild().configured, isFalse);
    });

    test('writes the card to the cache and passes the path and App ID',
        () async {
      final cache = await Directory.systemTemp.createTemp('share_test');
      addTearDown(() => cache.delete(recursive: true));
      final png = Uint8List.fromList([137, 80, 78, 71]);
      expect(await share(cache: cache).share(png), isTrue);
      final call = calls.single;
      expect(call.method, 'shareInstagramStory');
      final path = (call.arguments as Map)['path'] as String;
      expect((call.arguments as Map)['appId'], '123456');
      expect(path, startsWith('${cache.path}/share/'));
      expect(await File(path).readAsBytes(), png);
    });

    test('an unconfigured build never calls the platform', () async {
      expect(await share(enabled: false).share(Uint8List(1)), isFalse);
      expect(calls, isEmpty);
    });
  });

  testWidgets('the story card renders at 1080×1920 without the network',
      (tester) async {
    await tester.runAsync(() async {
      Future<ui.Image> solid(int width, int height, Color color) {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
          Paint()..color = color,
        );
        return recorder.endRecording().toImage(width, height);
      }

      const data = StoryCardData(
        headline: 'A very long pet name that does not fit on one line at all',
        caption: 'Help find them',
        linkLabel:
            'mushukistan.uz/lost-pets/8c1f2a3b-0000-4000-8000-000000000000',
        accent: Color(0xFFD92D20),
      );
      final photo = await solid(800, 600, const Color(0xFF336699));
      final logo = await solid(64, 64, const Color(0xFF014032));
      for (final (photo, logo) in [
        (photo, logo),
        (null, logo),
        (null, null),
      ]) {
        final png = await renderStoryCardPng(data, photo: photo, logo: logo);
        expect(png.sublist(0, 4), [137, 80, 78, 71]);
        final codec = await ui.instantiateImageCodec(png);
        final frame = await codec.getNextFrame();
        expect((frame.image.width, frame.image.height), (1080, 1920));
        frame.image.dispose();
        codec.dispose();
      }
      photo.dispose();
      logo.dispose();
    });
  });
}
