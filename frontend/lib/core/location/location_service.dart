import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../network/mushukistan_api.dart';

final currentLocationProvider = FutureProvider<GeoPoint?>((ref) async {
  return LocationService().resolveCurrentLocation();
});

final locationServiceProvider =
    Provider<LocationService>((ref) => LocationService());

enum AuthorizedLocationStatus {
  unsupported,
  denied,
  deniedForever,
  servicesOff,
  authorized,
}

/// Why a location could not be found (QA P5: every case used to look like a GPS error).
enum LocateFailure { unsupported, denied, deniedForever, servicesOff, unavailable }

/// Either a [point] or the [failure] that explains its absence.
class LocateResult {
  const LocateResult.found(GeoPoint this.point) : failure = null;
  const LocateResult.failed(LocateFailure this.failure) : point = null;

  final GeoPoint? point;
  final LocateFailure? failure;
}

class LocationService {
  static const GeoPoint fallbackLocation = GeoPoint(
    latitude: 41.2995,
    longitude: 69.2401,
  );

  /// Permission inspection only: automatic alerts must never ask for GPS access.
  Future<AuthorizedLocationStatus> authorizedStatus() async {
    if (!kIsWeb && !Platform.isAndroid && !Platform.isIOS) {
      return AuthorizedLocationStatus.unsupported;
    }
    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.deniedForever) {
      return AuthorizedLocationStatus.deniedForever;
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      return AuthorizedLocationStatus.denied;
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      return AuthorizedLocationStatus.servicesOff;
    }
    return AuthorizedLocationStatus.authorized;
  }

  /// Asks Android for location permission. Only for an explicit user action
  /// (turning on nearby alerts); automatic syncs use [authorizedStatus].
  Future<AuthorizedLocationStatus> requestAuthorization() async {
    if (!kIsWeb && !Platform.isAndroid && !Platform.isIOS) {
      return AuthorizedLocationStatus.unsupported;
    }
    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      await Geolocator.requestPermission();
    }
    return authorizedStatus();
  }

  Future<GeoPoint?> authorizedCurrentLocation() async {
    try {
      if (await authorizedStatus() != AuthorizedLocationStatus.authorized) {
        return null;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      return GeoPoint(
          latitude: position.latitude, longitude: position.longitude);
    } catch (_) {
      return null;
    }
  }

  Future<bool> openSettings() => Geolocator.openAppSettings();

  /// The phone's location switch, for [LocateFailure.servicesOff].
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  /// Asks for permission when needed (an explicit tap only) and returns the position, or why
  /// there is none.
  Future<LocateResult> locate() async {
    try {
      if (!kIsWeb && !Platform.isAndroid && !Platform.isIOS) {
        return const LocateResult.failed(LocateFailure.unsupported);
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocateResult.failed(LocateFailure.servicesOff);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return const LocateResult.failed(LocateFailure.deniedForever);
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.unableToDetermine) {
        return const LocateResult.failed(LocateFailure.denied);
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return LocateResult.found(GeoPoint(
        latitude: position.latitude,
        longitude: position.longitude,
      ));
    } catch (_) {
      return const LocateResult.failed(LocateFailure.unavailable);
    }
  }

  Future<GeoPoint?> resolveCurrentLocation() async {
    try {
      if (!kIsWeb && !Platform.isAndroid && !Platform.isIOS) {
        return null;
      }

      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      return GeoPoint(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (_) {
      return null;
    }
  }
}
