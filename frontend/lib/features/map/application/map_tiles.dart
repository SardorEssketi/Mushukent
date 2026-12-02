import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/retry.dart';
import 'package:latlong2/latlong.dart';


/// Base URL of the self-rendered basemap (style + label set), without the
/// `/{z}/{x}/{y}.webp` part. A build-time setting: another label set or a
/// dated rebuild prefix is a change to this value only.
const String mapTileBaseUrl = String.fromEnvironment(
  'MUSHUKISTAN_TILE_BASE_URL',
  defaultValue: 'https://tiles.mushukistan.uz/bright-ru-v2',
);

/// Used per tile, and only when our tile host fails with a network error, a
/// 5xx or a timeout (see [CoverageAwareTileClient]). Never for a 404.
const String osmFallbackUrlTemplate =
    'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

const String mapTileUserAgentPackageName = 'mushukistan_frontend';

/// Zoom levels the tile set is rendered for. The maps allow zoom 18, which
/// shows z17 tiles scaled up.
const int mapTileMinNativeZoom = 10;
const int mapTileMaxNativeZoom = 17;

/// The area the tile set covers (rendered with a margin of 1-2 tiles beyond
/// it). Every map's camera must stay inside it; tiles entirely outside it
/// are never requested.
final LatLngBounds mapTileCoverage = LatLngBounds(
  const LatLng(41.1800, 69.0500),
  const LatLng(41.4300, 69.4700),
);

/// How long a tile request may wait for response headers before the tile
/// falls back to OpenStreetMap. `flutter_test_config` sets it to null (no
/// timer) so widget tests of whole map screens leave no pending timers.
@visibleForTesting
Duration? debugMapTileRequestTimeout = const Duration(seconds: 8);

/// The URL template for [baseUrl] (`.../{z}/{x}/{y}.webp`).
String mapTileUrlTemplate([String baseUrl = mapTileBaseUrl]) {
  final base = baseUrl.endsWith('/')
      ? baseUrl.substring(0, baseUrl.length - 1)
      : baseUrl;
  return '$base/{z}/{x}/{y}.webp';
}

/// Decides which failures of our tile host may fall back to OpenStreetMap.
///
/// flutter_map's `fallbackUrl` is used after any failure, a 404 included. A
/// 404 (or any other 4xx) from our host means "outside coverage or missing",
/// which must never send traffic to tile.openstreetmap.org. This client turns
/// such a response into [http.RequestAbortedException]: flutter_map treats
/// that as a planned abort and shows a transparent tile, without fallback and
/// without caching. Network errors and 5xx pass through, and a response that
/// takes longer than [timeout] throws [TimeoutException]; flutter_map then
/// loads that one tile from the fallback URL. Requests to other hosts (the
/// fallback itself) pass through unchanged.
class CoverageAwareTileClient extends http.BaseClient {
  CoverageAwareTileClient({
    required this.tileHost,
    http.Client? inner,
    this.timeout,
  }) : _inner = inner ?? RetryClient(http.Client());

  final String tileHost;
  final Duration? timeout;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final pending = _inner.send(request);
    final limit = timeout;
    final response = limit == null ? await pending : await pending.timeout(limit);
    final status = response.statusCode;
    if (request.url.host == tileHost && status >= 400 && status < 500) {
      unawaited(response.stream.drain<void>().then((_) {}, onError: (_) {}));
      throw http.RequestAbortedException(request.url);
    }
    return response;
  }

  @override
  void close() => _inner.close();
}

/// One long-lived client for every map's tile layer (flutter_map does not
/// close a client it did not create).
final http.Client mapTileHttpClient = CoverageAwareTileClient(
  tileHost: Uri.parse(mapTileBaseUrl).host,
  timeout: debugMapTileRequestTimeout,
);

/// The basemap layer of every map in the app.
TileLayer buildMapTileLayer({
  String baseUrl = mapTileBaseUrl,
  http.Client? httpClient,
  @visibleForTesting MapCachingProvider? cachingProvider,
}) {
  return TileLayer(
    urlTemplate: mapTileUrlTemplate(baseUrl),
    fallbackUrl: osmFallbackUrlTemplate,
    userAgentPackageName: mapTileUserAgentPackageName,
    minNativeZoom: mapTileMinNativeZoom,
    maxNativeZoom: mapTileMaxNativeZoom,
    tileBounds: mapTileCoverage,
    // Tiles from the disk or browser cache appear at once; the default fade
    // made cached tiles look as if they were downloading.
    tileDisplay: const TileDisplay.instantaneous(),
    tileProvider: NetworkTileProvider(
      httpClient: httpClient ?? mapTileHttpClient,
      silenceExceptions: true,
      attemptDecodeOfHttpErrorResponses: false,
      cachingProvider: cachingProvider,
    ),
  );
}

/// Bounds of the two location pickers (narrower in the east than the main
/// map); inside [mapTileCoverage].
final LatLngBounds mapPickerBounds = LatLngBounds(
  const LatLng(41.1800, 69.0500),
  const LatLng(41.4300, 69.4200),
);

/// Whether [bounds] lies inside the tile coverage.
bool isInsideMapTileCoverage(LatLngBounds bounds) =>
    bounds.south >= mapTileCoverage.south &&
    bounds.north <= mapTileCoverage.north &&
    bounds.west >= mapTileCoverage.west &&
    bounds.east <= mapTileCoverage.east;
