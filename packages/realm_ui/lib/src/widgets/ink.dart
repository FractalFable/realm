import 'package:flutter/widgets.dart';

import '../theme/plates.dart';
import '../theme/realm_theme.dart';

/// A title on a strip of bright paper that was stuck onto a page of ink.
class InkTitle extends StatelessWidget {
  /// Creates a title.
  const InkTitle({required this.child, super.key, this.style});

  /// Mostly a [Text].
  final Widget child;

  /// The letters, if they are not those of a heading.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: Transform.rotate(
        angle: -0.018,
        alignment: .centerLeft,
        child: Container(
          padding: const .fromLTRB(14, 5, 18, 6),
          decoration: InkDecoration(
            cut: .control,
            color: colors.night,
            under: colors.splash,
          ),
          child: DefaultTextStyle.merge(
            style: (style ?? texts.heading).copyWith(color: colors.onNight),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The page behind everything: plain, or with shards of ink.
class RealmGround extends StatelessWidget {
  /// Puts [child] on the page.
  const RealmGround({required this.child, super.key});

  /// What is on the page.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final colors = style.colors;
    if (!style.isInk) return ColoredBox(color: colors.ground, child: child);
    // A page in a page would draw the shards twice, in other places.
    if (context.getInheritedWidgetOfExactType<_InkGround>() != null) {
      return child;
    }
    return Stack(
      fit: .passthrough,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: InkGroundPainter(
                color: colors.ground,
                shard: colors.shard,
                // Only ever lets text stand out more.
                dots: colors.ground.withValues(alpha: 0.4),
              ),
            ),
          ),
        ),
        _InkGround(child: child),
      ],
    );
  }
}

/// Tells pages in a page that the ground is there.
class _InkGround extends InheritedWidget {
  const _InkGround({required super.child});

  @override
  bool updateShouldNotify(_InkGround oldWidget) => false;
}
