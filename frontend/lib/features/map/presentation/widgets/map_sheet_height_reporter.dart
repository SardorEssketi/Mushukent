import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Reports the laid-out height of a marker's preview (the floating card or
/// the place sheet), after the frame in which it changed. The map uses it to
/// keep the selected marker in the part of the map the preview leaves free.
class MapSheetHeightReporter extends SingleChildRenderObjectWidget {
  const MapSheetHeightReporter({
    super.key,
    required this.onHeight,
    required Widget super.child,
  });

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHeightReporter(onHeight);

  @override
  void updateRenderObject(
      BuildContext context, covariant RenderObject renderObject) {
    (renderObject as _RenderHeightReporter).onHeight = onHeight;
  }
}

class _RenderHeightReporter extends RenderProxyBox {
  _RenderHeightReporter(this.onHeight);

  ValueChanged<double> onHeight;
  double? _reported;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height == _reported) return;
    _reported = height;
    // Not during layout: the listener moves the map.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && _reported == height) onHeight(height);
    });
  }
}
