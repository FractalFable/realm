import 'package:flutter/widgets.dart';

import '../theme/realm_theme.dart';

/// Gives everything that scrolls a bar in the operator's color. It is there
/// where people have a mouse, and only while they scroll.
class RealmScrollBehavior extends ScrollBehavior {
  /// Creates the bars, [inset] away from the edge of what scrolls.
  const RealmScrollBehavior({this.inset = 3});

  /// The room between a bar and the edge. It needs more where the edge is cut
  /// at a slant, or the bar is cut off with it.
  final double inset;

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (getPlatform(context)) {
      case .android || .fuchsia || .iOS:
        return child;
      case .linux || .macOS || .windows:
        final style = RealmStyle.of(context);
        return RawScrollbar(
          controller: details.controller,
          thumbColor: style.colors.splash,
          thickness: 8,
          crossAxisMargin: inset,
          mainAxisMargin: 3,
          minThumbLength: 36,
          radius: style.isInk ? null : const .circular(4),
          shape: style.isInk ? const _CutBar() : null,
          child: child,
        );
    }
  }

  @override
  bool shouldNotify(RealmScrollBehavior oldDelegate) =>
      oldDelegate.inset != inset;
}

/// A strip of paper whose two ends were cut at a slant.
class _CutBar extends OutlinedBorder {
  const _CutBar();

  static const _slant = 5.0;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addPolygon(
        rect.height >= rect.width
            ? [
                rect.topLeft + const Offset(0, _slant),
                rect.topRight,
                rect.bottomRight - const Offset(0, _slant),
                rect.bottomLeft,
              ]
            : [
                rect.topLeft + const Offset(_slant, 0),
                rect.topRight,
                rect.bottomRight - const Offset(_slant, 0),
                rect.bottomLeft,
              ],
        true,
      );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  _CutBar copyWith({BorderSide? side}) => this;

  @override
  ShapeBorder scale(double t) => this;
}
