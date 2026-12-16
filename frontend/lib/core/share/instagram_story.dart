import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../widgets/app_remote_image.dart';
import 'story_card.dart';

/// Whether this build may offer "Instagram Story": Android only, and only when the build turned
/// it on and supplied the Facebook App ID Instagram requires as `source_application`:
///
/// `--dart-define=ENABLE_INSTAGRAM_STORY=true --dart-define=INSTAGRAM_FACEBOOK_APP_ID=<id>`
///
/// Both are off by default; the ID is not kept in the repository.
class InstagramStoryConfig {
  const InstagramStoryConfig({
    required this.enabled,
    required this.appId,
    required this.android,
  });

  factory InstagramStoryConfig.fromBuild() => InstagramStoryConfig(
        enabled: const bool.fromEnvironment('ENABLE_INSTAGRAM_STORY'),
        appId: const String.fromEnvironment('INSTAGRAM_FACEBOOK_APP_ID').trim(),
        android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
      );

  final bool enabled;
  final String appId;
  final bool android;

  bool get configured => enabled && android && appId.isNotEmpty;
}

/// Sends a story card to Instagram through the `mushukistan/share` channel (MainActivity):
/// `isInstagramInstalled`, and `shareInstagramStory` with a PNG in the app's cache.
class InstagramStoryShare {
  InstagramStoryShare({
    required this.config,
    MethodChannel channel = const MethodChannel('mushukistan/share'),
    Future<Directory> Function()? cacheDirectory,
  })  : _channel = channel,
        _cacheDirectory = cacheDirectory ?? getTemporaryDirectory;

  final InstagramStoryConfig config;
  final MethodChannel _channel;
  final Future<Directory> Function() _cacheDirectory;

  /// True when the option can be shown: configured, and Instagram is installed.
  Future<bool> isAvailable() async {
    if (!config.configured) return false;
    try {
      return await _channel.invokeMethod<bool>('isInstagramInstalled') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Writes [png] to the cache and opens Instagram's story editor with it. False when
  /// Instagram could not be opened.
  Future<bool> share(Uint8List png) async {
    if (!config.configured) return false;
    final directory = Directory('${(await _cacheDirectory()).path}/share');
    await directory.create(recursive: true);
    final file = File('${directory.path}/instagram_story.png');
    await file.writeAsBytes(png, flush: true);
    return await _channel.invokeMethod<bool>('shareInstagramStory', {
          'path': file.path,
          'appId': config.appId,
        }) ??
        false;
  }
}

final instagramStoryShareProvider = Provider<InstagramStoryShare>(
  (ref) => InstagramStoryShare(config: InstagramStoryConfig.fromBuild()),
);

/// Builds the story card's PNG: loads the photo (when there is one and it arrives in time) and
/// the bundled logo, then draws [renderStoryCard]. Replaced in tests.
typedef StoryCardComposer = Future<Uint8List> Function(
    StoryCardData data, String? photoUrl);

final storyCardComposerProvider =
    Provider<StoryCardComposer>((ref) => composeStoryCard);

Future<Uint8List> composeStoryCard(StoryCardData data, String? photoUrl) async {
  final photo = photoUrl == null
      ? null
      : await _loadImage(appRemoteImageProvider(
          photoUrl,
          logicalSize: storyCardSize,
          fit: BoxFit.cover,
        ));
  final logo = await _loadLogo();
  try {
    return await renderStoryCardPng(data, photo: photo, logo: logo);
  } finally {
    photo?.dispose();
    logo?.dispose();
  }
}

Future<ui.Image?> _loadLogo() async {
  try {
    final bytes = await rootBundle.load('assets/app_icon.png');
    final codec = await ui.instantiateImageCodec(
      bytes.buffer.asUint8List(),
      targetWidth: 256,
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  } catch (_) {
    return null;
  }
}

/// The decoded image of [provider], or null on an error or after [timeout] (the card is then
/// drawn without the photo).
Future<ui.Image?> _loadImage(
  ImageProvider provider, {
  Duration timeout = const Duration(seconds: 10),
}) {
  final completer = Completer<ui.Image?>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  void finish(ui.Image? image) {
    stream.removeListener(listener);
    if (completer.isCompleted) {
      image?.dispose();
    } else {
      completer.complete(image);
    }
  }

  listener = ImageStreamListener(
    (info, _) {
      final image = info.image.clone();
      info.dispose();
      finish(image);
    },
    onError: (_, __) => finish(null),
  );
  stream.addListener(listener);
  return completer.future.timeout(timeout, onTimeout: () {
    stream.removeListener(listener);
    return null;
  });
}
