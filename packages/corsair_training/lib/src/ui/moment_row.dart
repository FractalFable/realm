import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../findings/weak_spots.dart';
import 'cost_rows.dart';

/// One moment to play again: what the player did, and what it cost. What the bot
/// would have done is only here once the player has found something as good.
class const MomentRow({
  required final Moment moment,

  /// The Leader of the opponent, if the cards are known.
  required final CardDefinition? leader,
  required final String opponent,
  required final GameWords words,
  required final LeaderArtBuilder? art,
  required final VoidCallback onPressed,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final RealmStyle(:colors, :texts) = style;
    final Moment(:match, :move, :habit, :isSolved) = moment;
    final began = DateTime.fromMillisecondsSinceEpoch(match.startedAt);
    TextSpan chance(double value, Color color) => TextSpan(
      text: percentText(value),
      style: texts.figure.copyWith(color: color),
    );
    final chances = Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'Chance to win: '),
          chance(move.chance, colors.ember),
          const TextSpan(text: ', with the best move '),
          chance(move.betterChance!, colors.leaf),
        ],
      ),
      style: texts.small,
    );
    return Padding(
      padding: const .symmetric(horizontal: 12, vertical: 4),
      child: Semantics(
        identifier: 'corsair_training_moment_${moment.name}',
        child: DecoratedBox(
          decoration: style.plate(.small),
          child: RealmPressable(
            onPressed: onPressed,
            part: .small,
            child: LeaderStrip(
              leader: leader,
              art: art,
              child: Column(
                crossAxisAlignment: .stretch,
                mainAxisAlignment: .center,
                spacing: 2,
                children: [
                  Wrap(
                    alignment: .spaceBetween,
                    crossAxisAlignment: .center,
                    spacing: 12,
                    children: [
                      Row(
                        mainAxisSize: .min,
                        spacing: 6,
                        children: [
                          if (isSolved)
                            Icon(
                              RealmIcons.checkCircleFilled,
                              size: 20,
                              color: colors.leaf,
                              semanticLabel: 'Solved',
                            ),
                          Flexible(
                            child: Text(habit.title(words), style: texts.name),
                          ),
                        ],
                      ),
                      chances,
                    ],
                  ),
                  Text('You: ${move.played}', style: texts.label),
                  if (isSolved) Text('Bot: ${move.better}', style: texts.label),
                  Text(
                    'Turn ${move.turn} against $opponent, '
                    '${match.won ? 'won' : 'lost'} on ${began.englishMonthDay}',
                    style: texts.small,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
