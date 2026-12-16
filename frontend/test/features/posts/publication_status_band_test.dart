// The serious-mode status band keeps one line and one height: the long
// Uzbek word «MUSHUKKA YORDAM KERAK» used to wrap and grow the band at 390 dp.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/features/posts/presentation/widgets/publication_detail_parts.dart';

Future<double> _bandHeight(WidgetTester tester, String label,
    {double width = 390, double scale = 1}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    builder: (context, page) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: page!,
    ),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: PublicationStatusBand(
          status: AppStatus.help,
          icon: Icons.warning_amber_rounded,
          label: label,
          createdAt: DateTime.utc(2026, 12, 15),
        ),
      ),
    ),
  ));
  await tester.pump();
  expect(tester.takeException(), isNull);
  return tester
      .getSize(find.byKey(const ValueKey('publication-status-band')))
      .height;
}

void main() {
  setUpAll(() async {
    await (FontLoader('Onest')
          ..addFont(rootBundle.load('assets/fonts/Onest.ttf')))
        .load();
    await (FontLoader('Nunito')
          ..addFont(rootBundle.load('assets/fonts/Nunito.ttf')))
        .load();
  });

  testWidgets('a long status word stays on one line at 390 dp',
      (tester) async {
    final short = await _bandHeight(tester, 'Lost');
    final long = await _bandHeight(tester, 'Mushukka yordam kerak');
    expect(long, short);
    final word = tester.widget<Text>(find.text('MUSHUKKA YORDAM KERAK'));
    expect(word.maxLines, 1);
    // Shrunk only a little: still readable.
    final shown = tester.getRect(find.text('MUSHUKKA YORDAM KERAK')).height;
    expect(shown, greaterThan(14));
  });

  testWidgets('the band keeps its height at 320 dp and large text',
      (tester) async {
    final short = await _bandHeight(tester, 'Lost', width: 320, scale: 1.3);
    final long = await _bandHeight(tester, 'Mushukka yordam kerak',
        width: 320, scale: 1.3);
    expect(long, short);
  });
}
