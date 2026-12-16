import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../theme/app_design_tokens.dart';
import '../theme/app_theme.dart';

/// The size of an Instagram Story background, in pixels.
const storyCardSize = Size(1080, 1920);

/// What an Instagram Story card shows. Built only from public fields (a name or title, a short
/// caption and the page's link), never from a description or a contact (docs/CONTACT_PRIVACY.md).
class StoryCardData {
  const StoryCardData({
    required this.headline,
    required this.caption,
    required this.linkLabel,
    required this.accent,
  });

  /// The cat's or pet's name, or the topic title.
  final String headline;

  /// A short line above the headline («Помогите найти», «Ищет дом»...).
  final String caption;

  /// The page address without the scheme, e.g. `mushukistan.uz/lost-pets/<id>`.
  final String linkLabel;

  /// The caption pill's colour.
  final Color accent;
}

/// Draws the story card: the photo cover-cropped over the whole card (or a branded background
/// when there is none), the logo with the app name at the top and the caption, headline and link
/// at the bottom, all inside Instagram's safe area. Pure: no network, no files.
Future<ui.Image> renderStoryCard(
  StoryCardData data, {
  ui.Image? photo,
  ui.Image? logo,
}) {
  const size = storyCardSize;
  final rect = Offset.zero & size;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, rect);

  if (photo != null) {
    paintImage(
      canvas: canvas,
      rect: rect,
      image: photo,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
    );
    // Scrims keep the logo and the text readable on any photo.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, 480),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          const Offset(0, 480),
          [const Color(0x8C000000), const Color(0x00000000)],
        ),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.45, size.width, size.height * 0.55),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height * 0.45),
          Offset(0, size.height),
          [const Color(0x00000000), const Color(0xD9000000)],
        ),
    );
  } else {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width, size.height),
          [AppPalette.ink2, AppPalette.ink],
        ),
    );
    if (logo != null) {
      // A large, faint logo fills the empty card.
      const side = 560.0;
      final logoRect = Rect.fromCenter(
        center: Offset(size.width / 2, size.height * 0.33),
        width: side,
        height: side,
      );
      canvas.saveLayer(
        logoRect,
        Paint()..color = const Color(0x40FFFFFF),
      );
      _paintLogo(canvas, logo, logoRect);
      canvas.restore();
    }
  }

  // Top: logo and app name, below Instagram's own top bar.
  const top = 200.0;
  const side = 96.0;
  var nameLeft = 72.0;
  if (logo != null) {
    _paintLogo(canvas, logo, const Rect.fromLTWH(72, top, side, side));
    nameLeft = 72 + side + 28;
  }
  final appName = _text(
    'Mushukistan',
    size: 52,
    weight: FontWeight.w800,
    family: AppTheme.displayFamily,
    maxWidth: size.width - nameLeft - 72,
  );
  appName.paint(canvas, Offset(nameLeft, top + (side - appName.height) / 2));
  appName.dispose();

  // Bottom: caption pill, headline and link, above Instagram's reply bar.
  const left = 72.0;
  final maxWidth = size.width - 2 * left;
  final link = _text(
    data.linkLabel,
    size: 36,
    color: const Color(0xD9FFFFFF),
    maxWidth: maxWidth,
    maxLines: 2,
  );
  final headline = _text(
    data.headline,
    size: 96,
    weight: FontWeight.w800,
    family: AppTheme.displayFamily,
    maxWidth: maxWidth,
    maxLines: 3,
    height: 1.1,
  );
  final caption = _text(
    data.caption,
    size: 40,
    weight: FontWeight.w700,
    family: AppTheme.displayFamily,
    maxWidth: maxWidth - 64,
    maxLines: 1,
  );
  var y = size.height - 300 - link.height;
  link.paint(canvas, Offset(left, y));
  y -= 36 + headline.height;
  headline.paint(canvas, Offset(left, y));
  final pill = Rect.fromLTWH(
    left,
    y - 32 - (caption.height + 32),
    caption.width + 64,
    caption.height + 32,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(pill, Radius.circular(pill.height / 2)),
    Paint()..color = data.accent,
  );
  caption.paint(canvas, pill.topLeft + const Offset(32, 16));
  for (final painter in [link, headline, caption]) {
    painter.dispose();
  }

  final picture = recorder.endRecording();
  return picture
      .toImage(size.width.toInt(), size.height.toInt())
      .whenComplete(picture.dispose);
}

/// [renderStoryCard] as PNG bytes.
Future<Uint8List> renderStoryCardPng(
  StoryCardData data, {
  ui.Image? photo,
  ui.Image? logo,
}) async {
  final image = await renderStoryCard(data, photo: photo, logo: logo);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('PNG encoding failed');
    return bytes.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

void _paintLogo(Canvas canvas, ui.Image logo, Rect rect) {
  canvas.save();
  canvas.clipRRect(
    RRect.fromRectAndRadius(rect, Radius.circular(rect.width * 0.22)),
  );
  paintImage(
    canvas: canvas,
    rect: rect,
    image: logo,
    fit: BoxFit.cover,
    filterQuality: FilterQuality.high,
  );
  canvas.restore();
}

TextPainter _text(
  String text, {
  required double size,
  required double maxWidth,
  FontWeight weight = FontWeight.w500,
  String family = AppTheme.fontFamily,
  Color color = const Color(0xFFFFFFFF),
  int? maxLines,
  double? height,
}) {
  return TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: family,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  )..layout(maxWidth: maxWidth);
}
