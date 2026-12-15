import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/media/image_upload_preprocessor.dart';
import 'package:mushukistan_frontend/core/media/selected_image_pipeline.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';

void main() {
  late Uint8List jpegBytes;

  setUp(() {
    jpegBytes = Uint8List.fromList(
      image.encodeJpg(image.Image(width: 320, height: 320)),
    );
  });

  test('materializes XFile bytes and releases its temporary path once',
      () async {
    final file = XFile.fromData(
      jpegBytes,
      name: 'cat.jpg',
      path: 'cat.jpg',
    );
    final releasedPaths = <String>[];

    final prepared = await preparePickedXFileForUpload(
      file,
      releaseUrl: releasedPaths.add,
    );

    expect(prepared.bytes, isNotEmpty);
    expect(prepared.filename, 'cat.jpg');
    expect(releasedPaths, <String>[file.path]);
  });

  test('empty picker result behaves as cancellation', () async {
    final releasedPaths = <String>[];

    final prepared = await preparePickedXFilesForUpload(
      const <XFile>[],
      releaseUrl: releasedPaths.add,
    );

    expect(prepared, isEmpty);
    expect(releasedPaths, isEmpty);
  });

  test('replacement limit releases selected files that are not retained',
      () async {
    final first = XFile.fromData(
      jpegBytes,
      name: 'first.jpg',
      path: 'first.jpg',
    );
    final second = XFile.fromData(
      jpegBytes,
      name: 'second.jpg',
      path: 'second.jpg',
    );
    final releasedPaths = <String>[];

    final prepared = await preparePickedXFilesForUpload(
      <XFile>[first, second],
      limit: 1,
      releaseUrl: releasedPaths.add,
    );

    expect(prepared, hasLength(1));
    expect(releasedPaths, <String>[first.path, second.path]);
  });

  test('FilePicker bytes are copied and its Blob path is released', () async {
    final file = PlatformFile(
      name: 'cat.jpg',
      size: jpegBytes.length,
      bytes: jpegBytes,
      path: 'blob:test-file',
    );
    final releasedPaths = <String>[];

    final prepared = await preparePlatformFilesForUpload(
      <PlatformFile>[file],
      releaseUrl: releasedPaths.add,
    );

    expect(prepared.single.bytes, isNotEmpty);
    expect(releasedPaths, <String>['blob:test-file']);
  });

  test('a failed read releases the path and a new selection can retry',
      () async {
    final missing = XFile('missing-photo-for-test.jpg', name: 'missing.jpg');
    final releasedPaths = <String>[];

    await expectLater(
      preparePickedXFileForUpload(
        missing,
        releaseUrl: releasedPaths.add,
      ),
      throwsA(
        isA<SelectedImageException>().having(
          (error) => error.failure,
          'failure',
          SelectedImageFailure.readFailed,
        ),
      ),
    );
    final retry = XFile.fromData(
      jpegBytes,
      name: 'retry.jpg',
      path: 'retry.jpg',
    );
    final prepared = await preparePickedXFileForUpload(
      retry,
      releaseUrl: releasedPaths.add,
    );

    expect(prepared.bytes, isNotEmpty);
    expect(releasedPaths, <String>[missing.path, retry.path]);
  });

  test('browser HEIC normalization supplies JPEG to the existing pipeline',
      () async {
    final heic = Uint8List.fromList(<int>[
      0,
      0,
      0,
      20,
      ...'ftypheic'.codeUnits,
      0,
      0,
      0,
      0,
      ...'heic'.codeUnits,
    ]);
    expect(isHeifImage(heic), isTrue);
    final selected =
        XFile.fromData(heic, name: 'holiday.heic', path: 'holiday.heic');
    final releasedPaths = <String>[];

    final prepared = await preparePickedXFileForUpload(
      selected,
      normalizeHeif: (path) async {
        expect(path, 'holiday.heic');
        return jpegBytes;
      },
      releaseUrl: releasedPaths.add,
    );

    expect(prepared.contentType, 'image/jpeg');
    expect(prepared.filename, 'holiday.jpg');
    expect(releasedPaths, <String>['holiday.heic']);
  });

  test('HEIC without a working browser decoder gives export guidance',
      () async {
    final heic = Uint8List.fromList(<int>[
      0,
      0,
      0,
      16,
      ...'ftypheic'.codeUnits,
      0,
      0,
      0,
      0,
    ]);
    final selected =
        XFile.fromData(heic, name: 'holiday.heic', path: 'holiday.heic');
    final releasedPaths = <String>[];

    await expectLater(
      preparePickedXFileForUpload(
        selected,
        normalizeHeif: (_) async => null,
        releaseUrl: releasedPaths.add,
      ),
      throwsA(
        isA<SelectedImageException>().having(
          (error) => error.failure,
          'failure',
          SelectedImageFailure.heifUnsupported,
        ),
      ),
    );
    expect(releasedPaths, <String>['holiday.heic']);
    expect(
      selectedImageErrorMessage(
        AppStrings.forLanguage(AppLanguage.english),
        const SelectedImageException(SelectedImageFailure.heifUnsupported),
      ),
      contains('Save it as JPEG'),
    );
  });

  test('oversized picker input is rejected before decoding', () async {
    final oversized = Uint8List(maxUploadImageBytes + 1);
    oversized.setRange(0, 3, <int>[0xff, 0xd8, 0xff]);
    final selected = XFile.fromData(
      oversized,
      name: 'large.jpg',
      path: 'large.jpg',
    );

    await expectLater(
      preparePickedXFileForUpload(selected),
      throwsA(
        isA<SelectedImageException>().having(
          (error) => error.failure,
          'failure',
          SelectedImageFailure.tooLarge,
        ),
      ),
    );
    await expectLater(
      preparePlatformFilesForUpload(<PlatformFile>[
        PlatformFile(
            name: 'large.jpg', size: oversized.length, bytes: oversized),
      ]),
      throwsA(
        isA<SelectedImageException>().having(
          (error) => error.failure,
          'failure',
          SelectedImageFailure.tooLarge,
        ),
      ),
    );
    await expectLater(
      prepareImageForUpload(bytes: oversized, filename: 'large.jpg'),
      throwsA(
        isA<ImagePreparationException>().having(
          (error) => error.failure,
          'failure',
          ImagePreparationFailure.tooLarge,
        ),
      ),
    );
  });

  group('web camera photos (E2E-10)', () {
    Uint8List largeJpeg(int length) =>
        Uint8List(length)..setRange(0, 3, <int>[0xff, 0xd8, 0xff]);

    test('a 13 MB photo is shrunk by the browser and uploaded', () async {
      final selected = XFile.fromData(largeJpeg(13 * 1024 * 1024),
          name: 'camera.jpg', path: 'blob:camera');
      final asked = <String>[];
      final prepared = await preparePickedXFileForUpload(
        selected,
        downscale: (path) async {
          asked.add(path);
          return jpegBytes;
        },
        releaseUrl: (_) {},
      );
      expect(asked, <String>['blob:camera']);
      expect(prepared.contentType, 'image/jpeg');
      expect(prepared.bytes.length, lessThan(maxUploadImageBytes));
    });

    test('small photos skip the browser step', () async {
      final selected =
          XFile.fromData(jpegBytes, name: 'small.jpg', path: 'blob:small');
      var asked = false;
      await preparePickedXFileForUpload(
        selected,
        downscale: (_) async {
          asked = true;
          return null;
        },
        releaseUrl: (_) {},
      );
      expect(asked, isFalse);
    });

    test('a large photo the browser cannot decode is still too large',
        () async {
      final selected = XFile.fromData(largeJpeg(13 * 1024 * 1024),
          name: 'camera.jpg', path: 'blob:camera');
      await expectLater(
        preparePickedXFileForUpload(selected,
            downscale: (_) async => null, releaseUrl: (_) {}),
        throwsA(isA<SelectedImageException>().having((error) => error.failure,
            'failure', SelectedImageFailure.tooLarge)),
      );
    });

    test('files beyond the browser limit are refused before reading', () async {
      final selected = XFile.fromData(largeJpeg(maxBrowserImageInputBytes + 1),
          name: 'huge.jpg', path: 'blob:huge');
      var asked = false;
      await expectLater(
        preparePickedXFileForUpload(selected, downscale: (_) async {
          asked = true;
          return jpegBytes;
        }, releaseUrl: (_) {}),
        throwsA(isA<SelectedImageException>()),
      );
      expect(asked, isFalse);
    });

    test('a transparent PNG avatar is not flattened by the browser', () async {
      final png = Uint8List.fromList(image
          .encodePng(image.Image(width: 320, height: 320, numChannels: 4)));
      final padded = Uint8List(browserDownscaleThresholdBytes + 1)
        ..setRange(0, png.length, png);
      var asked = false;
      try {
        await preparePickedXFileForUpload(
          XFile.fromData(padded, name: 'avatar.png', path: 'blob:avatar'),
          preserveTransparency: true,
          downscale: (_) async {
            asked = true;
            return jpegBytes;
          },
          releaseUrl: (_) {},
        );
      } on SelectedImageException {
        // The padding is not a valid PNG tail; only the browser step matters here.
      }
      expect(asked, isFalse);
    });
  });

  test('selection failures map to specific user-facing messages', () {
    final strings = AppStrings.forLanguage(AppLanguage.english);

    expect(
      selectedImageErrorMessage(
        strings,
        const SelectedImageException(SelectedImageFailure.unsupportedFormat),
      ),
      'Choose a JPEG or PNG image.',
    );
    expect(
      selectedImageErrorMessage(
        strings,
        const SelectedImageException(SelectedImageFailure.tooLarge),
      ),
      'The image is too large. Choose a smaller photo.',
    );
  });

  test('upload transport, storage and expired-session errors are actionable',
      () {
    final strings = AppStrings.forLanguage(AppLanguage.english);

    expect(
      photoUploadErrorMessage(
        strings,
        const MushukistanApiException(
          kind: ApiFailureKind.network,
          code: 'PHOTO_UPLOAD_TIMEOUT',
          message: 'Transport timed out',
        ),
      ),
      'Photo upload timed out. Check your connection and try again.',
    );
    expect(
      photoUploadErrorMessage(
        strings,
        const MushukistanApiException(
          kind: ApiFailureKind.server,
          code: 'IMAGE_UPLOAD_FAILED',
          message: 'Cloudflare R2 failed',
        ),
      ),
      'Photo upload failed. Try again later.',
    );
    expect(
      photoUploadErrorMessage(
        strings,
        const MushukistanApiException(
          kind: ApiFailureKind.unauthorized,
          code: 'UNAUTHORIZED',
          message: 'Missing Authorization header',
        ),
      ),
      'Sign in again to upload the photo.',
    );
  });
}
