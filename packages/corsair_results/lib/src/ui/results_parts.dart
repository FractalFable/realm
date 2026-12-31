import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Below this many matches, a win rate is mostly luck and is shown pale.
const int fewMatches = 10;

/// A win rate in percent, or a dash without a match.
String rateText(WinCount count) => switch (count.rate) {
  final rate? => percentText(rate),
  null => '–',
};

/// Out of how many matches a rate is.
String countText(WinCount count) =>
    count.matches == 0 ? 'No matches' : '$count won';

Color _inkOf(BuildContext context, WinCount count) =>
    count.matches < fewMatches ? context.colors.inkSoft : context.colors.ink;

/// A win rate in large digits, with what it is about.
class RateFigure extends StatelessWidget {
  /// Creates a figure.
  const RateFigure({
    required this.name,
    required this.label,
    required this.count,
    super.key,
  });

  /// Its key and identifier.
  final String name;
  final String label;
  final WinCount count;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return Semantics(
      identifier: name,
      child: MergeSemantics(
        key: ValueKey(name),
        child: Padding(
          padding: const .symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            children: [
              Text(label, style: texts.label),
              Text(
                rateText(count),
                style: texts.figure.copyWith(color: _inkOf(context, count)),
              ),
              Text(countText(count), style: texts.small),
            ],
          ),
        ),
      ),
    );
  }
}

/// One line of a [ResultSection].
@immutable
class const ResultRow({
  /// Tells it apart from the others of its section, also in tests.
  required final String name,
  required final String title,
  required final ResultTally tally,
  final String? subtitle,
  final VoidCallback? onPressed,
});

/// A card with win rates below each other. A long list shows its first ones
/// until the player asks for the rest.
class ResultSection extends StatelessWidget {
  /// Creates a section.
  const ResultSection({
    required this.name,
    required this.icon,
    required this.title,
    required this.rows,
    super.key,
    this.hint,
    this.footer,
  });

  /// The start of all keys and identifiers in it.
  final String name;
  final IconData icon;
  final String title;
  final String? hint;
  final List<ResultRow> rows;

  /// A control below the rows.
  final Widget? footer;

  /// How many rows are there at first.
  static const limit = 10;

  @override
  Widget build(BuildContext context) => LongListCard(
    name: name,
    icon: icon,
    title: title,
    hint: hint,
    limit: limit,
    footer: footer,
    rows: [
      for (final row in rows)
        _RowView(
          key: ValueKey('${name}_${row.name}'),
          name: '${name}_${row.name}',
          row: row,
        ),
    ],
  );
}

class _RowView extends StatelessWidget {
  const _RowView({required this.name, required this.row, super.key});

  final String name;
  final ResultRow row;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final ResultTally(:all, :goingFirst, :goingSecond) = row.tally;
    final content = Padding(
      padding: const .symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 5,
        children: [
          Row(
            crossAxisAlignment: .start,
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(row.title, style: texts.name),
                    if (row.subtitle case final subtitle?)
                      Text(subtitle, style: texts.small),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: .end,
                children: [
                  Text(
                    rateText(all),
                    style: texts.name.copyWith(color: _inkOf(context, all)),
                  ),
                  Text(countText(all), style: texts.small),
                ],
              ),
            ],
          ),
          ExcludeSemantics(
            child: RealmProgressBar(
              value: all.rate ?? 0,
              color: all.matches < fewMatches ? colors.lineStrong : null,
            ),
          ),
          if (goingFirst.matches + goingSecond.matches > 0)
            Wrap(
              spacing: 16,
              children: [
                for (final (label, count) in [
                  ('First', goingFirst),
                  ('Second', goingSecond),
                ])
                  Text(
                    count.matches == 0
                        ? '$label: no matches'
                        : '$label: ${rateText(count)}, ${countText(count)}',
                    style: texts.small,
                  ),
              ],
            ),
        ],
      ),
    );
    return Semantics(
      identifier: name,
      child: row.onPressed == null
          ? MergeSemantics(child: content)
          : RealmPressable(onPressed: row.onPressed, child: content),
    );
  }
}
