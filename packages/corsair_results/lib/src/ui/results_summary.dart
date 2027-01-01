import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'results_look.dart';

/// The win rate of all matches that count, and those of going first and second,
/// beside the picture of a Leader.
class const ResultSummary({
  /// What the matches have in common.
  required final String title,
  required final ResultTally tally,

  /// On the picture, if the cards are known.
  required final CardDefinition? leader,

  /// Draws the picture.
  required final LeaderArtBuilder? art,

  /// Whether the picture is beside the numbers instead of above them.
  required final bool isWide,
  super.key,
}) extends StatelessWidget {
  /// How high the picture is above the numbers.
  static const _pictureHeight = 150.0;

  /// The part of the width that is free for the numbers beside the picture.
  static const _textPart = 0.6;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final ResultTally(:all, :goingFirst, :goingSecond) = tally;
    final accents = leaderAccents(context, leader);
    final tint = tintedSurface(colors, accents.first, 0.3);
    final unknown = all.matches - goingFirst.matches - goingSecond.matches;
    final numbers = Column(
      crossAxisAlignment: .start,
      spacing: 12,
      children: [
        Wrap(
          spacing: 40,
          runSpacing: 12,
          crossAxisAlignment: .center,
          children: [
            _Figure(
              name: 'corsair_results_total',
              label: title,
              count: all,
              isLarge: true,
            ),
            _Figure(
              name: 'corsair_results_first',
              label: 'Going first',
              count: goingFirst,
            ),
            _Figure(
              name: 'corsair_results_second',
              label: 'Going second',
              count: goingSecond,
            ),
          ],
        ),
        Semantics(
          container: true,
          child: Text(
            [
              'Striped: fewer than $fewMatches matches, so mostly luck.',
              if (unknown > 0)
                'In $unknown of these matches, nobody chose who goes first.',
            ].join(' '),
            key: const ValueKey('corsair_results_legend'),
            style: texts.small,
          ),
        ),
      ],
    );
    return RealmCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            alignment: .centerLeft,
            children: [
              Positioned(
                left: isWide ? width * (_textPart - 0.02) : 0,
                top: 0,
                right: 0,
                bottom: isWide ? 0 : null,
                height: isWide ? null : _pictureHeight,
                child: LeaderArt(leader: leader, art: art),
              ),
              Positioned.fill(
                child: CustomPaint(
                  painter: _SlabPainter(
                    // Too little width for a change of color.
                    from: isWide ? colors.surface : tint,
                    to: tint,
                    edges: [colors.ground, colors.ink, ...accents.reversed],
                    isWide: isWide,
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: width,
                  minHeight: isWide ? 220 : 0,
                ),
                child: Padding(
                  padding: isWide
                      ? .fromLTRB(28, 20, width * (1 - _textPart) + 8, 16)
                      : const .fromLTRB(16, _pictureHeight + 4, 16, 14),
                  child: numbers,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A win rate in large digits, with what it is about.
class const _Figure({
  /// Its key and identifier.
  required final String name,
  required final String label,
  required final WinCount count,
  final bool isLarge = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final rate = Text(
      rateText(count),
      style: texts.display.copyWith(
        fontSize: isLarge ? 88 : 40,
        height: 1,
        color: rateColor(colors, count),
      ),
    );
    return Semantics(
      identifier: name,
      child: MergeSemantics(
        key: ValueKey(name),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isLarge ? .infinity : 220),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            spacing: 6,
            children: [
              Text(label, style: texts.label),
              if (isLarge) ...[
                // Large digits of large text would not fit on a phone.
                FittedBox(fit: .scaleDown, child: rate),
                Text(countText(count), style: texts.label),
              ] else ...[
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: .end,
                  children: [
                    rate,
                    Text(countText(count), style: texts.small),
                  ],
                ),
                ExcludeSemantics(child: RateBar(count: count)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The paper that the numbers are on, with a cut edge towards the picture and
/// strips in other colors that stick out below it.
class const _SlabPainter({
  required final Color from,
  required final Color to,

  /// The strips, from the one that sticks out the most.
  required final List<Color> edges,
  required final bool isWide,
}) extends CustomPainter {
  static const _strip = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    // A little larger, or the picture shines through at the edges.
    Path slab(double out) => Path()
      ..addPolygon(
        isWide
            ? [
                const Offset(-2, -2),
                Offset(width * 0.67 + out * 1.5, -2),
                Offset(width * 0.6 + out, height + 2),
                Offset(-2, height + 2),
              ]
            : [
                Offset(-2, ResultSummary._pictureHeight - 34 - out * 0.7),
                Offset(width + 2, ResultSummary._pictureHeight - 8 - out),
                Offset(width + 2, height + 2),
                Offset(-2, height + 2),
              ],
        true,
      );
    for (final (i, color) in edges.indexed) {
      canvas.drawPath(
        slab(_strip * (edges.length - i)),
        Paint()..color = color,
      );
    }
    canvas.drawPath(
      slab(0),
      Paint()
        ..shader = LinearGradient(colors: [from, to])
            .createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_SlabPainter old) =>
      old.from != from ||
      old.to != to ||
      old.isWide != isWide ||
      !listEquals(old.edges, edges);
}
