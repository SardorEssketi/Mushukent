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
}
