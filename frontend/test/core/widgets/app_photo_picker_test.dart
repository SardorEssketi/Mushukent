import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_photo_picker.dart';

const _addKey = ValueKey('photo-add');
const _galleryKey = ValueKey('photo-source-gallery');
const _cameraKey = ValueKey('photo-source-camera');

/// What the picker reported back to the form.
class _Calls {
  int gallery = 0;
  int camera = 0;
  final removed = <int>[];
}

Future<_Calls> _pump(
  WidgetTester tester, {
  int photos = 0,
  int limit = 5,
  bool camera = false,
  bool removable = true,
  bool enabled = true,
  bool busy = false,
  String? errorText,
  bool keepAddTileWhenFull = false,
  String? addCaption,
  ThemeData? theme,
  double width = 360,
  double textScale = 1,
}) async {
  final calls = _Calls();
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? AppTheme.light,
    home: MediaQuery.withClampedTextScaling(
      minScaleFactor: textScale,
      maxScaleFactor: textScale,
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.screen),
          child: AppPhotoPicker(
            thumbnails: [
              for (var index = 0; index < photos; index++)
                ColoredBox(
                  key: ValueKey('photo-$index'),
                  color: Colors.teal,
                ),
            ],
            limit: limit,
            addLabel: 'Add photos ($photos/$limit)',
            onPickGallery: () => calls.gallery++,
            onPickCamera: camera ? () => calls.camera++ : null,
            galleryLabel: 'Choose from gallery',
            cameraLabel: 'Take a photo',
            onRemove: removable ? calls.removed.add : null,
            removeLabel: (index) => 'Remove photo ${index + 1} of $photos',
            enabled: enabled,
            busy: busy,
            errorText: errorText,
            keepAddTileWhenFull: keepAddTileWhenFull,
            addCaption: addCaption,
            addTileKey: _addKey,
            galleryOptionKey: _galleryKey,
            cameraOptionKey: _cameraKey,
          ),
        ),
      ),
    ),
  ));
  return calls;
}

void main() {
  setUpAll(() async {
    // Real glyph widths, so the overflow checks mean something.
    final loader = FontLoader('Onest')
      ..addFont(rootBundle.load('assets/fonts/Onest.ttf'));
    await loader.load();
    // Titles, labels and buttons are Nunito.
    await (FontLoader('Nunito')
          ..addFont(rootBundle.load('assets/fonts/Nunito.ttf')))
        .load();
  });

  testWidgets('shows the thumbnails, the add tile and the count',
      (tester) async {
    await _pump(tester, photos: 2);

    for (final key in const [ValueKey('photo-0'), ValueKey('photo-1')]) {
      expect(tester.getSize(find.byKey(key)), const Size.square(80));
    }
    expect(tester.getSize(find.byKey(_addKey)), const Size.square(80));
    expect(find.text('2/5'), findsOneWidget);
    // The tile is one button named by the form, e.g. with the count.
    expect(
      tester.getSemantics(find.bySemanticsLabel('Add photos (2/5)')),
      matchesSemantics(
        label: 'Add photos (2/5)',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    // Thumbnails are clipped to the photo radius.
    final clip = tester.widget<ClipRRect>(find.ancestor(
        of: find.byKey(const ValueKey('photo-0')),
        matching: find.byType(ClipRRect)));
    expect(clip.borderRadius, BorderRadius.circular(AppRadii.photo));
  });

  testWidgets('without a camera the add tile opens the gallery at once',
      (tester) async {
    final calls = await _pump(tester);

    await tester.tap(find.byKey(_addKey));
    await tester.pumpAndSettle();

    expect(calls.gallery, 1);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Choose from gallery'), findsNothing);
  });

  testWidgets('with a camera the add tile offers both sources in a sheet',
      (tester) async {
    final calls = await _pump(tester, camera: true);

    await tester.tap(find.byKey(_addKey));
    await tester.pumpAndSettle();
    expect(calls.gallery, 0);
    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.text('Take a photo'), findsOneWidget);
    for (final key in const [_galleryKey, _cameraKey]) {
      expect(tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(AppSizes.touch));
    }

    await tester.tap(find.byKey(_cameraKey));
    await tester.pumpAndSettle();
    expect(find.text('Take a photo'), findsNothing);
    expect((calls.gallery, calls.camera), (0, 1));

    await tester.tap(find.byKey(_addKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_galleryKey));
    await tester.pumpAndSettle();
    expect((calls.gallery, calls.camera), (1, 1));

    // Closing the sheet picks nothing.
    await tester.tap(find.byKey(_addKey));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(180, 40));
    await tester.pumpAndSettle();
    expect(find.text('Take a photo'), findsNothing);
    expect((calls.gallery, calls.camera), (1, 1));
  });

  testWidgets('each thumbnail has its own remove button, 44 px to tap',
      (tester) async {
    final calls = await _pump(tester, photos: 3);

    for (var index = 0; index < 3; index++) {
      final button = find.byTooltip('Remove photo ${index + 1} of 3');
      expect(button, findsOneWidget);
      final target = tester.getSize(
          find.ancestor(of: button, matching: find.byType(IconButton)));
      expect(target.width, greaterThanOrEqualTo(AppSizes.touch));
      expect(target.height, greaterThanOrEqualTo(AppSizes.touch));
    }

    await tester.tap(find.byTooltip('Remove photo 2 of 3'));
    await tester.pump();
    expect(calls.removed, [1]);
  });

  testWidgets('without onRemove the thumbnails have no remove button',
      (tester) async {
    await _pump(tester, photos: 2, removable: false);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('at the limit the add tile is gone and the count stays',
      (tester) async {
    final calls = await _pump(tester, photos: 5);

    expect(find.byKey(_addKey), findsNothing);
    expect(find.bySemanticsLabel('Add photos (5/5)'), findsNothing);
    expect(find.text('5/5'), findsOneWidget);
    expect(calls.gallery, 0);
  });

  testWidgets('an edit form can keep the tile at the limit to replace photos',
      (tester) async {
    final calls = await _pump(tester,
        photos: 5,
        removable: false,
        keepAddTileWhenFull: true,
        addCaption: 'Replace');

    expect(find.text('Replace'), findsOneWidget);
    await tester.tap(find.byKey(_addKey));
    await tester.pump();
    expect(calls.gallery, 1);
  });

  testWidgets('disabled: neither the add tile nor the remove buttons respond',
      (tester) async {
    final calls = await _pump(tester, photos: 2, enabled: false);

    await tester.tap(find.byKey(_addKey));
    await tester.tap(find.byTooltip('Remove photo 1 of 2'));
    await tester.pumpAndSettle();

    expect(calls.gallery, 0);
    expect(calls.removed, isEmpty);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Add photos (2/5)')),
      matchesSemantics(
        label: 'Add photos (2/5)',
        isButton: true,
        hasEnabledState: true,
      ),
    );
  });

  testWidgets(
      'busy: the add tile shows progress and waits, removal still works',
      (tester) async {
    final calls = await _pump(tester, photos: 1, busy: true);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byKey(_addKey));
    await tester.tap(find.byTooltip('Remove photo 1 of 1'));
    await tester.pump();

    expect(calls.gallery, 0);
    expect(calls.removed, [0]);
  });

  testWidgets('a photo error is shown under the row', (tester) async {
    await _pump(tester, photos: 1, errorText: 'The photo is too large');

    final error = find.byKey(const ValueKey('photo-picker-error'));
    expect(error, findsOneWidget);
    expect(tester.widget<Text>(error).data, 'The photo is too large');
    expect(tester.getTopLeft(error).dy,
        greaterThan(tester.getBottomLeft(find.byKey(_addKey)).dy));
  });

  for (final entry
      in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
    testWidgets('360 px wide with large text: nothing overflows (${entry.key})',
        (tester) async {
      await _pump(tester,
          photos: 4, camera: true, theme: entry.value, textScale: 2);
      expect(tester.takeException(), isNull);

      // Four thumbnails and the tile wrap inside the 328 px of content.
      final right = tester.getTopRight(find.byKey(_addKey)).dx;
      expect(right, lessThanOrEqualTo(360 - AppSpacing.screen));
      // The count stays inside its tile.
      final tile = tester.getRect(find.byKey(_addKey));
      final count = tester.getRect(find.text('4/5'));
      expect(tile.contains(count.topLeft), isTrue);
      expect(tile.contains(count.bottomRight), isTrue);

      // The tile is the tonal Surface fill of the theme.
      final material = tester.widget<Material>(find
          .descendant(of: find.byKey(_addKey), matching: find.byType(Material))
          .first);
      expect(material.color, entry.value.colorScheme.surfaceContainer);

      await tester.tap(find.byKey(_addKey));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Choose from gallery'), findsOneWidget);
    });
  }
}
