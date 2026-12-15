import 'dart:typed_data';

import 'package:flutter/material.dart';

/// The brand's cat-head geometry: a rounded square with two ears.
///
/// One source for every place the shape appears, so it never drifts: the
/// central Add button ([CatHeadBorder]) and the ears of the map photo pins and
/// clusters ([CatHeadGeometry.pinOutline]). Coordinates are in a 100 x 100 box,
/// scaled to the target rectangle.
class CatHeadGeometry {
  const CatHeadGeometry._();

  /// The whole head: ears plus a rounded body, filling the box.
  static Path head(Rect rect) {
    final p = Path()
      ..moveTo(50, 17)
      ..cubicTo(61, 17, 69, 18, 75, 20)
      ..lineTo(86, 4.5)
      ..cubicTo(88, 2, 91.5, 3, 91.8, 6.2)
      ..lineTo(93.5, 27)
      ..cubicTo(97.5, 33, 100, 41, 100, 53)
      ..lineTo(100, 72)
      ..cubicTo(100, 90, 90, 100, 72, 100)
      ..lineTo(28, 100)
      ..cubicTo(10, 100, 0, 90, 0, 72)
      ..lineTo(0, 53)
      ..cubicTo(0, 41, 2.5, 33, 6.5, 27)
      ..lineTo(8.2, 6.2)
      ..cubicTo(8.5, 3, 12, 2, 14, 4.5)
      ..lineTo(25, 20)
      ..cubicTo(31, 18, 39, 17, 50, 17)
      ..close();
    return _fit(p, rect);
  }

  /// The two ears alone, in the same proportions as [head], placed on top of
  /// a circle with the given bounds (a photo pin or a cluster).
  static Path ears(Rect circle) {
    final left = Path()
      ..moveTo(3, 40)
      ..lineTo(8.2, 6.2)
      ..cubicTo(8.5, 3, 12, 2, 14, 4.5)
      ..lineTo(38, 30)
      ..close();
    final right = Path()
      ..moveTo(97, 40)
      ..lineTo(91.8, 6.2)
      ..cubicTo(91.5, 3, 88, 2, 86, 4.5)
      ..lineTo(62, 30)
      ..close();
    final both = Path()
      ..addPath(left, Offset.zero)
      ..addPath(right, Offset.zero);
    // The ear tips rise 22 % of the diameter above the circle.
    final box = Rect.fromLTWH(
      circle.left,
      circle.top - circle.height * 0.22,
      circle.width,
      circle.height,
    );
    return _fit(both, box);
  }

  /// A circle with ears: the outline of a map photo pin or cluster.
  static Path pinOutline(Rect circle) => Path.combine(
        PathOperation.union,
        Path()..addOval(circle),
        ears(circle),
      );

  /// How far the ears rise above a circle of [diameter].
  static double earRise(double diameter) => diameter * 0.22;

  static Path _fit(Path unit, Rect rect) {
    final sx = rect.width / 100;
    final sy = rect.height / 100;
    // Column-major 4 x 4: scale, then translate to the rectangle.
    return unit.transform(Float64List.fromList([
      sx, 0, 0, 0, //
      0, sy, 0, 0, //
      0, 0, 1, 0, //
      rect.left, rect.top, 0, 1, //
    ]));
  }
}

/// The cat-head shape as a border, for the central Add button in the bottom
/// bar and the navigation rail. Avatars stay round; the active tab stays the
/// apricot pill.
class CatHeadBorder extends OutlinedBorder {
  const CatHeadBorder({super.side});

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.strokeInset);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      CatHeadGeometry.head(rect.deflate(side.strokeInset));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      CatHeadGeometry.head(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawPath(
      CatHeadGeometry.head(rect.deflate(side.strokeInset / 2)),
      side.toPaint(),
    );
  }

  @override
  CatHeadBorder copyWith({BorderSide? side}) =>
      CatHeadBorder(side: side ?? this.side);

  @override
  ShapeBorder scale(double t) => CatHeadBorder(side: side.scale(t));

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is CatHeadBorder) {
      return CatHeadBorder(side: BorderSide.lerp(a.side, side, t));
    }
    return super.lerpFrom(a, t);
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is CatHeadBorder) {
      return CatHeadBorder(side: BorderSide.lerp(side, b.side, t));
    }
    return super.lerpTo(b, t);
  }

  @override
  bool operator ==(Object other) =>
      other is CatHeadBorder && other.side == side;

  @override
  int get hashCode => side.hashCode;
}
