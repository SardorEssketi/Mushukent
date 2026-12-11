import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:go_router/go_router.dart';

import 'app.dart';
import 'core/analytics/app_analytics.dart';
import 'core/config/app_environment.dart';
import 'core/localization/language_controller.dart';
import 'core/startup/startup_log.dart';
import 'features/notifications/application/notification_push.dart';

Future<void> main() async {
  logStartupStage('Dart entry reached');
  try {
    WidgetsFlutterBinding.ensureInitialized();
    await AndroidPushConfiguration.initialize();
    usePathUrlStrategy();
    // Pages opened over a tab (a topic from the Forum list) show their own address on the web,
    // so a refresh, a copied link and browser Back work on them (QA W1, E2E-05).
    GoRouter.optionURLReflectsImperativeAPIs = true;
    final environment = AppEnvironment.fromBuildEnvironment();
    logStartupStage('Configuration initialized');
    runApp(
      ProviderScope(
        overrides: [
          appEnvironmentProvider.overrideWithValue(environment),
          // Russian until the user picks a language (saved choice or account
          // language replaces it in MushukistanApp). Widget tests keep English.
          appLanguageProvider.overrideWith((ref) => defaultAppLanguage),
          // Product events through the server whitelist (ADR-0027); off in widget tests.
          analyticsEnabledProvider.overrideWithValue(true),
        ],
        child: const MushukistanApp(),
      ),
    );
    _logFirstFrame();
  } on AppEnvironmentConfiguration catch (error, stackTrace) {
    logStartupFailure('Fatal configuration failure', error, stackTrace);
    runApp(const StartupFailureApp.configuration());
    _logFirstFrame();
  } on Object catch (error, stackTrace) {
    logStartupFailure('Fatal synchronous startup failure', error, stackTrace);
    runApp(const StartupFailureApp.unexpected());
    _logFirstFrame();
  }
}

void _logFirstFrame() {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    logStartupStage('First Flutter frame');
  });
}

class StartupFailureApp extends StatelessWidget {
  const StartupFailureApp.configuration({super.key})
      : message = 'This Mushukistan release is not configured correctly.';

  const StartupFailureApp.unexpected({super.key})
      : message = 'Mushukistan could not start. Please try again.';

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mushukistan startup error',
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              message,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
