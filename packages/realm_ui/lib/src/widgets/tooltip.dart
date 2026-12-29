import 'package:flutter/widgets.dart';

import '../theme/realm_theme.dart';

/// Says what [child] is when the mouse rests on it, after a long press, and to
/// screen readers.
class RealmTooltip extends StatelessWidget {
  /// Creates a tooltip with [message].
  const RealmTooltip({required this.message, required this.child, super.key});

  /// What [child] is, in a few words.
  final String message;

  /// The control.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // A part that is drawn on its own, such as in a test, has no overlay.
    if (Overlay.maybeOf(context) == null) {
      return Semantics(tooltip: message, child: child);
    }
    final style = RealmStyle.of(context);
    return RawTooltip(
      semanticsTooltip: message,
      hoverDelay: const Duration(milliseconds: 400),
      ignorePointer: true,
      positionDelegate: _place,
      tooltipBuilder: (context, animation) => FadeTransition(
        opacity: animation,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 280),
          margin: const .all(8),
          padding: const .symmetric(horizontal: 12, vertical: 6),
          decoration: style.plate(
            .small,
            color: style.colors.night,
            under: style.colors.splash,
            reach: 2,
          ),
          child: Text(
            message,
            style: style.texts.small.copyWith(color: style.colors.onNight),
          ),
        ),
      ),
      child: child,
    );
  }

  /// Below the control, or above it where there is no room.
  static Offset _place(TooltipPositionContext at) => positionDependentBox(
    size: at.overlaySize,
    childSize: at.tooltipSize,
    target: at.target,
    preferBelow: true,
    verticalOffset: at.targetSize.height / 2,
    margin: 0,
  );
}
