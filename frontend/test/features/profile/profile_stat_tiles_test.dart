// The Posts and Comments counts in the profile header open lists, so they are
// buttons; the Likes received count is static and is not.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/features/profile/presentation/widgets/profile_components.dart';

void main() {
  testWidgets('tappable stats are buttons, sit in one row and open lists',
      (tester) async {
    var postsTaps = 0;
    var commentsTaps = 0;
    final strings = AppStrings.forLanguage(AppLanguage.english);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 420,
          child: ProfileSummaryCard(
            name: 'Sardor',
            strings: strings,
            observationCount: 4,
            likesReceived: 7,
            commentCount: 2,
            onObservationsTap: () => postsTaps++,
            onCommentsTap: () => commentsTaps++,
          ),
        ),
      ),
    ));
    final handle = tester.ensureSemantics();
    bool isButton(String value) => tester
        .getSemantics(find.text(value))
        .getSemanticsData()
        .hasAction(SemanticsAction.tap);
    expect(isButton('4'), isTrue);
    expect(isButton('2'), isTrue);
    expect(isButton('7'), isFalse);
    handle.dispose();

    // The three counts share one row, next to the avatar.
    final tops = [
      for (final value in ['4', '7', '2']) tester.getTopLeft(find.text(value)).dy,
    ];
    expect(tops.toSet(), hasLength(1));

    await tester.tap(find.text('4'));
    await tester.tap(find.text('2'));
    expect(postsTaps, 1);
    expect(commentsTaps, 1);
  });

  // Polish item 10: short lower-case nouns that agree with the number and
  // keep one line on a 360 px phone, in every language.
  for (final language in AppLanguage.values) {
    testWidgets('stat labels keep one line at 360 px (${language.name})',
        (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final strings = AppStrings.forLanguage(language);
      for (final count in [1, 3, 25]) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ProfileSummaryCard(
                name: 'Sardor',
                strings: strings,
                observationCount: count,
                likesReceived: count,
                commentCount: count,
              ),
            ),
          ),
        ));
        final labels = [
          strings.postCountLabel(count),
          strings.likeCountLabel(count),
          strings.commentCountLabel(count),
        ];
        final style = Theme.of(tester.element(find.text(labels.last)))
            .textTheme
            .bodySmall!;
        for (final label in labels) {
          expect(label, label.toLowerCase());
          expect(label.contains(' '), isFalse);
          final box = tester.renderObject<RenderBox>(find.text(label).first);
          expect(box.size.height, lessThan(style.fontSize! * 2));
        }
        // The longest word gets the widest column (the test font is far
        // wider than Onest, so absolute widths are not asserted).
        double column(String label) => tester
            .getSize(find
                .ancestor(
                    of: find.text(label).first,
                    matching: find.byType(FittedBox))
                .first)
            .width;
        expect(tester.takeException(), isNull);
        if (labels.last.length > labels.first.length) {
          expect(column(labels.last), greaterThanOrEqualTo(column(labels.first)));
        }
      }
    });
  }

  testWidgets('a screen reader still hears that the likes were received',
      (tester) async {
    final strings = AppStrings.forLanguage(AppLanguage.russian);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ProfileSummaryCard(
          name: 'Бобур',
          strings: strings,
          observationCount: 3,
          likesReceived: 3,
          commentCount: 3,
        ),
      ),
    ));
    expect(find.text('поста'), findsOneWidget);
    expect(find.text('лайка'), findsOneWidget);
    expect(find.text('комментария'), findsOneWidget);
    expect(find.bySemanticsLabel(strings.likesReceived), findsOneWidget);
  });
}
