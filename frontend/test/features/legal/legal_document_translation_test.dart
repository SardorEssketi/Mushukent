import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/features/legal/presentation/screens/legal_document_screen.dart';

/// QA P3: Terms and Privacy were English in the Russian and Uzbek app.
void main() {
  for (final type in LegalDocumentType.values) {
    test('${type.name}: translations match the English version and shape', () {
      final versions = legalDocumentShapes(type);
      final english = versions.firstWhere((v) => v.language == 'english');
      for (final version in versions) {
        expect(version.version, english.version, reason: version.language);
        expect(version.shape, english.shape, reason: version.language);
      }
    });
  }

  Future<void> mount(
    WidgetTester tester,
    AppLanguage language,
    LegalDocumentType type,
  ) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [appLanguageProvider.overrideWith((ref) => language)],
      child: MaterialApp(home: LegalDocumentScreen(documentType: type)),
    ));
    await tester.pump();
  }

  testWidgets('Russian Privacy Policy, with the English original one tap away',
      (tester) async {
    await mount(tester, AppLanguage.russian, LegalDocumentType.privacyPolicy);
    expect(find.text('Политика конфиденциальности'), findsWidgets);
    expect(find.text('Дата вступления в силу: 2026-10-30'), findsOneWidget);
    expect(find.text('Это перевод. Оригинал документа — на английском.'),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('legal-language-toggle')));
    await tester.pump();
    expect(find.text('Privacy Policy'), findsWidgets);
    expect(find.text('Effective date: 2026-10-30'), findsOneWidget);
    expect(find.text('Показать на русском'), findsOneWidget);
  });

  testWidgets('Uzbek Terms of Service', (tester) async {
    await mount(tester, AppLanguage.uzbek, LegalDocumentType.termsOfService);
    expect(find.text('Foydalanish shartlari'), findsWidgets);
    expect(find.text('Kuchga kirish sanasi: 2026-10-15'), findsOneWidget);
  });

  testWidgets('English shows no translation note or toggle', (tester) async {
    await mount(tester, AppLanguage.english, LegalDocumentType.termsOfService);
    expect(find.text('Terms of Service'), findsWidgets);
    expect(find.byKey(const ValueKey('legal-language-toggle')), findsNothing);
  });
}
