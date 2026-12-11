import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/media/photo_limit_notice.dart';

/// QA P12 / E2E-15: a 6th photo was dropped without a word.
void main() {
  Future<BuildContext> pump(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(ProviderScope(
      overrides: [appLanguageProvider.overrideWith((ref) => AppLanguage.russian)],
      child: MaterialApp(
        home: Scaffold(body: Builder(builder: (c) {
          context = c;
          return const SizedBox();
        })),
      ),
    ));
    return context;
  }

  testWidgets('says how many photos fit when some were dropped',
      (tester) async {
    final context = await pump(tester);
    showDroppedPhotosNotice(context, picked: 6, room: 5, max: 5);
    await tester.pump();
    expect(find.text('Можно до 5 фото. Лишние не добавлены.'), findsOneWidget);
  });

  testWidgets('says nothing when every photo fit', (tester) async {
    final context = await pump(tester);
    showDroppedPhotosNotice(context, picked: 2, room: 3, max: 3);
    await tester.pump();
    expect(find.byType(SnackBar), findsNothing);
  });
}
