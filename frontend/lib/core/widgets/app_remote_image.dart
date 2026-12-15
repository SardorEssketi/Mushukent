import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_network_image_stub.dart'
    if (dart.library.io) 'app_network_image_io.dart' as network_image;

final String _mediaRetryToken =
    DateTime.now().microsecondsSinceEpoch.toString();

/// Returns a new cache key only for images served by Mushukistan media.
String? retryUrlForAppMedia(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host != 'media.mushukistan.uz') {
    return null;
  }
  final query = uri.query.isEmpty
      ? '_retry=$_mediaRetryToken'
      : '${uri.query}&_retry=$_mediaRetryToken';
  return uri.replace(query: query).toString();
}

/// The decode size in physical pixels for an image shown in a [logicalWidth] x [logicalHeight]
/// box (either may be null when unbounded), or null when nothing limits it.
///
/// A contained image is decoded to fit the box. A cropped ([BoxFit.cover]) image must not be
/// smaller than the box on its short side, and its proportions are unknown before it loads, so
/// it is decoded to fit a square twice the box's longer side: enough for photos up to 2:1.
@visibleForTesting
({int? width, int? height})? remoteImageDecodeSize({
  required double? logicalWidth,
  required double? logicalHeight,
  required BoxFit? fit,
  required double devicePixelRatio,
}) {
  int? physical(double? logical) {
    if (logical == null || !logical.isFinite || logical <= 0) return null;
    return math.max(1, (logical * devicePixelRatio).ceil());
  }

  final width = physical(logicalWidth);
  final height = physical(logicalHeight);
  if (width == null && height == null) return null;
  if (fit == BoxFit.cover || fit == BoxFit.fill) {
    final side = 2 * math.max<int>(width ?? 0, height ?? 0);
    return (width: side, height: side);
  }
  return (width: width, height: height);
}

/// The image provider [AppRemoteImage] uses for [url] in a box of [logicalSize]. Widgets that
/// need the same picture (the Feed's blurred backdrop) call this with the same arguments, so
/// the download and the decoded image are shared.
ImageProvider<Object> appRemoteImageProvider(
  String url, {
  Size? logicalSize,
  BoxFit? fit,
  double devicePixelRatio = 1,
}) {
  final provider = network_image.appNetworkImage(url);
  final size = remoteImageDecodeSize(
    logicalWidth: logicalSize?.width,
    logicalHeight: logicalSize?.height,
    fit: fit,
    devicePixelRatio: devicePixelRatio,
  );
  if (size == null) return provider;
  return ResizeImage(
    provider,
    width: size.width,
    height: size.height,
    policy: ResizeImagePolicy.fit,
  );
}

/// Loads a remote image at the size it is shown (APP-04): it is decoded for its box instead of
/// at full size, kept in a disk cache on devices (the browser's cache on the web), and a quiet
/// placeholder fills the box while it loads. A failed app-hosted image is retried once.
class AppRemoteImage extends StatelessWidget {
  const AppRemoteImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit,
    this.decodeFit,
    required this.errorBuilder,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit? fit;

  /// Decode as if shown with this fit instead of [fit]. A blurred backdrop uses the fit of the
  /// photo in front of it, so both share one download and one decoded image.
  final BoxFit? decodeFit;
  final ImageErrorWidgetBuilder errorBuilder;

  static bool _bounded(double? value) => value != null && value.isFinite;

  @override
  Widget build(BuildContext context) {
    if (_bounded(width) && _bounded(height)) {
      return _image(context, Size(width!, height!));
    }
    return LayoutBuilder(builder: (context, constraints) {
      final boxWidth = _bounded(width)
          ? width!
          : (constraints.hasBoundedWidth ? constraints.maxWidth : null);
      final boxHeight = _bounded(height)
          ? height!
          : (constraints.hasBoundedHeight ? constraints.maxHeight : null);
      return _image(
        context,
        boxWidth == null && boxHeight == null
            ? null
            : Size(boxWidth ?? double.infinity, boxHeight ?? double.infinity),
      );
    });
  }

  Widget _image(BuildContext context, Size? box) {
    final pixelRatio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    ImageProvider<Object> providerFor(String address) => appRemoteImageProvider(
          address,
          logicalSize: box,
          fit: decodeFit ?? fit,
          devicePixelRatio: pixelRatio,
        );
    return Image(
      image: providerFor(url),
      width: width,
      height: height,
      fit: fit,
      frameBuilder: _placeholderUntilLoaded,
      errorBuilder: (context, error, stackTrace) {
        final retryUrl = retryUrlForAppMedia(url);
        if (retryUrl == null) {
          return errorBuilder(context, error, stackTrace);
        }
        return Image(
          image: providerFor(retryUrl),
          width: width,
          height: height,
          fit: fit,
          frameBuilder: _placeholderUntilLoaded,
          errorBuilder: errorBuilder,
        );
      },
    );
  }

  Widget _placeholderUntilLoaded(
    BuildContext context,
    Widget child,
    int? frame,
    bool wasSynchronouslyLoaded,
  ) {
    if (wasSynchronouslyLoaded || frame != null) return child;
    return SizedBox(
      key: const ValueKey('app-remote-image-loading'),
      width: width,
      height: height,
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
    );
  }
}
