import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_design_tokens.dart';
import 'serious_mode.dart';

/// The die-cut sticker shapes. Vector paths drawn in code (no image assets).
enum StickerKind { paw, heart, bubble, fish, house, pin, bowl }

/// A small die-cut sticker: a flat shape with a white outline and a 1 px
/// offset shadow, slightly rotated.
///
/// Rules (see `docs/design/DESIGN_SYSTEM.md`, "Stickers"): chrome only, at most
/// three per screen, never on or next to lost or help content, no runtime
/// blur. Decorative: hidden from screen readers. It refuses to render inside
/// [SeriousMode].
class Sticker extends StatelessWidget {
  const Sticker(
    this.kind, {
    super.key,
    this.size = 32,
    this.angle = 0,
    this.color,
  });

  final StickerKind kind;
  final double size;

  /// Rotation in degrees, kept within -10..10.
  final double angle;

  /// The fill; defaults to the kind's own colour from the sticker palette.
  final Color? color;

  /// Sticker palette: decoration only, never red, amber or green (status).
  static const sky = Color(0xFF7DB7DA);
  static const pink = Color(0xFFF2A2B1);
  static const peach = Color(0xFFFFB38A);

  Color _defaultColor() => switch (kind) {
        StickerKind.paw => AppPalette.accent,
        StickerKind.heart => pink,
        StickerKind.bubble => sky,
        StickerKind.fish => sky,
        StickerKind.house => peach,
        StickerKind.pin => AppPalette.accent,
        StickerKind.bowl => peach,
      };

  @override
  Widget build(BuildContext context) {
    if (SeriousMode.forbids(context, 'Sticker')) {
      return const SizedBox.shrink();
    }
    final clamped = angle.clamp(-10.0, 10.0);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: Transform.rotate(
          angle: clamped * math.pi / 180,
          child: CustomPaint(
            size: Size.square(size),
            painter: _StickerPainter(kind, color ?? _defaultColor()),
          ),
        ),
      ),
    );
  }
}

class _StickerPainter extends CustomPainter {
  _StickerPainter(this.kind, this.color);

  final StickerKind kind;
  final Color color;

  static const _shadow = Color(0x47221A14);

  @override
  void paint(Canvas canvas, Size size) {
    // Shapes are drawn in a 24 x 24 box with a 3-unit margin for the outline.
    final scale = size.width / 24;
    canvas.save();
    canvas.scale(scale);
    final shape = _shape(kind);
    // A 2.6 px white outline, half of it under the fill.
    final outline = 2.6 / scale;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = outline * 2;
    canvas.drawPath(
      shape.shift(Offset(0, 1 / scale)),
      Paint()..color = _shadow,
    );
    canvas.drawPath(
      shape.shift(Offset(0, 1 / scale)),
      stroke..color = _shadow,
    );
    canvas.drawPath(shape, stroke..color = Colors.white);
    canvas.drawPath(shape, Paint()..color = color);
    final detail = _detail(kind);
    if (detail != null) {
      canvas.drawPath(detail, Paint()..color = Colors.white);
    }
    canvas.restore();
  }

  static Path _shape(StickerKind kind) {
    switch (kind) {
      case StickerKind.paw:
        return Path()
          ..addOval(const Rect.fromLTWH(6.5, 11, 11, 9))
          ..addOval(const Rect.fromLTWH(3.5, 7.5, 4, 5))
          ..addOval(const Rect.fromLTWH(7.5, 4, 4, 5.5))
          ..addOval(const Rect.fromLTWH(12.5, 4, 4, 5.5))
          ..addOval(const Rect.fromLTWH(16.5, 7.5, 4, 5));
      case StickerKind.heart:
        return Path()
          ..moveTo(12, 20.5)
          ..cubicTo(5, 15.5, 3, 12, 3, 8.8)
          ..cubicTo(3, 5.8, 5.3, 3.8, 8, 3.8)
          ..cubicTo(9.8, 3.8, 11.2, 4.8, 12, 6.2)
          ..cubicTo(12.8, 4.8, 14.2, 3.8, 16, 3.8)
          ..cubicTo(18.7, 3.8, 21, 5.8, 21, 8.8)
          ..cubicTo(21, 12, 19, 15.5, 12, 20.5)
          ..close();
      case StickerKind.bubble:
        return Path()
          ..addRRect(RRect.fromLTRBR(3, 4, 21, 16, const Radius.circular(5)))
          ..moveTo(7, 15)
          ..lineTo(6, 20.5)
          ..lineTo(11.5, 15.5)
          ..close();
      case StickerKind.fish:
        return Path()
          ..addOval(const Rect.fromLTWH(3, 7, 14, 10))
          ..moveTo(15.5, 12)
          ..lineTo(21.5, 7.5)
          ..lineTo(21.5, 16.5)
          ..close();
      case StickerKind.house:
        return Path()
          ..moveTo(12, 3.5)
          ..lineTo(21, 11)
          ..lineTo(19, 11)
          ..lineTo(19, 20)
          ..lineTo(5, 20)
          ..lineTo(5, 11)
          ..lineTo(3, 11)
          ..close();
      case StickerKind.pin:
        return Path()
          ..moveTo(12, 21)
          ..cubicTo(7.5, 16, 5, 12.5, 5, 9.5)
          ..cubicTo(5, 5.6, 8.1, 3, 12, 3)
          ..cubicTo(15.9, 3, 19, 5.6, 19, 9.5)
          ..cubicTo(19, 12.5, 16.5, 16, 12, 21)
          ..close();
      case StickerKind.bowl:
        return Path()
          ..addOval(const Rect.fromLTWH(7, 5, 4, 4))
          ..addOval(const Rect.fromLTWH(11, 4, 4, 4))
          ..addOval(const Rect.fromLTWH(13.5, 7, 3.5, 3.5))
          ..moveTo(3, 11)
          ..lineTo(21, 11)
          ..cubicTo(21, 16.5, 17, 19.5, 12, 19.5)
          ..cubicTo(7, 19.5, 3, 16.5, 3, 11)
          ..close();
    }
  }

  static Path? _detail(StickerKind kind) => switch (kind) {
        StickerKind.bubble => Path()
          ..addOval(const Rect.fromLTWH(7.5, 8.8, 2.4, 2.4))
          ..addOval(const Rect.fromLTWH(10.8, 8.8, 2.4, 2.4))
          ..addOval(const Rect.fromLTWH(14.1, 8.8, 2.4, 2.4)),
        StickerKind.fish => Path()
          ..addOval(const Rect.fromLTWH(6, 10, 2.2, 2.2)),
        StickerKind.house => Path()
          ..addRRect(RRect.fromLTRBR(10, 14, 14, 20, const Radius.circular(1))),
        StickerKind.pin => Path()..addOval(const Rect.fromLTWH(9.5, 7, 5, 5)),
        _ => null,
      };

  @override
  bool shouldRepaint(_StickerPainter old) =>
      old.kind != kind || old.color != color;
}
