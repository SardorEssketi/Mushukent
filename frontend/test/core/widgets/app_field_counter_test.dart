import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';
import 'package:mushukistan_frontend/core/widgets/app_field_counter.dart';

Future<void> _pumpField(
  WidgetTester tester, {
  ThemeData? theme,
  int maxLength = 10,
  MaxLengthEnforcement? enforcement,
}) {
  return tester.pumpWidget(MaterialApp(
    theme: theme ?? AppTheme.light,
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
          maxLength: maxLength,
          maxLengthEnforcement: enforcement,
          buildCounter: appFieldCounter,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
      ),
    ),
  ));
}

void main() {
  test('visible only within the last 20% of the limit or over it', () {
    bool visible(int length, int? max) =>
        appFieldCounterVisible(currentLength: length, maxLength: max);
    expect(visible(0, 100), isFalse);
    expect(visible(79, 100), isFalse);
    expect(visible(80, 100), isTrue);
    expect(visible(100, 100), isTrue);
    expect(visible(140, 100), isTrue);
    // 80% of 32 is 25.6: the counter starts at 26.
    expect(visible(25, 32), isFalse);
    expect(visible(26, 32), isTrue);
    // No limit, no counter.
    expect(visible(500, null), isFalse);
    expect(visible(500, TextField.noMaxLength), isFalse);
  });

  testWidgets('a field shows no counter until 80% of its limit',
      (tester) async {
    await _pumpField(tester);
    expect(find.text('0/10'), findsNothing);

    await tester.enterText(find.byType(TextField), '1234567');
    await tester.pump();
    expect(find.text('7/10'), findsNothing);

    await tester.enterText(find.byType(TextField), '12345678');
    await tester.pump();
    expect(find.text('8/10'), findsOneWidget);
    // Read as the standard counter is: by what is left.
    expect(find.bySemanticsLabel('2 characters remaining'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '12');
    await tester.pump();
    expect(find.text('2/10'), findsNothing);
  });

  for (final entry
      in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
    testWidgets(
        'over the limit the counter is in the error colour '
        '(${entry.key})', (tester) async {
      final theme = entry.value;
      await _pumpField(tester,
          theme: theme, enforcement: MaxLengthEnforcement.none);

      await tester.enterText(find.byType(TextField), '1234567890');
      await tester.pump();
      expect(tester.widget<Text>(find.text('10/10')).style?.color,
          theme.colorScheme.onSurfaceVariant);

      await tester.enterText(find.byType(TextField), '123456789012');
      await tester.pump();
      expect(tester.widget<Text>(find.text('12/10')).style?.color,
          theme.colorScheme.error);
      expect(
          find.bySemanticsLabel(const DefaultMaterialLocalizations()
              .remainingTextFieldCharacterCount(0)),
          findsOneWidget);
    });
  }
}
