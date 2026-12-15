import 'package:flutter/material.dart';

import 'serious_mode.dart';

/// The mascot: the app icon's cat in the icon's own colours (cream with a
/// dark-green die-cut outline), cut out of `assets/app_icon.png` by
/// `tool/make_mascot.py` into `assets/mascot.png`. Never redrawn, recoloured,
/// posed or animated.
///
/// Decorative: hidden from screen readers. It refuses to render inside
/// [SeriousMode].
class AppMascot extends StatelessWidget {
  const AppMascot({super.key, this.height = 96});

  static const asset = 'assets/mascot.png';

  /// The source image's width / height.
  static const aspectRatio = 419 / 480;

  final double height;

  @override
  Widget build(BuildContext context) {
    if (SeriousMode.forbids(context, 'AppMascot')) {
      return const SizedBox.shrink();
    }
    return ExcludeSemantics(
      child: Image.asset(
        asset,
        height: height,
        width: height * aspectRatio,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      ),
    );
  }
}
