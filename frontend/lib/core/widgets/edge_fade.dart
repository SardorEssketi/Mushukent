import 'package:flutter/material.dart';

/// A short fade at the edges of a horizontal row that scrolls (chips, tabs,
/// layer pills), so a cut item reads as "scroll for more" instead of a hard
/// cut. An edge fades only while there is more content beyond it; a row that
/// fits, or one scrolled to its end, shows that end in full.
///
/// [child] is (or contains, as its first horizontal scrollable) the scrolling
/// row. Taps are not affected.
class EdgeFade extends StatefulWidget {
  const EdgeFade({super.key, required this.child, this.width = 24});

  final Widget child;

  /// Width of each fade.
  final double width;

  @override
  State<EdgeFade> createState() => EdgeFadeState();
}

class EdgeFadeState extends State<EdgeFade> {
  bool _left = false;
  bool _right = false;

  /// Whether the left and the right edge fade now.
  @visibleForTesting
  (bool, bool) get fading => (_left, _right);

  bool _onMetrics(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.horizontal) return false;
    final before = metrics.extentBefore > 0.5;
    final after = metrics.extentAfter > 0.5;
    // A right-to-left row starts at the right edge.
    final reversed = metrics.axisDirection == AxisDirection.left;
    final left = reversed ? after : before;
    final right = reversed ? before : after;
    if (left != _left || right != _right) {
      // Metrics can change during layout; repaint after it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _left = left;
            _right = right;
          });
        }
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // Always a ShaderMask, so the row keeps its element (and its scroll
    // offset) when an edge starts or stops fading.
    final child = ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) {
        final fade =
            rect.width <= 0 ? 0.0 : (widget.width / rect.width).clamp(0.0, 0.5);
        return LinearGradient(
          colors: [
            _left ? Colors.transparent : Colors.black,
            Colors.black,
            Colors.black,
            _right ? Colors.transparent : Colors.black,
          ],
          stops: [0, fade, 1 - fade, 1],
        ).createShader(rect);
      },
      child: widget.child,
    );
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _onMetrics(n.metrics, n.depth),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _onMetrics(n.metrics, n.depth),
        child: child,
      ),
    );
  }
}
