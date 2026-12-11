import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

/// Flutter's Russian Material strings, with one string fixed: the "one" plural form of the text
/// field counter is "Остался 1 символ" for every count it covers (21, 31 ... 91), so a screen
/// reader said "1 left" with 91 left (QA P21). Everything else is Flutter's own bundle.
class RussianMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const RussianMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ru';

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    // Flutter's delegate loads the date symbols the formats below need.
    GlobalMaterialLocalizations.delegate.load(locale);
    const name = 'ru';
    return SynchronousFuture<MaterialLocalizations>(
      _RussianMaterialLocalizations(
        fullYearFormat: intl.DateFormat.y(name),
        compactDateFormat: intl.DateFormat.yMd(name),
        shortDateFormat: intl.DateFormat.yMMMd(name),
        mediumDateFormat: intl.DateFormat.MMMEd(name),
        longDateFormat: intl.DateFormat.yMMMMEEEEd(name),
        yearMonthFormat: intl.DateFormat.yMMMM(name),
        shortMonthDayFormat: intl.DateFormat.MMMd(name),
        decimalFormat: intl.NumberFormat.decimalPattern(name),
        twoDigitZeroPaddedFormat: intl.NumberFormat('00', name),
      ),
    );
  }

  @override
  bool shouldReload(RussianMaterialLocalizationsDelegate old) => false;
}

class _RussianMaterialLocalizations extends MaterialLocalizationRu {
  const _RussianMaterialLocalizations({
    required super.fullYearFormat,
    required super.compactDateFormat,
    required super.shortDateFormat,
    required super.mediumDateFormat,
    required super.longDateFormat,
    required super.yearMonthFormat,
    required super.shortMonthDayFormat,
    required super.decimalFormat,
    required super.twoDigitZeroPaddedFormat,
  });

  @override
  String? get remainingTextFieldCharacterCountOne =>
      r'Остался $remainingCount символ';
}
