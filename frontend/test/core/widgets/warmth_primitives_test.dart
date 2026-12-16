import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/widgets/app_mascot.dart';
import 'package:mushukistan_frontend/core/widgets/cat_head.dart';
import 'package:mushukistan_frontend/core/widgets/serious_mode.dart';
import 'package:mushukistan_frontend/core/widgets/sticker.dart';

double _luminance(Color c) => c.computeLuminance();

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('cat head', () {
    test('the head fills its box and keeps two ears above the body', () {
      final path = CatHeadGeometry.head(const Rect.fromLTWH(0, 0, 60, 48));
      final bounds = path.getBounds();
      expect(bounds.left, closeTo(0, 0.01));
      expect(bounds.right, closeTo(60, 0.01));
      expect(bounds.bottom, closeTo(48, 0.01));
      // Ear tips are near the top; the middle of the top edge is lower.
      expect(path.contains(const Offset(6, 3)), isTrue);
      expect(path.contains(const Offset(30, 3)), isFalse);
    });

    test('pin ears rise above the photo circle', () {
      const circle = Rect.fromLTWH(0, 20, 40, 40);
      final outline = CatHeadGeometry.pinOutline(circle).getBounds();
      expect(outline.top, lessThan(circle.top));
      expect(circle.top - outline.top,
          closeTo(CatHeadGeometry.earRise(40) * 0.95, 1.5));
    });

    test('the border clips to the head shape', () {
      const border = CatHeadBorder();
      const rect = Rect.fromLTWH(0, 0, 60, 48);
      expect(border.getOuterPath(rect).contains(const Offset(30, 30)), isTrue);
      expect(border.getOuterPath(rect).contains(const Offset(30, 1)), isFalse);
    });
  });

  group('serious mode', () {
    testWidgets('sticker and mascot render outside serious mode',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Row(children: [Sticker(StickerKind.paw), AppMascot(height: 40)]),
      ));
      expect(find.byType(CustomPaint), findsWidgets);
      expect(find.byType(Image), findsOneWidget);
    });

    for (final playful in <Widget>[
      const Sticker(StickerKind.heart),
      const AppMascot(),
    ]) {
      testWidgets('${playful.runtimeType} fails inside serious mode',
          (tester) async {
        await tester.pumpWidget(MaterialApp(home: SeriousMode(child: playful)));
        expect(tester.takeException(), isA<FlutterError>());
      });
    }
  });

  group('tokens', () {
    test('white on the home green passes 4.5:1', () {
      expect(AppPalette.home, const Color(0xFF087F58));
      expect(_contrast(Colors.white, AppPalette.home), greaterThan(4.5));
    });

    test('text tones pass 4.5:1 on paper, oat and apricot', () {
      for (final bg in [
        AppPalette.paper,
        AppPalette.surface,
        AppPalette.apricot,
        AppPalette.card,
      ]) {
        expect(_contrast(AppPalette.ink, bg), greaterThan(4.5));
        expect(_contrast(AppPalette.muted, bg), greaterThan(4.5));
      }
      for (final bg in [
        AppPalette.darkBackground,
        AppPalette.darkSurface,
        AppPalette.darkCard,
        AppPalette.darkApricot,
      ]) {
        expect(_contrast(AppPalette.darkText, bg), greaterThan(4.5));
        expect(_contrast(AppPalette.darkMuted, bg), greaterThan(4.5));
      }
    });
  });
}
