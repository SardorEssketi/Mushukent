import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/location/location_failure_dialog.dart';
import 'package:mushukistan_frontend/core/location/location_service.dart';

void main() {
  final ru = AppStrings.forLanguage(AppLanguage.russian);

  test('on the web a refusal says where to allow location in the browser', () {
    for (final failure in [LocateFailure.denied, LocateFailure.deniedForever]) {
      final message = locationFailureMessage(ru, failure, web: true);
      expect(message, ru.locationBlockedInBrowserMessage);
      expect(message, contains('адресом сайта'));
      expect(message, isNot(contains('телефона')));
    }
  });

  test('on a phone a refusal keeps the phone texts', () {
    expect(locationFailureMessage(ru, LocateFailure.denied, web: false),
        ru.locationDeniedMessage);
    expect(locationFailureMessage(ru, LocateFailure.deniedForever, web: false),
        ru.locationDeniedForeverMessage);
  });

  test('other failures read the same on the web and on phones', () {
    for (final web in [true, false]) {
      expect(locationFailureMessage(ru, LocateFailure.servicesOff, web: web),
          ru.locationServicesOffMessage);
      expect(locationFailureMessage(ru, LocateFailure.unavailable, web: web),
          ru.locationUnavailableMessage);
    }
  });

  test('the browser hint exists in every language', () {
    for (final language in AppLanguage.values) {
      expect(AppStrings.forLanguage(language).locationBlockedInBrowserMessage,
          isNotEmpty);
    }
  });
}
