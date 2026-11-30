import 'dart:async';

import 'package:mushukistan_frontend/core/widgets/osm_attribution.dart';
import 'package:mushukistan_frontend/features/map/application/map_tiles.dart';

/// Runs before every test file. Map screens open the map credits for five
/// seconds through an uncancellable timer in flutter_map; tests of whole
/// screens start with it collapsed instead. `osm_attribution_test.dart` tests
/// the real behaviour by clearing this override. Tile requests get no timeout
/// timer either, so screen tests leave no pending timers; `map_tiles_test.dart`
/// tests the timeout on its own client.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  debugOsmAttributionInitialDisplay = Duration.zero;
  debugMapTileRequestTimeout = null;
  await testMain();
}
