import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../findings/weak_spots.dart';

/// Around a row that can be chosen.
class const _ChoiceRow({
  required final String name,
  required final bool isChosen,
  required final VoidCallback onPressed,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    return Padding(
      padding: const .symmetric(horizontal: 12, vertical: 4),
      child: Semantics(
        identifier: name,
        child: DecoratedBox(
          decoration: style.plate(
            .small,
            line: isChosen ? style.colors.brand : style.colors.line,
            color: isChosen ? style.colors.brandSoft : null,
          ),
          child: RealmPressable(
            onPressed: onPressed,
            selected: isChosen,
            part: .small,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Such as `about 1.4 wins`.
String winsText(double wins) =>
    wins < 0.05 ? 'under 0.1 wins' : 'about ${wins.toStringAsFixed(1)} wins';

/// What one habit cost, with a bar to compare it with the others.
class const HabitRow({
  required final HabitCost cost,

  /// The [HabitCost.wins] of the longest bar.
  required final double most,
  required final GameWords words,
  required final bool isChosen,
  required final VoidCallback onPressed,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
    final HabitCost(:habit, :count, :matches, :wins, :isHabit) = cost;
    final often =
        '${counted(count, 'time')} in ${counted(matches, 'match', 'matches')}';
    return _ChoiceRow(
      name: 'corsair_training_habit_${habit.name}',
      isChosen: isChosen,
      onPressed: onPressed,
      child: Padding(
        padding: const .fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 4,
          children: [
            Wrap(
              alignment: .spaceBetween,
              crossAxisAlignment: .end,
              spacing: 12,
              children: [
                Text(habit.title(words), style: texts.name),
                Text(
                  winsText(wins),
                  style: texts.name.copyWith(color: colors.ember),
                ),
              ],
            ),
            ExcludeSemantics(
              child: SlantedBar(
                value: most == 0 ? 0 : wins / most,
                color: brightness == .dark
                    ? colors.ember
                    : cardColorAccent(.yellow, .light),
                isStriped: !isHabit,
              ),
            ),
            Text(
              [
                '$often.',
                habit.about(words),
                if (!isHabit) 'Too few matches to call it a habit.',
              ].join(' '),
              style: texts.small,
            ),
          ],
        ),
      ),
    );
  }
}

/// How the player does against one Leader.
class const MatchupRow({
  required final MatchupCost cost,

  /// If the cards are known.
  required final CardDefinition? leader,
  required final String name,
  required final LeaderArtBuilder? art,
  required final bool isChosen,
  required final VoidCallback onPressed,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return _ChoiceRow(
      name: 'corsair_training_matchup_${cost.leaderId}',
      isChosen: isChosen,
      onPressed: onPressed,
      child: LeaderStrip(
        leader: leader,
        art: art,
        child: Column(
          crossAxisAlignment: .stretch,
          mainAxisAlignment: .center,
          spacing: 2,
          children: [
            Text(name, style: texts.name),
            Text('${cost.count} won', style: texts.label),
            Text(
              cost.isClear
                  ? 'Clearly fewer than in your other matches.'
                  : 'Can still be luck. More matches will tell.',
              style: texts.small,
            ),
          ],
        ),
      ),
    );
  }
}

/// A row with the picture of a Leader at its left end.
class const LeaderStrip({
  required final CardDefinition? leader,
  required final LeaderArtBuilder? art,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  static const _width = 108.0;
  static const _cut = InkCut(.zero, .zero, Offset(-16, 0), .zero);

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        width: _width,
        child: PlateClip(
          shape: const InkShape(_cut),
          child: LeaderArt(leader: leader, art: art),
        ),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 84),
        child: Padding(
          padding: const .fromLTRB(_width + 10, 8, 14, 8),
          child: child,
        ),
      ),
    ],
  );
}
