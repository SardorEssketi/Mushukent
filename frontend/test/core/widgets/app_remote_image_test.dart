import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/widgets/app_network_image_io.dart';
import 'package:mushukistan_frontend/core/widgets/app_remote_image.dart';

/// The address behind an [AppRemoteImage] provider (unwrapping the decode-size wrapper).
String _url(ImageProvider<Object> provider) {
  final inner = provider is ResizeImage ? provider.imageProvider : provider;
  return switch (inner) {
    NetworkImage(:final url) => url,
    DiskCachedNetworkImage(:final url) => url,
    _ => throw StateError('unexpected provider $inner'),
  };
}

void main() {
  group('decode size and placeholder', _decodeSizeTests);
  group('disk cache', _diskCacheTests);

  test('retry URL preserves query values and fragment for app media', () {
    const original =
        'https://media.mushukistan.uz/posts/a.jpg?tag=one&tag=two&token=a%2Bb#preview';
    final retry = retryUrlForAppMedia(original)!;
    final uri = Uri.parse(retry);

    expect(
        retry,
        startsWith('https://media.mushukistan.uz/posts/a.jpg?'
            'tag=one&tag=two&token=a%2Bb&_retry='));
    expect(uri.queryParametersAll['tag'], ['one', 'two']);
    expect(uri.fragment, 'preview');
  });

  test('third-party and lookalike hosts never get a retry URL', () {
    expect(retryUrlForAppMedia('https://example.com/cat.jpg'), isNull);
    expect(retryUrlForAppMedia('https://media.mushukistan.uz.evil.com/a.jpg'),
        isNull);
    expect(retryUrlForAppMedia('https://mushukistan.uz/media/a.jpg'), isNull);
  });

  testWidgets('retry image has only a terminal fallback', (tester) async {
    const original = 'https://media.mushukistan.uz/posts/a.jpg';
    await tester.pumpWidget(const MaterialApp(
      home: AppRemoteImage(
        original,
        errorBuilder: _fallback,
      ),
    ));

    final firstImage = tester.widget<Image>(find.byType(Image).first);
    expect(_url(firstImage.image), original);
    final retryImage = firstImage.errorBuilder!(
      tester.element(find.byType(Image).first),
      Exception('cached failure'),
      StackTrace.empty,
    ) as Image;
    expect(_url(retryImage.image),
        contains('media.mushukistan.uz/posts/a.jpg?_retry='));
    expect(
      retryImage.errorBuilder!(
        tester.element(find.byType(Image).first),
        Exception('retry failure'),
        StackTrace.empty,
      ),
      isA<Icon>(),
    );
  });

  testWidgets('third-party failure has no cache-busting retry', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AppRemoteImage(
        'https://example.com/cat.jpg',
        errorBuilder: _fallback,
      ),
    ));

    final firstImage = tester.widget<Image>(find.byType(Image).first);
    expect(
      firstImage.errorBuilder!(
        tester.element(find.byType(Image).first),
        Exception('external failure'),
        StackTrace.empty,
      ),
      isA<Icon>(),
    );
  });
}

void _decodeSizeTests() {
  test('a contained image is decoded to fit its box in physical pixels', () {
    expect(
      remoteImageDecodeSize(
          logicalWidth: 390,
          logicalHeight: 351,
          fit: BoxFit.contain,
          devicePixelRatio: 3),
      (width: 1170, height: 1053),
    );
    // Unbounded height (a photo in a column): only the width limits it.
    expect(
      remoteImageDecodeSize(
          logicalWidth: 360,
          logicalHeight: double.infinity,
          fit: BoxFit.contain,
          devicePixelRatio: 2),
      (width: 720, height: null),
    );
    expect(
      remoteImageDecodeSize(
          logicalWidth: null,
          logicalHeight: null,
          fit: BoxFit.contain,
          devicePixelRatio: 2),
      isNull,
    );
  });

  test('a cropped image keeps enough pixels for its short side', () {
    // A 36 px avatar at 3x: a 2:1 photo still covers 108 px on its short side.
    expect(
      remoteImageDecodeSize(
          logicalWidth: 36,
          logicalHeight: 36,
          fit: BoxFit.cover,
          devicePixelRatio: 3),
      (width: 216, height: 216),
    );
  });

  testWidgets('an avatar is decoded at its size, not the original size',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Center(
        child: AppRemoteImage(
          'https://example.com/avatar.jpg',
          width: 36,
          height: 36,
          fit: BoxFit.cover,
          errorBuilder: _fallback,
        ),
      ),
    ));
    final image = tester.widget<Image>(find.byType(Image).first);
    final resize = image.image as ResizeImage;
    expect(resize.policy, ResizeImagePolicy.fit);
    expect(resize.width, lessThanOrEqualTo(36 * 3 * 2));
    expect(_url(resize), 'https://example.com/avatar.jpg');
  });

  testWidgets('a quiet placeholder fills the box while the image loads',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Center(
        child: AppRemoteImage(
          'https://example.com/slow.jpg',
          width: 64,
          height: 64,
          fit: BoxFit.cover,
          errorBuilder: _fallback,
        ),
      ),
    ));
    final placeholder = find.byKey(const ValueKey('app-remote-image-loading'));
    expect(placeholder, findsOneWidget);
    expect(tester.getSize(placeholder), const Size(64, 64));
  });
}

void _diskCacheTests() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('app_images_test');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('saved bytes are read back for the same address only', () async {
    final cache = AppImageDiskCache(baseDirectory: () async => root);
    final bytes = Uint8List.fromList(List.generate(64, (i) => i));
    await cache.write('https://media.example/a.jpg', bytes);
    expect(await cache.read('https://media.example/a.jpg'), bytes);
    expect(await cache.read('https://media.example/b.jpg'), isNull);
    await cache.remove('https://media.example/a.jpg');
    expect(await cache.read('https://media.example/a.jpg'), isNull);
  });

  test('the oldest files are deleted when the cache is over its limit',
      () async {
    final cache = AppImageDiskCache(
      baseDirectory: () async => root,
      maxBytes: 300,
      trimToBytes: 200,
    );
    final start = DateTime(2026, 12, 1);
    for (var i = 0; i < 4; i++) {
      final url = 'https://media.example/$i.jpg';
      await cache.write(url, Uint8List(100));
      await (await cache.fileFor(url))!
          .setLastModified(start.add(Duration(minutes: i)));
    }
    await cache.trim();
    expect(await cache.read('https://media.example/0.jpg'), isNull);
    expect(await cache.read('https://media.example/1.jpg'), isNull);
    expect(await cache.read('https://media.example/2.jpg'), isNotNull);
    expect(await cache.read('https://media.example/3.jpg'), isNotNull);
  });

  test('no usable directory: nothing is cached and nothing fails', () async {
    final cache = AppImageDiskCache(
        baseDirectory: () async => throw const FileSystemException('none'));
    await cache.write('https://media.example/a.jpg', Uint8List(10));
    expect(await cache.read('https://media.example/a.jpg'), isNull);
  });

  test('widget tests keep the plain network image', () {
    expect(appNetworkImage('https://media.example/a.jpg'), isA<NetworkImage>());
    expect(appNetworkImage('invalid:'), isA<NetworkImage>());
  });
}

Widget _fallback(BuildContext context, Object error, StackTrace? stackTrace) =>
    const Icon(Icons.broken_image_outlined);
