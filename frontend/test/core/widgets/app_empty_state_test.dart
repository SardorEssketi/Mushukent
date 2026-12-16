import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_empty_state.dart';
import 'package:mushukistan_frontend/core/widgets/app_mascot.dart';
import 'package:mushukistan_frontend/core/widgets/serious_mode.dart';
import 'package:mushukistan_frontend/core/widgets/sticker.dart';

Future<void> _pump(WidgetTester tester, Widget child,
    {ThemeData? theme, double scale = 1, double width = 360}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? AppTheme.light,
    builder: (context, page) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: page!,
    ),
    home: Scaffold(body: child),
  ));
  await tester.pump();
}

void main() {
  setUpAll(() async {
    await (FontLoader('Onest')
          ..addFont(rootBundle.load('assets/fonts/Onest.ttf')))
        .load();
    await (FontLoader('Nunito')
          ..addFont(rootBundle.load('assets/fonts/Nunito.ttf')))
        .load();
  });

  testWidgets('the mascot peeks over the note with at most three stickers',
      (tester) async {
    await _pump(
      tester,
      AppEmptyState(
        title: 'Пока нет уведомлений',
        message: 'Здесь появятся ответы.',
        action: FilledButton(onPressed: () {}, child: const Text('Создать')),
      ),
    );
    expect(find.byType(AppMascot), findsOneWidget);
    expect(find.byType(Sticker), findsNWidgets(3));
    expect(find.text('Создать'), findsOneWidget);

    // The visible part of the mascot ends where the note begins.
    final peek = tester.getRect(find
        .ancestor(of: find.byType(AppMascot), matching: find.byType(ClipRect))
        .first);
    final note = tester.getRect(find
        .ancestor(
            of: find.text('Пока нет уведомлений'),
            matching: find.byType(DecoratedBox))
        .first);
    expect(peek.height, closeTo(AppEmptyState.peekHeight, 0.5));
    expect(peek.bottom, closeTo(note.top, 0.5));
    // The title is Nunito.
    final title = tester.widget<Text>(find.text('Пока нет уведомлений'));
    expect(title.style?.fontFamily, AppTheme.displayFamily);
    // The message is the muted Onest body, not a second title.
    final message = tester.widget<Text>(find.text('Здесь появятся ответы.'));
    expect(message.style?.fontFamily, AppTheme.fontFamily);
    expect(message.style?.color, AppTheme.light.colorScheme.onSurfaceVariant);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a lost or help list gets the quiet note: icon, no mascot',
      (tester) async {
    await _pump(
      tester,
      const AppEmptyState(
        title: 'No lost pets yet.',
        icon: Icons.search_outlined,
        playful: false,
      ),
    );
    expect(find.byType(AppMascot), findsNothing);
    expect(find.byType(Sticker), findsNothing);
    expect(find.byIcon(Icons.search_outlined), findsOneWidget);
  });

  testWidgets('inside serious mode the state is never playful', (tester) async {
    await _pump(
      tester,
      const SeriousMode(child: AppEmptyState(title: 'Нет комментариев')),
    );
    // Sticker and AppMascot would throw here in debug.
    expect(tester.takeException(), isNull);
    expect(find.byType(AppMascot), findsNothing);
    expect(find.byType(Sticker), findsNothing);
  });

  testWidgets('compact inline note has no mascot or stickers', (tester) async {
    await _pump(
        tester, const AppEmptyState(title: 'No comments yet', compact: true));
    expect(find.byType(AppMascot), findsNothing);
    expect(find.byType(Sticker), findsNothing);
    expect(find.text('No comments yet'), findsOneWidget);
  });

  testWidgets('stickers can be left to the screen', (tester) async {
    await _pump(tester, const AppEmptyState(title: 'Empty', stickers: false));
    expect(find.byType(AppMascot), findsOneWidget);
    expect(find.byType(Sticker), findsNothing);
  });

  testWidgets('fits 320 dp in dark at 1.5x text', (tester) async {
    await _pump(
      tester,
      const SingleChildScrollView(
        child: AppEmptyState(
          title: 'Hozircha bildirishnomalar yoʻq',
          message: 'Bu yerda nashrlaringizga javoblar paydo boʻladi.',
        ),
      ),
      theme: AppTheme.dark,
      scale: 1.5,
      width: 320,
    );
    expect(tester.takeException(), isNull);
  });
}
