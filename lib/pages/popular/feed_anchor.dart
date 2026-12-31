import 'package:flutter/widgets.dart';

typedef FeedLayout = ({int columns, double rowHeight, double header});

/// Keep the same show in the first visible row when a fold changes the number
/// of columns. Fractional row offsets and partially collapsed headers matter.
class FeedAnchor {
  FeedLayout? _layout;
  int? _item;
  double? _projected;
  double? _pending;

  void layout(FeedLayout next, double pixels, int length) {
    final old = _layout;
    _layout = next;
    if (old == null || old.columns == next.columns || pixels <= 0 || length == 0) return;
    if (pixels < old.header || old.rowHeight <= 0) {
      _item = null;
      _pending = pixels / old.header * next.header;
      return;
    }
    final row = (pixels - old.header) / old.rowHeight;
    if (_projected == null || (_projected! - pixels).abs() > 1 || _item == null) {
      _item = (row.floor() * old.columns + old.columns ~/ 2).clamp(0, length - 1);
    }
    final nextRow = _item! ~/ next.columns;
    _projected = next.header + (nextRow + row - row.floor()) * next.rowHeight;
    _pending = _projected;
  }

  double? take() {
    final value = _pending;
    _pending = null;
    return value;
  }
}

/// Correct during viewport layout, before the destination grid gets painted.
class FeedScrollPhysics extends ScrollPhysics {
  const FeedScrollPhysics(this.anchor, {super.parent});
  final FeedAnchor anchor;

  @override
  FeedScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      FeedScrollPhysics(anchor, parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    final target = anchor.take();
    if (target != null) {
      return target.clamp(newPosition.minScrollExtent, newPosition.maxScrollExtent);
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition, newPosition: newPosition,
      isScrolling: isScrolling, velocity: velocity);
  }
}
