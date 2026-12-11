import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/main.dart';

void main() {
  testWidgets('fatal startup failure renders a controlled surface',
      (tester) async {
    await tester.pumpWidget(const StartupFailureApp.unexpected());

    expect(find.byType(Scaffold), findsOneWidget);
    expect(
      find.text('Mushukistan could not start. Please try again.'),
      findsOneWidget,
    );
  });

  test('web shell covers bootstrap and first-frame failures', () {
    final index = File('web/index.html').readAsStringSync();
    final bootstrap = File('web/flutter_bootstrap.js').readAsStringSync();

    expect(index, contains('id="flutter-startup"'));
    expect(index, contains('This is taking longer than expected.'));
    expect(index, contains('flutter_bootstrap.js" defer'));
    expect(bootstrap, contains('{{flutter_js}}'));
    expect(bootstrap, contains('{{flutter_build_config}}'));
    expect(bootstrap, contains('flutter-first-frame'));
    expect(bootstrap, contains('retireLegacyFlutterServiceWorker'));
    expect(bootstrap, contains('startFlutter().catch(showFailure)'));
    expect(bootstrap, isNot(contains('serviceWorkerSettings:')));
    // The loading screen speaks Russian, Uzbek or English, not English only.
    expect(index, contains('id="flutter-startup-slow"'));
    expect(index, contains('id="flutter-startup-retry"'));
    expect(bootstrap, contains('Загрузка идёт дольше обычного.'));
    expect(bootstrap, contains('Yuklash odatdagidan uzoq davom etmoqda.'));
    expect(bootstrap, contains('setText("flutter-startup-retry", text.retry)'));
  });

  test('production cache rules keep executable generations compatible', () {
    final nginx =
        File('../infrastructure/nginx/default.conf').readAsStringSync();

    expect(nginx, contains('location = /main.dart.js'));
    expect(nginx, contains('location = /flutter_bootstrap.js'));
    expect(nginx, contains('location ^~ /canvaskit/'));
    expect(
      nginx,
      contains('/index.html "no-store, no-cache, must-revalidate, max-age=0"'),
    );
    expect(
      nginx,
      contains(
        'add_header Cache-Control \$frontend_cache_control always;',
      ),
    );
    expect(nginx, contains('add_header Content-Security-Policy'));
    expect(nginx, contains("connect-src 'self' blob:"));
    final connectSrc = RegExp(r'connect-src ([^;]+);').firstMatch(nginx)!.group(1)!;
    // Self-hosted basemap, plus OpenStreetMap for the per-tile fallback.
    expect(connectSrc.split(' '), containsAll(<String>[
      'https://tiles.mushukistan.uz',
      'https://tile.openstreetmap.org',
    ]));
  });
}
