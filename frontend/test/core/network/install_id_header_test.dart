import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/network/api_client.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final headers = <String, Map<String, dynamic>>{};

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    headers[options.path] = Map.of(options.headers);
    return ResponseBody.fromString(jsonEncode({}), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const installId = '3f1c2b8e-9d4a-4c1e-8b7a-2e5f6a7b8c9d';

  Dio dio(_RecordingAdapter adapter, Future<String?> Function() id) =>
      Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
        ..httpClientAdapter = adapter
        ..interceptors.add(InstallIdHeader(id));

  test('only the session-creating auth routes carry the install id', () async {
    final adapter = _RecordingAdapter();
    final client = dio(adapter, () async => installId);
    for (final path in [
      'auth/login',
      'auth/google',
      'auth/register',
      'auth/verify-email',
      'auth/refresh',
      'posts',
      'analytics/events',
    ]) {
      await client.post<Object?>(path);
    }
    final carrying = adapter.headers.entries
        .where((entry) => entry.value['X-Install-Id'] == installId)
        .map((entry) => entry.key)
        .toSet();
    expect(carrying, InstallIdHeader.routes);
  });

  test('a failing install id store never blocks sign-in', () async {
    final adapter = _RecordingAdapter();
    final client = dio(adapter, () async => throw StateError('no storage'));
    final response = await client.post<Object?>('auth/login');
    expect(response.statusCode, 200);
    expect(adapter.headers['auth/login'], isNot(contains('X-Install-Id')));
  });
}
