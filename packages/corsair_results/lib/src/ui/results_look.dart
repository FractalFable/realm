import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Below this many matches, a win rate is mostly luck, and its bar is striped.
const int fewMatches = 10;

/// A win rate in percent, or a dash without a match.
String rateText(WinCount count) => switch (count.rate) {
  final rate? => percentText(rate),
  null => '–',
};

/// Out of how many matches a rate is.
String countText(WinCount count) =>
    count.matches == 0 ? 'No matches' : '$count won';

/// Green if more than half of the matches were won, as the number shown says,
/// and yellow if not. The meta has the same colors.
Color rateColor(RealmColors colors, WinCount count) => switch (count.rate) {
  null => colors.inkSoft,
  final rate when (rate * 100).round() > 50 => colors.leaf,
  _ => colors.ember,
};

/// The colors of [leader], or that of the brand if it is not known.
List<Color> leaderAccents(BuildContext context, CardDefinition? leader) {
  final RealmStyle(:colors, :brightness) = RealmStyle.of(context);
  final accents = [
    for (final color in CardColor.values)
      if (leader?.colors.contains(color) ?? false)
        cardColorAccent(color, brightness),
  ];
  return accents.isEmpty ? [colors.brand] : accents;
}

/// The surface with as much of [accent] as [strength] says, or less if the text
/// on it could not be read.
Color tintedSurface(RealmColors colors, Color accent, double strength) {
  for (var part = strength; part > 0; part -= 0.02) {
    final tinted = Color.lerp(colors.surface, accent, part)!;
    if ([
      colors.ink,
      colors.inkSoft,
      colors.leaf,
      colors.ember,
    ].every((ink) => RealmColors.contrast(ink, tinted) >= 4.6)) {
      return tinted;
    }
  }
  return colors.surface;
}

/// The artwork of a Leader, large enough that the frame of its card is cut.
class const LeaderArt({
  /// The Leader, if the cards are known.
  required final CardDefinition? leader,

  /// Draws the artwork.
  required final LeaderArtBuilder? art,
  super.key,
}) extends StatelessWidget {
  /// About where the faces are.
  static const _alignment = Alignment(0, -0.72);

  @override
  Widget build(BuildContext context) {
    final leader = this.leader;
    if (leader == null) return ColoredBox(color: context.colors.sunken);
    final fallback = CardFallbackArt(card: leader);
    return ClipRect(
      child: Transform.scale(
        scale: 1.16,
        child: art?.call(context, leader, fallback, _alignment) ?? fallback,
      ),
    );
  }
}

/// A win rate as a bar with slanted ends: full color for many matches, and
/// stripes for few. The number stands beside it.
class const RateBar({required final WinCount count, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :brightness) = RealmStyle.of(context);
    final ink = rateColor(colors, count);
    return CustomPaint(
      size: const Size(.infinity, 12),
      painter: RateBarPainter(
        rate: count.rate ?? 0,
        // On a light page, text in these colors is almost black. A bar need not
        // be.
        color: brightness == .dark
            ? ink
            : cardColorAccent(ink == colors.leaf ? .green : .yellow, .light),
        track: colors.sunken,
        isStriped: count.matches < fewMatches,
      ),
    );
  }
}

/// Draws a [RateBar].
@visibleForTesting
class const RateBarPainter({
  required final double rate,
  required final Color color,
  required final Color track,
  required final bool isStriped,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final slant = height * 0.6;
    Path until(double end) => Path()
      ..addPolygon([
        Offset(slant, 0),
        Offset(end, 0),
        Offset(end - slant, height),
        Offset(0, height),
      ], true);
    canvas.drawPath(until(width), Paint()..color = track);
    if (rate <= 0) return;
    // Never less than can be seen.
    final full = until(math.max(width * rate, slant * 2));
    if (!isStriped) {
      canvas.drawPath(full, Paint()..color = color);
      return;
    }
    canvas
      ..save()
      ..clipPath(full)
      ..drawPath(full, Paint()..color = color.withValues(alpha: 0.3));
    final stripe = Paint()
      ..color = color
      ..strokeWidth = 4;
    for (var x = -height; x < width * rate + height; x += 10) {
      canvas.drawLine(Offset(x, height), Offset(x + height, 0), stripe);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(RateBarPainter old) =>
      old.rate != rate ||
      old.color != color ||
      old.track != track ||
      old.isStriped != isStriped;
}
