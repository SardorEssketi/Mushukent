import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/widgets/edge_fade.dart';

/// Whether the left and the right edge fade.
(bool, bool) _fades(WidgetTester tester) =>
    tester.state<EdgeFadeState>(find.byType(EdgeFade)).fading;

Future<void> _pump(WidgetTester tester, int count,
    {TextDirection direction = TextDirection.ltr}) async {
  tester.view.physicalSize = const Size(300, 200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: Scaffold(
        body: EdgeFade(
          child: SingleChildScrollView(
            key: const ValueKey('row'),
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < count; i++)
                SizedBox(width: 80, height: 40, child: Text('item $i')),
            ]),
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a row that fits does not fade', (tester) async {
    await _pump(tester, 2);
    expect(_fades(tester), (false, false));
  });

  testWidgets('only an edge with more content fades', (tester) async {
    await _pump(tester, 8);
    expect(_fades(tester), (false, true));

    await tester.drag(find.byKey(const ValueKey('row')), const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(_fades(tester), (true, true));

    await tester.drag(
        find.byKey(const ValueKey('row')), const Offset(-1000, 0));
    await tester.pumpAndSettle();
    expect(_fades(tester), (true, false));
  });

  testWidgets('a right-to-left row fades on its left first', (tester) async {
    await _pump(tester, 8, direction: TextDirection.rtl);
    expect(_fades(tester), (true, false));
  });

  testWidgets('the row keeps its scroll offset when the fade changes',
      (tester) async {
    await _pump(tester, 8);
    await tester.drag(find.byKey(const ValueKey('row')), const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(find.text('item 0'), findsOneWidget);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .pixels;
    expect(position, greaterThan(0));
  });
}
