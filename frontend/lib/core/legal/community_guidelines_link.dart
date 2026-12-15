import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_environment.dart';

/// The public Community Guidelines page (PLAN_BATCH3B 0.7), on the site that serves the API.
Uri communityGuidelinesUri(AppEnvironment environment) =>
    environment.publicWebUri.replace(path: '/community-guidelines');

/// Opens the Community Guidelines in an in-app browser view, or the browser when that is not
/// available. Returns false when nothing could open it.
Future<bool> openCommunityGuidelines(WidgetRef ref) async {
  final uri = communityGuidelinesUri(ref.read(appEnvironmentProvider));
  try {
    if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) return true;
  } catch (_) {
    // Fall through to the external browser.
  }
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
