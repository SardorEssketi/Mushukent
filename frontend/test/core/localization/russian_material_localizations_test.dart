import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/russian_material_localizations.dart';

/// QA P21: TalkBack read "Остался 1 символ" with 91 characters left.
void main() {
  testWidgets('the Russian character counter names the real count',
      (tester) async {
    late MaterialLocalizations l10n;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: const [
        RussianMaterialLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Builder(builder: (context) {
        l10n = MaterialLocalizations.of(context);
        return const SizedBox();
      }),
    ));
    // Flutter's strings may use a no-break space.
    String left(int count) => l10n
        .remainingTextFieldCharacterCount(count)
        .replaceAll(' ', ' ');
    expect(left(91), 'Остался 91 символ');
    expect(left(1), 'Остался 1 символ');
    expect(left(3), 'Осталось 3 символа');
    expect(left(11), 'Осталось 11 символов');
    // The rest is Flutter's own Russian bundle.
    expect(l10n.cancelButtonLabel, 'Отмена');
    expect(l10n.formatShortDate(DateTime(2026, 12, 8)), contains('дек'));
  });
}
