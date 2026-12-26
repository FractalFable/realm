import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme/leaf.dart';
import '../theme/realm_theme.dart';

/// A wreath of leaves that light up one after the other while people wait.
class RealmSpinner extends StatefulWidget {
  /// Creates a wreath that is [size] wide.
  const RealmSpinner({
    super.key,
    this.semanticsLabel,
    this.size = 40,
    this.color,
  });

  /// What people wait for, for screen readers.
  final String? semanticsLabel;

  /// How wide and high the wreath is.
  final double size;

  /// The color of the leaves, if it is not the operator's.
  final Color? color;

  @override
  State<RealmSpinner> createState() => _RealmSpinnerState();
}

class _RealmSpinnerState extends State<RealmSpinner>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    // It says that the app is busy, so it does not run faster for people who
    // want less motion. Nothing moves, the leaves only fade.
    animationBehavior: .preserve,
    duration: const Duration(milliseconds: 1600),
  )..repeat().ignore();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.semanticsLabel,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _WreathPainter(
          _controller,
          color: widget.color ?? context.colors.brand,
        ),
      ),
    ),
  );
}

class _WreathPainter extends CustomPainter {
  _WreathPainter(this.turn, {required this.color}) : super(repaint: turn);

  final Animation<double> turn;
  final Color color;

  static const _leaves = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 2;
    final leaf = Path()
      ..moveTo(0, -unit * 0.42)
      ..quadraticBezierTo(unit * 0.36, -unit * 0.66, unit * 0.1, -unit)
      ..quadraticBezierTo(-unit * 0.26, -unit * 0.76, 0, -unit * 0.42)
      ..close();
    canvas.translate(size.width / 2, size.height / 2);
    for (var i = 0; i < _leaves; i++) {
      final age = (turn.value - i / _leaves) % 1;
      canvas
        ..drawPath(
          leaf,
          Paint()..color = color.withValues(alpha: 0.18 + 0.82 * (1 - age)),
        )
        ..rotate(2 * math.pi / _leaves);
    }
  }

  @override
  bool shouldRepaint(_WreathPainter old) => old.color != color;
}

/// A bar that fills up.
class RealmProgressBar extends StatelessWidget {
  /// Creates a bar that is full at a [value] of 1.
  const RealmProgressBar({
    required this.value,
    super.key,
    this.semanticsLabel,
    this.height = 8,
    this.color,
  });

  /// How much is done, from 0 to 1.
  final double value;

  /// What gets done, for screen readers.
  final String? semanticsLabel;

  /// How high the bar is.
  final double height;

  /// The color of the full part, if it is not the operator's.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Nothing out of nothing is not a number.
    final part = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return Semantics(
      container: true,
      label: semanticsLabel,
      value: '${(part * 100).round()}%',
      child: Container(
        height: height,
        clipBehavior: .antiAlias,
        decoration: BoxDecoration(
          color: colors.sunken,
          borderRadius: Leaf.radius(height),
        ),
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: part,
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color ?? colors.brand,
              borderRadius: Leaf.radius(height),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows how many of something wait, at the corner of [child].
class RealmBadge extends StatelessWidget {
  /// Creates a badge that hides while [count] is zero.
  const RealmBadge({required this.count, required this.child, super.key});

  /// How many there are.
  final int count;

  /// Mostly an [Icon].
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) {
      return child;
    }
    final style = RealmStyle.of(context);
    return Stack(
      clipBehavior: .none,
      children: [
        child,
        PositionedDirectional(
          top: -8,
          start: 14,
          child: Container(
            constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
            padding: const .symmetric(horizontal: 5),
            alignment: .center,
            decoration: BoxDecoration(
              color: style.colors.danger,
              borderRadius: Leaf.radius(10),
            ),
            child: Text(
              count > 99 ? '99+' : '$count',
              textScaler: .noScaling,
              style: style.texts.tiny.copyWith(
                color: style.colors.onDanger,
                fontSize: 12,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
