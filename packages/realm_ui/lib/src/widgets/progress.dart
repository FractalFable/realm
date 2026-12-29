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
    super.key,
    this.value,
    this.semanticsLabel,
    this.height = 8,
    this.color,
  });

  /// How much is done, from 0 to 1, or `null` if nobody knows.
  final double? value;

  /// What gets done, for screen readers.
  final String? semanticsLabel;

  /// How high the bar is.
  final double height;

  /// The color of the full part, if it is not the operator's.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final colors = style.colors;
    // Nothing out of nothing is not a number.
    final part = switch (value) {
      null => null,
      final value when value.isNaN => 0.0,
      final value => value.clamp(0.0, 1.0),
    };
    final own = color ?? colors.splash;
    return Semantics(
      container: true,
      label: semanticsLabel,
      value: part == null ? null : '${(part * 100).round()}%',
      child: Container(
        height: height,
        clipBehavior: .antiAlias,
        decoration: BoxDecoration(
          color: colors.sunken,
          borderRadius: style.isInk ? null : Leaf.radius(height),
        ),
        child: part == null
            ? _Drift(color: own, isInk: style.isInk)
            : CustomPaint(
                // As wide as there is room.
                size: .infinite,
                painter: _FillPainter(
                  0,
                  part,
                  color: own,
                  isInk: style.isInk,
                  direction: Directionality.of(context),
                ),
              ),
      ),
    );
  }
}

/// Fills the part of a bar from [start] to [end], which go from 0 to 1.
///
/// Drawn, because a widget with a part of the width cannot say how wide it is,
/// which a dialog asks.
class _FillPainter extends CustomPainter {
  const _FillPainter(
    this.start,
    this.end, {
    required this.color,
    required this.isInk,
    required this.direction,
  });

  final double start;
  final double end;
  final Color color;
  final bool isInk;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final (left, right) = direction == .ltr
        ? (start, end)
        : (1 - end, 1 - start);
    if (isInk) {
      // Its end is cut at a slant, like the plates.
      final slant = size.height * 0.6;
      canvas.drawPath(
        Path()
          ..moveTo(left * size.width, 0)
          ..lineTo(right * size.width, 0)
          ..lineTo(
            math.max(left * size.width, right * size.width - slant),
            size.height,
          )
          ..lineTo(left * size.width, size.height)
          ..close(),
        Paint()..color = color,
      );
      return;
    }
    canvas.drawRRect(
      Leaf.radius(size.height).toRRect(
        .fromLTRB(left * size.width, 0, right * size.width, size.height),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_FillPainter old) =>
      (old.start, old.end, old.color, old.isInk, old.direction) !=
      (start, end, color, isInk, direction);
}

/// A part of the bar that drifts from one end to the other, again and again.
class _Drift extends StatefulWidget {
  const _Drift({required this.color, required this.isInk});

  final Color color;
  final bool isInk;

  @override
  State<_Drift> createState() => _DriftState();
}

class _DriftState extends State<_Drift> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    animationBehavior: .preserve,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void initState() {
    super.initState();
    _controller.repeat().ignore();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isStill = MediaQuery.disableAnimationsOf(context);
    final direction = Directionality.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final start = isStill ? 0.3 : 1.4 * _controller.value - 0.4;
        return CustomPaint(
          size: .infinite,
          painter: _FillPainter(
            start,
            start + 0.4,
            // People who want less motion see it fade instead.
            color: isStill
                ? widget.color.withValues(
                    alpha: 0.4 + 1.2 * (_controller.value - 0.5).abs(),
                  )
                : widget.color,
            isInk: widget.isInk,
            direction: direction,
          ),
        );
      },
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
              borderRadius: style.isInk ? null : Leaf.radius(10),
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
