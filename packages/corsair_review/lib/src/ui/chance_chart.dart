import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'review_texts.dart';

/// How likely the player won after each of their decisions, with a dot for each
/// of the [moments]. A tap or a drag goes there. The list below has the same
/// numbers as text.
class ChanceChart extends StatefulWidget {
  const ChanceChart({
    required this.moves,
    required this.moments,
    required this.step,
    required this.steps,
    required this.onSeek,
    this.checkpoints = const [],
    super.key,
  });

  final List<ReviewedMove> moves;
  final List<ReviewedMove> moments;

  /// What the table shows now, and how many steps the match has.
  final int step;
  final int steps;

  /// The steps that the player marked, each with a small flag at the top.
  final List<int> checkpoints;
  final ValueChanged<int> onSeek;

  @override
  State<ChanceChart> createState() => _ChanceChartState();
}

class _ChanceChartState extends State<ChanceChart> {
  ReviewedMove? _hovered;

  static const _height = 140.0;
  static const _axis = 38.0;

  /// The decision nearest to [x]. One of the moments wins if it is near.
  ReviewedMove? _at(double x, double width) {
    double distance(ReviewedMove move) =>
        (_xOf(move.step, widget.steps, width) - x).abs();
    ReviewedMove? nearest(List<ReviewedMove> moves) => moves.isEmpty
        ? null
        : moves.reduce((a, b) => distance(b) < distance(a) ? b : a);
    final moment = nearest(widget.moments);
    return moment != null && distance(moment) < 8
        ? moment
        : nearest(widget.moves);
  }

  static double _xOf(int step, int steps, double width) =>
      _axis + (width - _axis - 6) * step / math.max(1, steps);

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        void seek(Offset place) {
          if (_at(place.dx, width) case final move?) {
            widget.onSeek(move.step);
          }
        }

        final shown = _hovered;
        return Column(
          crossAxisAlignment: .stretch,
          spacing: 4,
          children: [
            Text(
              shown == null
                  ? 'Chance to win after each decision'
                  : 'Turn ${shown.turn}: ${percent(shown.chance)}. '
                        'Click to go there',
              style: texts.tiny,
            ),
            Semantics(
              identifier: 'corsair_review_chart',
              label: 'Chart of the chance to win',
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onHover: (event) => setState(
                  () => _hovered = _at(event.localPosition.dx, width),
                ),
                onExit: (_) => setState(() => _hovered = null),
                child: GestureDetector(
                  behavior: .opaque,
                  onTapUp: (tap) => seek(tap.localPosition),
                  onHorizontalDragUpdate: (drag) => seek(drag.localPosition),
                  child: SizedBox(
                    key: const ValueKey('corsair_review_chart'),
                    height: _height,
                    child: CustomPaint(
                      painter: _ChancePainter(
                        moves: widget.moves,
                        moments: widget.moments,
                        step: widget.step,
                        steps: widget.steps,
                        checkpoints: widget.checkpoints,
                        hovered: shown,
                        colors: context.colors,
                        label: texts.tiny,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class const _ChancePainter({
  required final List<ReviewedMove> moves,
  required final List<ReviewedMove> moments,
  required final int step,
  required final int steps,
  required final List<int> checkpoints,
  required final ReviewedMove? hovered,
  required final RealmColors colors,
  required final TextStyle label,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const top = 8.0;
    final bottom = size.height - 8;
    double x(int step) => _ChanceChartState._xOf(step, steps, size.width);
    double y(double chance) => bottom - (bottom - top) * chance;
    final line = Paint()..strokeWidth = 1;
    for (final chance in const [0.0, 0.5, 1.0]) {
      final height = y(chance);
      canvas.drawLine(
        Offset(_ChanceChartState._axis, height),
        Offset(size.width, height),
        line..color = colors.line,
      );
      final text = TextPainter(
        text: TextSpan(text: percent(chance), style: label),
        textDirection: .ltr,
      )..layout();
      text
        ..paint(canvas, Offset(0, height - text.height / 2))
        ..dispose();
    }
    canvas.drawLine(
      Offset(x(step), top),
      Offset(x(step), bottom),
      line..color = colors.ink,
    );
    for (final checkpoint in checkpoints) {
      final pole = x(checkpoint);
      canvas
        ..drawLine(
          Offset(pole, 0),
          Offset(pole, bottom),
          line..color = colors.brand.withValues(alpha: 0.4),
        )
        ..drawPath(
          Path()
            ..moveTo(pole, 0)
            ..lineTo(pole + 8, 4)
            ..lineTo(pole, 8)
            ..close(),
          Paint()..color = colors.brand,
        );
    }
    if (moves.isEmpty) {
      return;
    }
    final path = Path();
    for (final (i, move) in moves.indexed) {
      final place = Offset(x(move.step), y(move.chance));
      i == 0
          ? path.moveTo(place.dx, place.dy)
          : path.lineTo(place.dx, place.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = .stroke
        ..strokeWidth = 2
        ..strokeJoin = .round
        ..color = colors.brand,
    );
    void dot(ReviewedMove move, Color color) {
      final place = Offset(x(move.step), y(move.chance));
      canvas
        ..drawCircle(place, 7, Paint()..color = colors.surface)
        ..drawCircle(place, 5, Paint()..color = color);
    }

    for (final moment in moments) {
      dot(moment, colors.ember);
    }
    if (hovered case final move?) {
      dot(move, colors.ink);
    }
  }

  @override
  bool shouldRepaint(_ChancePainter old) =>
      old.moves != moves ||
      old.step != step ||
      old.steps != steps ||
      old.checkpoints != checkpoints ||
      old.hovered != hovered ||
      old.colors != colors ||
      old.label != label;
}
