import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/media/selected_image_pipeline.dart';
import 'package:mushukistan_frontend/core/network/api_error.dart';
import 'package:mushukistan_frontend/core/network/publication_retry.dart';

MushukistanApiException _transport(String type, {bool timeout = false}) =>
    MushukistanApiException(
      kind: ApiFailureKind.network,
      code: timeout ? 'PHOTO_UPLOAD_TIMEOUT' : 'PHOTO_UPLOAD_NETWORK_ERROR',
      message: 'Photo upload failed.',
      details: {'transport_type': type, 'cause_type': 'SocketException'},
    );

void main() {
  final ru = AppStrings.forLanguage(AppLanguage.russian);

  test('offline: the message does not suggest the post may exist (E2E-16)', () {
    for (final type in ['connectionError', 'connectionTimeout']) {
      final error = _transport(type, timeout: type == 'connectionTimeout');
      expect(publicationErrorMessage(ru, error), ru.publicationNotConnected);
      expect(publicationErrorMessage(ru, error),
          isNot(contains('Возможно, публикация уже создана')));
      // The draft stays locked to the same key, so the retry cannot publish twice.
      expect(publicationOutcomeUncertain(error), isTrue);
      expect(publicationAllowsReplacement(error), isFalse);
    }
  });

  test('a failure after the data was sent still says the post may exist', () {
    final error = _transport('receiveTimeout', timeout: true);
    expect(publicationConnectionFailed(error), isFalse);
    expect(publicationErrorMessage(ru, error), ru.publicationOutcomeUnknown);
  });

  test('the offline text exists in every language and names the button', () {
    for (final language in AppLanguage.values) {
      final strings = AppStrings.forLanguage(language);
      expect(strings.publicationNotConnected,
          contains(strings.checkPublicationStatus));
    }
  });
}
