// Warmth pass «Соседи»: map pins and clusters wear the brand's cat ears.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_components.dart';
import 'package:mushukistan_frontend/core/widgets/cat_head.dart';
import 'package:mushukistan_frontend/core/widgets/ear_pin.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_marker_visual.dart';
import 'package:mushukistan_frontend/features/map/presentation/widgets/map_post_preview.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Light map tiles: the land fill and the white streets.
const _tiles = [Color(0xFFF2EFE9), Colors.white];

Future<Color> _pixel(WidgetTester tester, ui.Image image, Offset at) async {
  final bytes = (await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  final x = at.dx.round();
  final y = at.dy.round();
  final i = (y * image.width + x) * 4;
  final data = bytes.buffer.asUint8List();
  return Color.fromARGB(data[i + 3], data[i], data[i + 1], data[i + 2]);
}

Widget _app(Widget child, {ThemeData? theme}) => MaterialApp(
      theme: theme ?? AppTheme.light,
      home: Scaffold(body: Center(child: child)),
    );

EarPinColors _pinColors(WidgetTester tester) =>
    tester.widget<EarPinImage>(find.byType(EarPinImage)).colors;

void main() {
  setUpAll(() async {
    await (FontLoader('Nunito')
          ..addFont(rootBundle.load('assets/fonts/Nunito.ttf')))
        .load();
    await (FontLoader('Onest')
          ..addFont(rootBundle.load('assets/fonts/Onest.ttf')))
        .load();
  });

  setUp(EarPinCache.clear);

  testWidgets('a photo pin has two ears above its circle', (tester) async {
    await tester.pumpWidget(_app(const PhotoPin(icon: Icons.pets_outlined)));
    final pin = tester.getSize(find.byType(PhotoPin));
    final rise = CatHeadGeometry.earRise(PhotoPin.size);
    expect(pin.width, PhotoPin.size);
    expect(pin.height, closeTo(PhotoPin.size + rise, 0.01));

    // The rendered picture: ear tips in the ring colour, the gap between the
    // ears empty.
    final ratio = tester.view.devicePixelRatio;
    final image = EarPinCache.lookup((
      null,
      PhotoPin.size,
      ratio,
      _pinColors(tester),
    ))!;
    addTearDown(image.dispose);
    const pad = EarPinGeometry.pad;
    final ear = await _pixel(
        tester,
        image,
        const Offset(pad + PhotoPin.size * 0.07, pad + PhotoPin.size * 0.3) *
            ratio);
    expect(ear, Colors.white);
    final gap = await _pixel(tester, image,
        Offset(pad + PhotoPin.size / 2, pad + rise * 0.4) * ratio);
    expect(gap.a, 0);
  });

  testWidgets('ring and ears take the status colour; amber gets an outline',
      (tester) async {
    final expected = <AppStatus?, (Color, Color?)>{
      AppStatus.lost: (AppPalette.lost, null),
      AppStatus.help: (AppPalette.help, AppPalette.helpText),
      AppStatus.home: (const Color(0xFF087F58), null),
      null: (Colors.white, null),
    };
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      for (final entry in expected.entries) {
        await tester.pumpWidget(_app(
          PhotoPin(status: entry.key, icon: Icons.pets_outlined),
          theme: theme,
        ));
        final colors = _pinColors(tester);
        expect(colors.ring, entry.value.$1, reason: '${entry.key}');
        expect(colors.outline, entry.value.$2, reason: '${entry.key}');
        // Lost and help pins stay plain: no pink inner ear.
        expect(colors.innerEar == null, entry.key != null);
      }
    }
    // Non-text contrast on light tiles: 3:1 where the ring is the cue.
    for (final tile in _tiles) {
      expect(_contrast(AppPalette.lost, tile), greaterThanOrEqualTo(3));
      expect(_contrast(const Color(0xFF087F58), tile), greaterThanOrEqualTo(3));
      // Amber alone is about 1.8:1; its #8A5A00 outline carries it.
      expect(_contrast(AppPalette.help, tile), lessThan(3));
      expect(_contrast(AppPalette.helpText, tile), greaterThanOrEqualTo(3));
    }
  });

  testWidgets('a selected plain pin gets an ink ring and stands on its stem',
      (tester) async {
    await tester.pumpWidget(
        _app(const PhotoPin(selected: true, icon: Icons.pets_outlined)));
    expect(_pinColors(tester).ring, AppPalette.ink);
    expect(
      tester.getSize(find.byType(PhotoPin)).height,
      closeTo(
          PhotoPin.selectedSize +
              CatHeadGeometry.earRise(PhotoPin.selectedSize) +
              PhotoPin.stemHeight,
          0.01),
    );
  });

  testWidgets('a pin is rendered once and reused, also by other pins',
      (tester) async {
    Widget pins(Offset shift) => _app(Transform.translate(
          offset: shift,
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            PhotoPin(icon: Icons.pets_outlined),
            PhotoPin(icon: Icons.pets_outlined),
            PhotoPin(status: AppStatus.lost, icon: Icons.search),
          ]),
        ));
    EarPinCache.debugRenderCount = 0;
    await tester.pumpWidget(pins(Offset.zero));
    expect(EarPinCache.debugRenderCount, 2);
    // A pan moves the pins; nothing is rendered again.
    for (var i = 1; i <= 5; i++) {
      await tester.pumpWidget(pins(Offset(i * 7.0, i * 3.0)));
    }
    expect(EarPinCache.debugRenderCount, 2);
    expect(
      find.descendant(
          of: find.byType(PhotoPin), matching: find.byType(RepaintBoundary)),
      findsNWidgets(3),
    );
  });

  testWidgets(
      'the ears are part of the tap target and the circle stays on '
      'the point', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(SizedBox(
      width: 52,
      height: MapMarkerVisual.publicationBoxHeight,
      child: MapMarkerVisual(
        kind: MapMarkerVisualKind.lostPets,
        label: 'Lost pets',
        onTap: () => taps++,
      ),
    )));
    final box = tester.getRect(find.byType(MapMarkerVisual));
    final pin = tester.getRect(find.byType(PhotoPin));
    // The circle's centre is the marker's point (the box centre).
    expect(pin.bottom - PhotoPin.size / 2, closeTo(box.center.dy, 0.01));
    expect(pin.top, greaterThanOrEqualTo(box.top));
    await tester.tapAt(Offset(pin.left + 6, pin.top + 3));
    expect(taps, 1);
  });

  testWidgets('a cluster is an ink head with ears and a Nunito count',
      (tester) async {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await tester.pumpWidget(_app(
        SizedBox(
          width: 64,
          height: MapMarkerVisual.publicationBoxHeight,
          child: MapClusterVisual(
            kind: MapMarkerVisualKind.needsHelp,
            label: 'Cats',
            count: 7,
            onTap: () {},
          ),
        ),
        theme: theme,
      ));
      final painter = tester
          .widgetList<CustomPaint>(find.descendant(
              of: find.byType(ClusterPin), matching: find.byType(CustomPaint)))
          .map((paint) => paint.painter)
          .whereType<EarDiskPainter>()
          .single;
      expect(painter.color, AppPalette.ink);
      expect(painter.outline, Colors.white);
      final count = tester.widget<Text>(find.text('7'));
      expect(count.style!.fontFamily, AppTheme.displayFamily);
      expect(count.style!.fontWeight, FontWeight.w900);
      expect(
          _contrast(Colors.white, AppPalette.ink), greaterThanOrEqualTo(4.5));
      // The circle is centred on the cluster's point.
      final box = tester.getRect(find.byType(MapClusterVisual));
      final pin = tester.getRect(find.byType(ClusterPin));
      expect(pin.bottom - pin.width / 2, closeTo(box.center.dy, 0.01));
    }
  });

  testWidgets('a place is a tile in the place colour with a white ring',
      (tester) async {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await tester.pumpWidget(
          _app(const PlaceTile(icon: Icons.storefront), theme: theme));
      // The theme animates from the previous one.
      await tester.pumpAndSettle();
      final decoration = tester
          .widget<Container>(find.descendant(
              of: find.byType(PlaceTile), matching: find.byType(Container)))
          .decoration! as BoxDecoration;
      final colors =
          theme.brightness == Brightness.dark ? AppColors.dark : AppColors.light;
      expect(decoration.color, colors.place);
      expect((decoration.border! as Border).top.color, Colors.white);
    }
  });

  group('preview card', () {
    Future<void> pump(WidgetTester tester, AppStatus? status,
        {ThemeData? theme}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: MapPostPreview(
                data: MapPostPreviewData(
                  title: 'Barsik',
                  statusLabel: status == null ? null : 'Lost pet',
                  status: status,
                  dateLine: 'Dec 14, 2026',
                  authorName: 'Bobur',
                  description: 'Grey, fluffy.',
                  commentCount: 0,
                ),
                fallbackIcon: Icons.search_rounded,
                openLabel: 'Open post',
                likesLabel: 'Likes',
                commentsLabel: 'Comments',
                viewsLabel: 'Views',
                onOpen: () {},
              ),
            ),
          ),
        ),
      ));
    }

    testWidgets(
        'lost: a straight solid badge, a Nunito title and a '
        'full-width ink button', (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await pump(tester, AppStatus.lost, theme: theme);
        final badge = tester.widget<StatusBadge>(find.byType(StatusBadge));
        expect(badge.solid, isTrue);
        expect(badge.status, AppStatus.lost);
        expect(
            find.descendant(
                of: find.byType(StatusBadge), matching: find.byType(Icon)),
            findsOneWidget);
        // Nothing rotated or playful next to a lost item.
        expect(
            find.descendant(
                of: find.byType(MapPostPreview),
                matching: find.byType(Transform)),
            findsNothing);
        expect(tester.widget<Text>(find.text('Barsik')).style!.fontFamily,
            AppTheme.displayFamily);
        final button = tester.getRect(find.byType(FilledButton));
        final text = tester.getRect(find.text('Barsik'));
        final card = tester.getRect(find.byType(MapPostPreview));
        expect(button.left, closeTo(text.left, 0.01));
        expect(button.right, closeTo(card.right - 14, 1));
        expect(button.height, greaterThanOrEqualTo(44));
        final scheme = theme.colorScheme;
        final style = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(style.style?.backgroundColor?.resolve({}) ?? scheme.primary,
            scheme.primary);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('a plain post has no badge', (tester) async {
      await pump(tester, null);
      expect(find.byType(StatusBadge), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  test('the selected-pin reach includes the ears', () {
    expect(
        PhotoPin.selectedReach,
        PhotoPin.selectedSize +
            PhotoPin.stemHeight +
            CatHeadGeometry.earRise(PhotoPin.selectedSize));
  });
}
