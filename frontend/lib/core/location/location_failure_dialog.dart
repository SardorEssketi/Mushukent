import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../localization/app_strings.dart';
import 'location_service.dart';

/// Says why the location is missing and what to do (QA P5, P15): the permission was refused, it
/// is off for the app in the phone settings, location is off on the phone, or the phone could not
/// get a fix. "Open settings" appears where settings can help (not on the web); "Choose on map"
/// where the screen has a map picker ([onChooseOnMap]).
Future<void> explainLocationFailure(
  BuildContext context, {
  required AppStrings strings,
  required LocateFailure failure,
  LocationService? service,
  VoidCallback? onChooseOnMap,
}) async {
  final settings = service ?? LocationService();
  final message = locationFailureMessage(strings, failure, web: kIsWeb);
  final Future<bool> Function()? openSettings = kIsWeb
      ? null
      : switch (failure) {
          LocateFailure.deniedForever => settings.openSettings,
          LocateFailure.servicesOff => settings.openLocationSettings,
          _ => null,
        };
  final choice = await showDialog<_Choice>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const ValueKey('location-failure-dialog'),
      title: Text(strings.locationAccessTitle),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(strings.close),
        ),
        if (onChooseOnMap != null)
          TextButton(
            key: const ValueKey('location-failure-map'),
            onPressed: () => Navigator.of(dialogContext).pop(_Choice.map),
            child: Text(strings.chooseOnMap),
          ),
        if (openSettings != null)
          FilledButton(
            key: const ValueKey('location-failure-settings'),
            onPressed: () => Navigator.of(dialogContext).pop(_Choice.settings),
            child: Text(strings.openPhoneSettings),
          ),
      ],
    ),
  );
  switch (choice) {
    case _Choice.settings:
      await openSettings?.call();
    case _Choice.map:
      onChooseOnMap?.call();
    case null:
      break;
  }
}

/// The dialog text for [failure]. On the web a refusal is kept by the browser for the site, so
/// the text says where to allow it there instead of pointing at the phone settings (UX-13).
String locationFailureMessage(
  AppStrings strings,
  LocateFailure failure, {
  required bool web,
}) {
  return switch (failure) {
    LocateFailure.denied ||
    LocateFailure.deniedForever when web =>
      strings.locationBlockedInBrowserMessage,
    LocateFailure.denied => strings.locationDeniedMessage,
    LocateFailure.deniedForever => strings.locationDeniedForeverMessage,
    LocateFailure.servicesOff => strings.locationServicesOffMessage,
    LocateFailure.unavailable ||
    LocateFailure.unsupported =>
      strings.locationUnavailableMessage,
  };
}

enum _Choice { settings, map }
