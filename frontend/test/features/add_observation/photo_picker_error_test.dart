import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/features/adoption_posts/presentation/screens/adoption_post_create_screen.dart';
import 'package:mushukistan_frontend/features/lost_pets/presentation/screens/lost_pet_create_screen.dart';

import '../../support/fakes.dart';

/// Returns the given files from the gallery.
class _Picker extends ImagePickerPlatform {
  _Picker(this.files);
  final List<XFile> files;

  @override
  Future<List<XFile>> getMultiImageWithOptions(
          {MultiImagePickerOptions options =
              const MultiImagePickerOptions()}) async =>
      files;
}

XFile _gif() => XFile.fromData(
      Uint8List.fromList('GIF89a........'.codeUnits),
      name: 'funny.gif',
      mimeType: 'image/gif',
    );

XFile _jpeg() => XFile.fromData(
      image.encodeJpg(image.Image(width: 320, height: 320)),
      name: 'cat.jpg',
      mimeType: 'image/jpeg',
    );

Future<void> _mount(WidgetTester tester, Widget form, List<XFile> files) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final original = ImagePickerPlatform.instance;
  ImagePickerPlatform.instance = _Picker(files);
  addTearDown(() => ImagePickerPlatform.instance = original);
  final container = ProviderContainer(overrides: [
    mushukistanApiProvider
        .overrideWithValue(MushukistanApi(client: FakeApiClient())),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: form),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, form) in [
    ('Lost pet', const LostPetCreateScreen()),
    ('Rehoming', const AdoptionPostCreateScreen()),
  ]) {
    testWidgets('$name: a photo error appears right under the picker (UX-11)',
        (tester) async {
      await _mount(tester, form, [_gif()]);
      await tester.tap(find.byIcon(Icons.add_photo_alternate_outlined));
      await tester.pumpAndSettle();

      final error = find.byKey(const ValueKey('photo-picker-error'));
      expect(error, findsOneWidget);
      final picker = tester
          .getRect(find.byIcon(Icons.add_photo_alternate_outlined))
          .bottom;
      final top = tester.getRect(error).top;
      expect(top, greaterThan(picker));
      expect(top - picker, lessThan(48));
      // Only one copy, not a second one at the end of the form.
      final message = tester.widget<Text>(error).data!;
      expect(find.text(message), findsOneWidget);
    });

    testWidgets('$name: the next good pick clears the photo error',
        (tester) async {
      final files = <XFile>[_gif()];
      await _mount(tester, form, files);
      await tester.tap(find.byIcon(Icons.add_photo_alternate_outlined));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('photo-picker-error')), findsOneWidget);

      files
        ..clear()
        ..add(_jpeg());
      await tester.tap(find.byIcon(Icons.add_photo_alternate_outlined));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('photo-picker-error')), findsNothing);
    });
  }

  testWidgets('the remove button is a small circle with a full-size target',
      (tester) async {
    await _mount(tester, const LostPetCreateScreen(), [_jpeg()]);
    await tester.tap(find.byIcon(Icons.add_photo_alternate_outlined));
    await tester.pumpAndSettle();
    // The shared photo picker: a dark circle in the photo's corner inside a
    // button that is a full touch target.
    final icon = find.byIcon(Icons.close_rounded);
    final button = find.ancestor(of: icon, matching: find.byType(IconButton));
    expect(button, findsOneWidget);
    expect(tester.getSize(button).width, greaterThanOrEqualTo(44));
    final circle =
        find.ancestor(of: icon, matching: find.byType(DecoratedBox));
    final visual = tester.getSize(circle.first);
    expect(visual.width, lessThanOrEqualTo(28));
    // Covers well under half of the 80 px thumbnail's width.
    expect(visual.width / 80, lessThan(0.35));
  });
}
