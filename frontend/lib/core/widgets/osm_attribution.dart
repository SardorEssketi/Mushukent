import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:url_launcher/url_launcher.dart';

import '../localization/app_strings.dart';
import '../localization/language_controller.dart';

/// The OpenStreetMap licence page the credit links to.
final Uri osmCopyrightUri =
    Uri.parse('https://www.openstreetmap.org/copyright');

/// The OpenMapTiles page: our basemap is rendered with the OpenMapTiles
/// schema and the OSM Bright style, whose licence asks for a visible credit.
final Uri openMapTilesUri = Uri.parse('https://openmaptiles.org/');

/// How long the credit stays open when a map appears. OSM's attribution
/// guidelines require it to be visible without interaction; it may collapse
/// after five seconds (or on map interaction) into the (i) button, from which
/// it can always be reopened.
const Duration osmAttributionInitialDisplay = Duration(seconds: 5);

/// Test-only override of [osmAttributionInitialDisplay]. flutter_map closes
/// the popup with an uncancellable `Future.delayed`, which widget tests of
/// whole map screens would report as a pending timer; `flutter_test_config`
/// sets this to [Duration.zero] (start collapsed) for every test except the
/// attribution's own.
@visibleForTesting
Duration? debugOsmAttributionInitialDisplay;

/// "© OpenMapTiles" and "© OpenStreetMap contributors", each linked. Every
/// map must include it as a map child. It sits bottom left, clear of the
/// map's own controls on the right.
///
/// [compact] is for small embedded maps (the Lost Pet form): one short line that is always
/// visible and opens the OSM licence page, instead of the popup that covered a third of the map
/// for its first five seconds (QA P18).
class OsmAttribution extends StatelessWidget {
  const OsmAttribution(
      {super.key, this.openUri = _openExternally, this.compact = false});

  /// Opens the licence page; replaceable in tests.
  final Future<void> Function(Uri uri) openUri;

  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Align(
        alignment: Alignment.bottomLeft,
        child: GestureDetector(
          onTap: () => openUri(osmCopyrightUri),
          child: const ColoredBox(
            color: Color(0xCCFFFFFF),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                '© OpenMapTiles © OpenStreetMap',
                style: TextStyle(fontSize: 10, color: Color(0xFF333333)),
              ),
            ),
          ),
        ),
      );
    }
    // flutter_map names its (i) button "Attributions" in every language; the app's locale
    // gives the name in the interface language.
    final strings = AppStrings.forLanguage(AppLanguage.fromCode(
        Localizations.maybeLocaleOf(context)?.languageCode));
    return RichAttributionWidget(
      alignment: AttributionAlignment.bottomLeft,
      openButton: (context, open) => IconButton(
        onPressed: open,
        tooltip: strings.mapCreditsOpen,
        icon: const Icon(Icons.info_outlined, color: Colors.black, size: 24),
      ),
      closeButton: (context, close) => IconButton(
        onPressed: close,
        tooltip: strings.mapCreditsClose,
        icon: Icon(
          Icons.cancel_outlined,
          color: Theme.of(context).textTheme.titleSmall?.color ?? Colors.black,
          size: 24,
        ),
      ),
      popupInitialDisplayDuration:
          debugOsmAttributionInitialDisplay ?? osmAttributionInitialDisplay,
      attributions: [
        TextSourceAttribution(
          'OpenMapTiles',
          onTap: () => openUri(openMapTilesUri),
        ),
        TextSourceAttribution(
          'OpenStreetMap contributors',
          onTap: () => openUri(osmCopyrightUri),
        ),
      ],
    );
  }
}

Future<void> _openExternally(Uri uri) async {
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
