import 'package:flutter/widgets.dart';

/// Marks a subtree as serious: the lost-pet and help-post detail screens.
///
/// Inside serious mode the playful layer is off: no stickers, no mascot, no
/// rotation, no accent fields, no jokes. [Sticker] and [AppMascot] check this
/// themselves: in debug builds they throw if placed under a serious screen, in
/// release they render nothing. See `docs/design/DESIGN_SYSTEM.md`, "Serious
/// mode".
class SeriousMode extends InheritedWidget {
  const SeriousMode({super.key, required super.child});

  /// Whether [context] is inside a serious screen.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SeriousMode>() != null;

  /// Fails loudly in debug when a playful [widget] is built in serious mode.
  /// Returns true when the caller must render nothing.
  static bool forbids(BuildContext context, String widget) {
    if (!of(context)) return false;
    assert(() {
      throw FlutterError.fromParts([
        ErrorSummary('$widget inside SeriousMode.'),
        ErrorDescription(
          'Lost-pet and help-post screens are serious: no stickers, mascot '
          'or other playful elements on or next to that content.',
        ),
      ]);
    }());
    return true;
  }

  @override
  bool updateShouldNotify(SeriousMode oldWidget) => false;
}
