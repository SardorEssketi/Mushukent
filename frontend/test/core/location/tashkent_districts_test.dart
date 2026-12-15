import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/core/location/tashkent_districts.dart';

/// QA P15: a picked point read "41.31811, 69.28987"; it now names the district, offline.
void main() {
  test('a point in Chilonzor is named in each language', () {
    String name(AppLanguage language) =>
        AppStrings.forLanguage(language).placeName(41.2736, 69.2040);
    expect(name(AppLanguage.russian), 'Чиланзарский район');
    expect(name(AppLanguage.uzbek), 'Chilonzor tumani');
    expect(name(AppLanguage.english), 'Chilanzar district');
  });

  test('the point from the QA report is in Yunusobod', () {
    expect(tashkentDistrictAt(41.31811, 69.28987)?.uz, 'Yunusobod tumani');
  });

  test('outside the city it keeps the coordinates', () {
    expect(
      AppStrings.forLanguage(AppLanguage.russian).placeName(39.65, 66.96),
      '39.65000, 66.96000',
    );
  });

  test('Uzbek names use the modifier letter turned comma', () {
    final ulugbek = [
      for (var lat = 41.30; lat < 41.40; lat += 0.005)
        for (var lon = 69.30; lon < 69.45; lon += 0.005)
          tashkentDistrictAt(lat, lon)
    ].whereType<TashkentDistrict>().firstWhere((d) => d.en.startsWith('Mirzo'));
    expect(ulugbek.uz, 'Mirzo Ulugʻbek tumani');
    expect(ulugbek.uz.contains('ʻ'), isTrue);
  });
}
