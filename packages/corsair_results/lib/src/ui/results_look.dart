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

/// A win rate as a bar with slanted ends: full color for many matches, and
/// stripes for few. The number stands beside it.
class const RateBar({required final WinCount count, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :brightness) = RealmStyle.of(context);
    final ink = rateColor(colors, count);
    return SlantedBar(
      value: count.rate ?? 0,
      // On a light page, text in these colors is almost black. A bar need not
      // be.
      color: brightness == .dark
          ? ink
          : cardColorAccent(ink == colors.leaf ? .green : .yellow, .light),
      isStriped: count.matches < fewMatches,
    );
  }
}
