import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'results_look.dart';

/// One line of a [ResultSection].
@immutable
class const ResultRow({
  /// Tells it apart from the others of its section, also in tests.
  required final String name,
  required final String title,
  required final ResultTally tally,

  /// Gives the picture and the colors, if the cards are known.
  required final CardDefinition? leader,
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
    required this.art,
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

  /// Draws the pictures of the Leaders.
  final LeaderArtBuilder? art;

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
          art: art,
        ),
    ],
  );
}

/// A strip in the colors of a Leader, with its picture at the left.
class const _RowView({
  required final String name,
  required final ResultRow row,
  required final LeaderArtBuilder? art,
  super.key,
}) extends StatelessWidget {
  /// The lower end of a picture is cut, so that it leans like all else.
  static const _cut = InkCut(.zero, .zero, Offset(-22, 0), .zero);
  static const _stripCut = InkCut(.zero, Offset(0, 3), Offset(-8, 0), .zero);

  @override
  Widget build(BuildContext context) {
    final strip = LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1);
        return _strip(
          context,
          pictureWidth: switch (width) {
            < 260 => 48,
            < 480 => 84,
            _ => 166,
          },
          isNarrow: width < 480,
        );
      },
    );
    return Padding(
      padding: const .symmetric(horizontal: 12, vertical: 5),
      child: Semantics(
        identifier: name,
        child: row.onPressed == null
            ? MergeSemantics(child: strip)
            : RealmPressable(onPressed: row.onPressed, child: strip),
      ),
    );
  }

  Widget _strip(
    BuildContext context, {
    required double pictureWidth,
    required bool isNarrow,
  }) {
    final colors = context.colors;
    final accents = leaderAccents(context, row.leader);
    return DecoratedBox(
      decoration: InkDecoration(
        cut: _stripCut,
        gradient: LinearGradient(
          colors: [
            tintedSurface(colors, accents.first, 0.5),
            tintedSurface(colors, accents.last, 0.16),
          ],
        ),
      ),
      child: Stack(
        children: [
          // The colors stick out from below the picture.
          for (final (i, accent) in accents.reversed.indexed)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: pictureWidth + 6 * (accents.length - i),
              child: DecoratedBox(
                decoration: InkDecoration(cut: _cut, color: accent),
              ),
            ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: pictureWidth,
            child: PlateClip(
              shape: const InkShape(_cut),
              child: LeaderArt(leader: row.leader, art: art),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 112),
            child: Padding(
              padding: .fromLTRB(
                pictureWidth + (isNarrow ? 20 : 24),
                10,
                isNarrow ? 12 : 18,
                10,
              ),
              child: _numbers(context, isNarrow: isNarrow),
            ),
          ),
        ],
      ),
    );
  }

  Widget _numbers(BuildContext context, {required bool isNarrow}) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final ResultTally(:all, :goingFirst, :goingSecond) = row.tally;
    final names = Column(
      crossAxisAlignment: .start,
      children: [
        Text(row.title, style: texts.name),
        if (row.subtitle case final subtitle?)
          Text(subtitle, style: texts.small),
      ],
    );
    final rate = Wrap(
      spacing: 12,
      crossAxisAlignment: .center,
      children: [
        Text(countText(all), style: texts.small),
        Text(
          rateText(all),
          style: texts.display.copyWith(
            fontSize: isNarrow ? 30 : 38,
            height: 1,
            color: rateColor(colors, all),
          ),
        ),
      ],
    );
    return Column(
      mainAxisAlignment: .center,
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        // Beside a name, there is no room for the numbers on a phone.
        if (isNarrow) ...[
          names,
          rate,
        ] else
          Row(
            spacing: 12,
            children: [
              Expanded(child: names),
              rate,
            ],
          ),
        ExcludeSemantics(child: RateBar(count: all)),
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
    );
  }
}
