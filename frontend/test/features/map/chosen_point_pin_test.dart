// Polish pass: the location maps of the forms mark the chosen point with the
// map's own pin (round, on a stem), not a red drop pin.
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/network/mushukistan_api.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/widgets/app_components.dart';
import 'package:mushukistan_frontend/features/add_observation/application/add_observation_controller.dart';
import 'package:mushukistan_frontend/features/add_observation/presentation/screens/add_observation_location_screen.dart';
import 'package:mushukistan_frontend/features/lost_pets/presentation/screens/lost_pet_create_screen.dart';

const _pin = ValueKey('chosen-point-pin');

void _size(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpLocationScreen(
  WidgetTester tester, {
  required String kind,
}) async {
  _size(tester);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(addObservationControllerProvider.notifier)
    ..setKind(kind)
    ..setLocation(const GeoPoint(latitude: 41.30, longitude: 69.25));
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: const MaterialApp(home: AddObservationLocationScreen()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'lost pet: a red-ringed pin stands with the tip of its stem on the '
      'chosen point', (tester) async {
    _size(tester);
    GeoPoint? chosen;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setState) => LostPetLocationPicker(
              strings: AppStrings.forLanguage(AppLanguage.english),
              selectedLocation: chosen,
              onSelected: (point) => setState(() => chosen = point),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(_pin), findsNothing);
    expect(find.byIcon(Icons.location_on), findsNothing);

    final map = tester.getRect(find.byType(FlutterMap));
    final target = map.center + const Offset(60, -40);
    await tester.tapAt(target);
    // The map waits to see whether the tap is a double tap.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(chosen, isNotNull);

    final pin = tester.widget<PhotoPin>(find.byKey(_pin));
    expect(pin.status, AppStatus.lost);
    expect(pin.selected, isTrue);
    final rect = tester.getRect(find.byKey(_pin));
    expect(rect.bottomCenter.dx, closeTo(target.dx, 1));
    expect(rect.bottomCenter.dy, closeTo(target.dy, 1));
    expect(find.byIcon(Icons.location_on), findsNothing);
  });

  testWidgets('cat post: the pin is the neutral cat pin, tip on the point',
      (tester) async {
    await _pumpLocationScreen(tester, kind: 'observation');
    final pin = tester.widget<PhotoPin>(find.byKey(_pin));
    expect(pin.status, isNull);
    expect(pin.selected, isTrue);
    // The map opens centred on the chosen point.
    final rect = tester.getRect(find.byKey(_pin));
    final map = tester.getRect(find.byType(FlutterMap));
    expect(rect.bottomCenter.dx, closeTo(map.center.dx, 1));
    expect(rect.bottomCenter.dy, closeTo(map.center.dy, 1));

    // A tap moves it.
    tester.widget<FlutterMap>(find.byType(FlutterMap)).options.onTap!(
      const TapPosition(Offset.zero, Offset.zero),
      const LatLng(41.302, 69.253),
    );
    await tester.pumpAndSettle();
    final moved = tester.getRect(find.byKey(_pin));
    expect(moved.bottomCenter.dx, greaterThan(rect.bottomCenter.dx));
    expect(moved.bottomCenter.dy, lessThan(rect.bottomCenter.dy));
    expect(find.byIcon(Icons.location_on), findsNothing);
  });

  testWidgets('cat needs help: the pin has the amber ring', (tester) async {
    await _pumpLocationScreen(tester, kind: 'needs_help');
    expect(tester.widget<PhotoPin>(find.byKey(_pin)).status, AppStatus.help);
  });
}
