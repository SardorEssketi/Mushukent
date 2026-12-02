import 'dart:async';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mushukistan_frontend/features/map/application/map_tiles.dart';
import 'package:mushukistan_frontend/features/map/application/map_viewport.dart';

// Fixtures: one of our own WebP tiles (bright-ru z14, rendered from
// OpenStreetMap data, © OpenStreetMap contributors / © OpenMapTiles) and one
// 256-px PNG standing in for an OpenStreetMap fallback tile.
final _webpTile = File('test/fixtures/tiles/bright-ru-256.webp').readAsBytesSync();
final _pngTile = File('test/fixtures/tiles/fallback-256.png').readAsBytesSync();

const _host = 'tiles.test';
const _base = 'https://$_host/bright-ru';
const _coords = TileCoordinates(11338, 6124, 14);
final _ourUrl = Uri.parse('$_base/14/11338/6124.webp');
final _osmUrl = Uri.parse('https://tile.openstreetmap.org/14/11338/6124.png');

http.StreamedResponse _streamed(int status, [List<int> body = const []]) =>
    http.StreamedResponse(Stream.value(body), status);

/// Inner client that answers by URL and records every request.
class _Recorder extends http.BaseClient {
  _Recorder(this.answer);

  final Future<http.StreamedResponse> Function(Uri url) answer;
  final requests = <Uri>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request.url);
    return answer(request.url);
  }
}

Future<ImageInfo> _resolve(ImageProvider provider) {
  final done = Completer<ImageInfo>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info);
      stream.removeListener(listener);
    },
    onError: (error, stack) {
      if (!done.isCompleted) done.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  return done.future;
}

/// Loads one tile through flutter_map's real NetworkTileProvider and image
/// decoding, with our client in front of [inner].
Future<ImageInfo> _loadTile(
  WidgetTester tester,
  http.Client inner, {
  Duration? timeout,
}) async {
  PaintingBinding.instance.imageCache.clear();
  final layer = buildMapTileLayer(
    baseUrl: _base,
    httpClient: CoverageAwareTileClient(
      tileHost: _host,
      inner: inner,
      timeout: timeout,
    ),
    cachingProvider: const DisabledMapCachingProvider(),
  );
  final provider = layer.tileProvider.getImageWithCancelLoadingSupport(
    _coords,
    layer,
    Completer<void>().future,
  );
  return (await tester.runAsync(() => _resolve(provider)))!;
}

void main() {
  group('CoverageAwareTileClient', () {
    Future<http.StreamedResponse> send(
      int status, {
      String host = _host,
    }) {
      final client = CoverageAwareTileClient(
        tileHost: _host,
        inner: MockClient((_) async => http.Response('', status)),
      );
      return client.send(http.Request('GET', Uri.https(host, '/bright-ru/1/1/1.webp')));
    }

    test('passes 200 and 304 from our host through', () async {
      expect((await send(200)).statusCode, 200);
      expect((await send(304)).statusCode, 304);
    });

    for (final status in [400, 403, 404, 429]) {
      test('turns $status from our host into a planned abort (no fallback)',
          () {
        expect(send(status), throwsA(isA<http.RequestAbortedException>()));
      });
    }

    for (final status in [500, 502, 503]) {
      test('passes $status through, so flutter_map falls back', () async {
        expect((await send(status)).statusCode, status);
      });
    }

    test('leaves other hosts (the fallback) untouched, 404 included', () async {
      expect((await send(404, host: 'tile.openstreetmap.org')).statusCode, 404);
    });

    test('lets network errors propagate as ordinary errors', () {
      final client = CoverageAwareTileClient(
        tileHost: _host,
        inner: MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(
        client.send(http.Request('GET', _ourUrl)),
        throwsA(
          allOf(
            isA<http.ClientException>(),
            isNot(isA<http.RequestAbortedException>()),
          ),
        ),
      );
    });

    test('throws TimeoutException when headers do not arrive in time', () {
      final client = CoverageAwareTileClient(
        tileHost: _host,
        inner: _Recorder((_) => Completer<http.StreamedResponse>().future),
        timeout: const Duration(milliseconds: 20),
      );
      expect(
        client.send(http.Request('GET', _ourUrl)),
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  group('buildMapTileLayer', () {
    test('points at the self-hosted WebP set by default', () {
      expect(mapTileBaseUrl, 'https://tiles.mushukistan.uz/bright-ru-v2');
      expect(mapTileUrlTemplate(),
          'https://tiles.mushukistan.uz/bright-ru-v2/{z}/{x}/{y}.webp');
      expect(mapTileUrlTemplate('https://example.test/bright-latin/'),
          'https://example.test/bright-latin/{z}/{x}/{y}.webp');
    });

    test('uses the coverage, zoom range, fallback and no fade-in', () {
      final layer = buildMapTileLayer();
      expect(layer.urlTemplate, mapTileUrlTemplate());
      expect(layer.fallbackUrl,
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
      expect(layer.minNativeZoom, 10);
      expect(layer.maxNativeZoom, 17);
      expect(layer.tileBounds, mapTileCoverage);
      expect(layer.tileDisplay, const TileDisplay.instantaneous());
      final provider = layer.tileProvider as NetworkTileProvider;
      expect(provider.silenceExceptions, isTrue);
      expect(provider.attemptDecodeOfHttpErrorResponses, isFalse);
      expect(provider.headers['User-Agent'],
          'flutter_map (mushukistan_frontend)');
    });
  });

  group('coverage', () {
    test('matches the rendered tile set (scripts/tiles render area)', () {
      expect(mapTileCoverage.south, 41.18);
      expect(mapTileCoverage.west, 69.05);
      expect(mapTileCoverage.north, 41.43);
      expect(mapTileCoverage.east, 69.47);
    });

    test('every map camera stays inside the tile coverage', () {
      expect(isInsideMapTileCoverage(tashkentMapBounds), isTrue);
      expect(isInsideMapTileCoverage(mapPickerBounds), isTrue);
    });

    test('no map zooms out below the rendered zoom range', () {
      final screens = [
        'lib/features/map/presentation/screens/map_screen.dart',
        'lib/features/add_observation/presentation/screens/'
            'add_observation_location_screen.dart',
        'lib/features/lost_pets/presentation/screens/lost_pet_create_screen.dart',
      ];
      for (final path in screens) {
        final source = File(path).readAsStringSync();
        final minZooms = RegExp(r'minZoom: (\d+(?:\.\d+)?)')
            .allMatches(source)
            .map((m) => double.parse(m.group(1)!))
            .toList();
        expect(minZooms, isNotEmpty, reason: path);
        for (final zoom in minZooms) {
          expect(zoom, greaterThanOrEqualTo(mapTileMinNativeZoom), reason: path);
        }
      }
    });
  });

  group('through flutter_map (real decoding)', () {
    testWidgets('a WebP tile from our host decodes (engine WebP codec)',
        (tester) async {
      final inner = _Recorder((_) async => _streamed(200, _webpTile));
      final info = await _loadTile(tester, inner);
      expect(info.image.width, 256);
      expect(info.image.height, 256);
      expect(inner.requests, [_ourUrl]);
    });

    testWidgets('a 404 gives a transparent tile and never asks OpenStreetMap',
        (tester) async {
      final inner = _Recorder((_) async => _streamed(404));
      final info = await _loadTile(tester, inner);
      expect(info.image.width, 1, reason: 'flutter_map transparent tile');
      expect(inner.requests, [_ourUrl]);
    });

    testWidgets('a 503 loads exactly that tile from OpenStreetMap (PNG)',
        (tester) async {
      final inner = _Recorder((url) async =>
          url.host == _host ? _streamed(503) : _streamed(200, _pngTile));
      final info = await _loadTile(tester, inner);
      expect(info.image.width, 256);
      expect(inner.requests, [_ourUrl, _osmUrl]);
    });

    testWidgets('a network error falls back to OpenStreetMap', (tester) async {
      final inner = _Recorder((url) async => url.host == _host
          ? throw http.ClientException('offline', url)
          : _streamed(200, _pngTile));
      final info = await _loadTile(tester, inner);
      expect(info.image.width, 256);
      expect(inner.requests, [_ourUrl, _osmUrl]);
    });

    testWidgets('a timeout falls back to OpenStreetMap', (tester) async {
      final inner = _Recorder((url) => url.host == _host
          ? Completer<http.StreamedResponse>().future
          : Future.value(_streamed(200, _pngTile)));
      final info = await _loadTile(
        tester,
        inner,
        timeout: const Duration(milliseconds: 50),
      );
      expect(info.image.width, 256);
      expect(inner.requests, [_ourUrl, _osmUrl]);
    });

    testWidgets('a failing fallback ends in a transparent tile, not an error',
        (tester) async {
      final inner = _Recorder((_) async => _streamed(503));
      final info = await _loadTile(tester, inner);
      expect(info.image.width, 1);
      expect(inner.requests, [_ourUrl, _osmUrl]);
    });
  });
}
