import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mushukistan_frontend/core/theme/app_design_tokens.dart';
import 'package:mushukistan_frontend/core/theme/app_theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Opacity of a field's hint: 1 while it is shown, 0 while it is hidden.
double _hintOpacity(WidgetTester tester, String hint) => tester
    .widget<AnimatedOpacity>(find.ancestor(
        of: find.text(hint), matching: find.byType(AnimatedOpacity)))
    .opacity;

void main() {
  for (final entry
      in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
    group('${entry.key} theme', () {
      final scheme = entry.value.colorScheme;

      test('text and action pairs meet WCAG AA contrast', () {
        final pairs = <String, (Color, Color)>{
          'onSurface/surface': (scheme.onSurface, scheme.surface),
          'onSurface/background': (
            scheme.onSurface,
            scheme.surfaceContainerLowest
          ),
          'onSurfaceVariant/surface': (scheme.onSurfaceVariant, scheme.surface),
          'onPrimary/primary': (scheme.onPrimary, scheme.primary),
          'primary/background': (scheme.primary, scheme.surfaceContainerLowest),
          'onPrimaryContainer/primaryContainer': (
            scheme.onPrimaryContainer,
            scheme.primaryContainer
          ),
          'onSecondaryContainer/secondaryContainer': (
            scheme.onSecondaryContainer,
            scheme.secondaryContainer
          ),
          'onError/error': (scheme.onError, scheme.error),
          'onInverseSurface/inverseSurface': (
            scheme.onInverseSurface,
            scheme.inverseSurface
          ),
        };
        pairs.forEach((name, pair) {
          expect(_contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5),
              reason: name);
        });
      });

      test('uses the bundled brand typeface and 48dp controls', () {
        final theme = entry.value;
        expect(theme.textTheme.bodyMedium?.fontFamily, AppTheme.fontFamily);
        final size = theme.filledButtonTheme.style?.minimumSize?.resolve({});
        expect(size?.height, greaterThanOrEqualTo(48));
      });
    });
  }

  for (final entry
      in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
    group('${entry.key} theme form fields', () {
      final theme = entry.value;
      final scheme = theme.colorScheme;
      final input = theme.inputDecorationTheme;

      test('a label is persistent, 12 to 13 px and readable', () {
        expect(input.floatingLabelBehavior, FloatingLabelBehavior.always);
        expect(input.filled, isTrue);
        expect(input.fillColor, scheme.surfaceContainer);
        final states = <String, Set<WidgetState>>{
          'resting': {},
          'focused': {WidgetState.focused},
          'error': {WidgetState.error},
        };
        states.forEach((name, state) {
          final style =
              WidgetStateProperty.resolveAs(input.floatingLabelStyle!, state);
          // Material draws a floated label at 0.75 of its font size.
          expect(style.fontSize! * 0.75, inInclusiveRange(12, 13),
              reason: name);
          // The label sits over the field's top edge: half on the page,
          // half on the field's fill.
          for (final background in [
            scheme.surfaceContainerLowest,
            scheme.surfaceContainer,
          ]) {
            expect(_contrast(style.color!, background),
                greaterThanOrEqualTo(4.5),
                reason: '$name on $background');
          }
        });
        expect(
          WidgetStateProperty.resolveAs(input.floatingLabelStyle!, {}).color,
          scheme.onSurfaceVariant,
        );
      });

      testWidgets('labels stay floated; a hint alone stays a hint',
          (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            maxScaleFactor: 2,
            child: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: const [
                  TextField(
                    key: ValueKey('labelled'),
                    decoration: InputDecoration(
                        labelText: 'Name', hintText: 'For example, Milo'),
                  ),
                  SizedBox(height: 24),
                  TextField(
                    key: ValueKey('hint-only'),
                    decoration: InputDecoration(hintText: 'Search'),
                  ),
                  SizedBox(height: 24),
                  TextField(
                    key: ValueKey('multiline'),
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: 'About you, a longer label than the field',
                      prefixIcon: Icon(Icons.notes_outlined),
                      suffixIcon: Icon(Icons.clear),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ));
        expect(tester.takeException(), isNull);

        // Empty and not focused: the label is already over the top edge, and
        // the hint is visible under it.
        final field = tester.getRect(find.byKey(const ValueKey('labelled')));
        final label = tester.getRect(find.text('Name'));
        expect(label.center.dy, closeTo(field.top, 6));
        expect(_hintOpacity(tester, 'For example, Milo'), 1);
        expect(_hintOpacity(tester, 'Search'), 1);

        // Multi-line with icons: the label stays on the top edge too, and a
        // long label does not leave the field.
        final multiline =
            tester.getRect(find.byKey(const ValueKey('multiline')));
        final longLabel = tester
            .getRect(find.text('About you, a longer label than the field'));
        expect(longLabel.center.dy, closeTo(multiline.top, 6));
        expect(longLabel.left, greaterThanOrEqualTo(multiline.left));

        await tester.enterText(
            find.byKey(const ValueKey('labelled')), 'Barsik');
        await tester.pump();
        expect(find.text('Name'), findsOneWidget);
        // Focused with text: still in the same place.
        expect(tester.getRect(find.text('Name')).top, closeTo(label.top, 1));
      });
    });
  }

  test('breakpoints switch navigation at tablet and desktop widths', () {
    expect(AppBreakpoints.isMedium(390), isFalse);
    expect(AppBreakpoints.isMedium(768), isTrue);
    expect(AppBreakpoints.isExpanded(768), isFalse);
    expect(AppBreakpoints.isExpanded(1440), isTrue);
  });
}
