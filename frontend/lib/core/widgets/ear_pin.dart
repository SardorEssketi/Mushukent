import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'app_remote_image.dart';
import 'cat_head.dart';

/// Colours of one ear pin: the ring and ears, the fill behind a missing
/// photo, an optional thin outline (amber on light tiles) and whether the
/// ears get a soft inner ear (plain cat pins only; lost and help stay plain).
@immutable
class EarPinColors {
  const EarPinColors({
    required this.ring,
    required this.fill,
    this.outline,
    this.innerEar,
  });

  final Color ring;
  final Color fill;
  final Color? outline;
  final Color? innerEar;

  @override
  bool operator ==(Object other) =>
      other is EarPinColors &&
      other.ring == ring &&
      other.fill == fill &&
      other.outline == outline &&
      other.innerEar == innerEar;

  @override
  int get hashCode => Object.hash(ring, fill, outline, innerEar);
}

/// Sizes of an ear pin of a given circle [diameter]: the circle sits at the
/// bottom of a box `diameter` wide and [height] high; the ears rise above it.
class EarPinGeometry {
  const EarPinGeometry._();

  static double rise(double diameter) => CatHeadGeometry.earRise(diameter);

  static double height(double diameter) => rise(diameter) + diameter;

  /// The status ring inside the circle.
  static double ringWidth(double diameter) => diameter >= 56 ? 4 : 3;

  /// Room around the pin in the cached picture for the outline and shadow.
  static const pad = 2.0;

  /// The crisp drop under the pin (no blur).
  static const shadowOffset = 1.5;
  static const shadowColor = Color(0x47221A14);

  static Rect circle(double diameter) =>
      Rect.fromLTWH(0, rise(diameter), diameter, diameter);

  /// The inner ears, in the 100 x 100 unit box [CatHeadGeometry.ears] uses.
  static Path innerEars(Rect circle) {
    final box = Rect.fromLTWH(
      circle.left,
      circle.top - rise(circle.height),
      circle.width,
      circle.height,
    );
    Offset p(double x, double y) =>
        Offset(box.left + box.width * x / 100, box.top + box.height * y / 100);
    return Path()
      ..addPolygon([p(11, 24), p(12.5, 11), p(24, 20)], true)
      ..addPolygon([p(89, 24), p(87.5, 11), p(76, 20)], true);
  }
}

/// Paints the pin (shadow, outline, ring with ears, the photo or the fill)
/// with the circle of [diameter] at [EarPinGeometry.circle].
void paintEarPin(
  Canvas canvas,
  double diameter,
  EarPinColors colors, {
  ui.Image? photo,
}) {
  final circle = EarPinGeometry.circle(diameter);
  final outline = CatHeadGeometry.pinOutline(circle);
  canvas.drawPath(
    outline.shift(const Offset(0, EarPinGeometry.shadowOffset)),
    Paint()..color = EarPinGeometry.shadowColor,
  );
  if (colors.outline != null) {
    // Half of the stroke shows outside the pin: a 1 px line.
    canvas.drawPath(
      outline,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = colors.outline!,
    );
  }
  canvas.drawPath(outline, Paint()..color = colors.ring);
  if (colors.innerEar != null) {
    canvas.drawPath(
      EarPinGeometry.innerEars(circle),
      Paint()..color = colors.innerEar!,
    );
  }
  final inner = circle.deflate(EarPinGeometry.ringWidth(diameter));
  if (photo == null) {
    canvas.drawOval(inner, Paint()..color = colors.fill);
    return;
  }
  canvas.save();
  canvas.clipPath(Path()..addOval(inner));
  canvas.drawRect(inner, Paint()..color = colors.fill);
  paintImage(
    canvas: canvas,
    rect: inner,
    image: photo,
    fit: BoxFit.cover,
    filterQuality: FilterQuality.medium,
  );
  canvas.restore();
}

/// Rendered ear pins, one picture per photo, colours, size and pixel ratio.
///
/// A pin is clipped and painted once into an image here; on the map it is
/// then drawn as that image, so panning never clips or re-paints a pin.
class EarPinCache {
  EarPinCache._();

  // Insertion-ordered: the first key is the least recently used.
  static final _images = <Object, ui.Image>{};

  /// About 70 KB each at 2.6x; the map shows well under this many at once.
  static int maxEntries = 256;

  @visibleForTesting
  static int debugRenderCount = 0;

  @visibleForTesting
  static int get length => _images.length;

  @visibleForTesting
  static void clear() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }

  /// A clone of the cached picture for [key] (the caller disposes it), or
  /// null.
  static ui.Image? lookup(Object key) {
    final image = _images.remove(key);
    if (image == null) return null;
    _images[key] = image;
    return image.clone();
  }

  /// Renders the pin for [key], keeps it and returns a clone of it.
  static ui.Image render(
    Object key, {
    required double diameter,
    required double devicePixelRatio,
    required EarPinColors colors,
    ui.Image? photo,
  }) {
    final cached = lookup(key);
    if (cached != null) return cached;
    debugRenderCount++;
    final logical = EarPinImage.pictureSize(diameter);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(devicePixelRatio)
      ..translate(EarPinGeometry.pad, EarPinGeometry.pad);
    paintEarPin(canvas, diameter, colors, photo: photo);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (logical.width * devicePixelRatio).ceil(),
      (logical.height * devicePixelRatio).ceil(),
    );
    picture.dispose();
    _images[key] = image;
    while (_images.length > maxEntries) {
      final oldest = _images.keys.first;
      _images.remove(oldest)!.dispose();
    }
    return image.clone();
  }
}

/// An ear pin drawn from [EarPinCache]: the round photo (loaded through
/// [appRemoteImageProvider], the same path and decode size as
/// `AppRemoteImage`) inside the ring, with ears. While the photo loads the pin
/// shows the ring and the fill; without a photo, or when it fails, [fallback]
/// (an icon) sits in the circle.
///
/// The widget is [diameter] wide and [EarPinGeometry.height] high.
class EarPinImage extends StatefulWidget {
  const EarPinImage({
    super.key,
    required this.diameter,
    required this.colors,
    this.photoUrl,
    this.fallback,
  });

  final double diameter;
  final EarPinColors colors;
  final String? photoUrl;
  final Widget? fallback;

  /// The logical size of the cached picture, with room for the outline and
  /// the shadow.
  static Size pictureSize(double diameter) => Size(
        diameter + 2 * EarPinGeometry.pad,
        EarPinGeometry.height(diameter) +
            2 * EarPinGeometry.pad +
            EarPinGeometry.shadowOffset,
      );

  @override
  State<EarPinImage> createState() => _EarPinImageState();
}

typedef _PinKey = (Object?, double, double, EarPinColors);

class _EarPinImageState extends State<EarPinImage> {
  ui.Image? _image;
  bool _failed = false;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  _PinKey? _shownKey;
  _PinKey? _pendingKey;
  bool _resolving = false;

  String? get _url {
    final url = widget.photoUrl?.trim();
    return url == null || url.isEmpty ? null : url;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(EarPinImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoUrl != widget.photoUrl) _failed = false;
    _update();
  }

  ImageProvider<Object> _provider(String url, double pixelRatio) =>
      appRemoteImageProvider(
        url,
        logicalSize: Size.square(widget.diameter),
        fit: BoxFit.cover,
        devicePixelRatio: pixelRatio,
      );

  void _update() {
    final pixelRatio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final url = _url;
    if (url != null && !_failed) {
      final provider = _provider(url, pixelRatio);
      final key = (provider, widget.diameter, pixelRatio, widget.colors);
      if (key == _shownKey || key == _pendingKey) return;
      final cached = EarPinCache.lookup(key);
      if (cached != null) {
        _stopListening();
        _show(key, cached);
        return;
      }
      // The ring and fill while the photo loads.
      _showPlain(pixelRatio);
      _listen(provider, key, pixelRatio, retryUrl: retryUrlForAppMedia(url));
      return;
    }
    _stopListening();
    _showPlain(pixelRatio);
  }

  void _showPlain(double pixelRatio) {
    final key = (null, widget.diameter, pixelRatio, widget.colors);
    if (key == _shownKey) return;
    _show(
      key,
      EarPinCache.render(
        key,
        diameter: widget.diameter,
        devicePixelRatio: pixelRatio,
        colors: widget.colors,
      ),
    );
  }

  void _show(_PinKey key, ui.Image image) {
    _image?.dispose();
    _image = image;
    _shownKey = key;
  }

  void _listen(
    ImageProvider<Object> provider,
    _PinKey key,
    double pixelRatio, {
    String? retryUrl,
  }) {
    _stopListening();
    final stream = provider.resolve(ImageConfiguration(
      devicePixelRatio: pixelRatio,
    ));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        final image = EarPinCache.render(
          key,
          diameter: key.$2,
          devicePixelRatio: pixelRatio,
          colors: key.$4,
          photo: info.image,
        );
        info.dispose();
        _stopListening();
        if (!mounted) {
          image.dispose();
          return;
        }
        // A photo already in the image cache arrives at once, inside this
        // build; otherwise the pin rebuilds.
        if (_resolving) {
          _show(key, image);
        } else {
          setState(() => _show(key, image));
        }
      },
      onError: (error, stackTrace) {
        _stopListening();
        if (!mounted) return;
        if (retryUrl != null) {
          // A failed app-hosted image is tried once more, as AppRemoteImage
          // does.
          _listen(_provider(retryUrl, pixelRatio), key, pixelRatio);
          return;
        }
        void fail() {
          _failed = true;
          _showPlain(pixelRatio);
        }

        _resolving ? fail() : setState(fail);
      },
    );
    _stream = stream;
    _listener = listener;
    _pendingKey = key;
    _resolving = true;
    try {
      stream.addListener(listener);
    } finally {
      _resolving = false;
    }
  }

  void _stopListening() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
    _pendingKey = null;
  }

  @override
  void dispose() {
    _stopListening();
    _image?.dispose();
    _image = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picture = EarPinImage.pictureSize(widget.diameter);
    final showFallback = (_url == null || _failed) && widget.fallback != null;
    final circle = EarPinGeometry.circle(widget.diameter);
    return SizedBox(
      width: widget.diameter,
      height: EarPinGeometry.height(widget.diameter),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -EarPinGeometry.pad,
            top: -EarPinGeometry.pad,
            width: picture.width,
            height: picture.height,
            child: RawImage(
              image: _image,
              width: picture.width,
              height: picture.height,
              fit: BoxFit.fill,
              // Rendered at the device's pixel ratio, so it is drawn about
              // 1:1: bilinear is enough, no mipmaps.
              filterQuality: FilterQuality.low,
            ),
          ),
          if (showFallback)
            Positioned.fromRect(rect: circle, child: widget.fallback!),
        ],
      ),
    );
  }
}

/// A plain circle with ears (a cluster): [color] with an [outline] around
/// the whole shape. Painted from paths only, no clip; a [RepaintBoundary]
/// keeps the picture while the map pans.
class EarDiskPainter extends CustomPainter {
  const EarDiskPainter({
    required this.color,
    this.outline,
    this.outlineWidth = 3,
  });

  final Color color;
  final Color? outline;
  final double outlineWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final circle = EarPinGeometry.circle(size.width);
    final path = CatHeadGeometry.pinOutline(circle);
    canvas.drawPath(
      path.shift(const Offset(0, EarPinGeometry.shadowOffset)),
      Paint()..color = EarPinGeometry.shadowColor,
    );
    if (outline != null) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = outlineWidth * 2
          ..strokeJoin = StrokeJoin.round
          ..color = outline!,
      );
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(EarDiskPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.outline != outline ||
      oldDelegate.outlineWidth != outlineWidth;
}
