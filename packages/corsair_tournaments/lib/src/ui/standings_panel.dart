import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'tournament_parts.dart';

/// How everybody stands, the best one first.
class const StandingsPanel({
  required final TournamentDto dto,

  /// Whether there is room for the win rates.
  required final bool isWide,

  /// Takes out a player, or `null` if whoever looks cannot.
  required final ValueChanged<int>? onRemove,

  /// The decks of the players by their number, if everybody may know them.
  final Map<int, String> decks = const {},
  super.key,
}) extends StatelessWidget {
  static String _percent(double rate) => '${(rate * 100).toStringAsFixed(1)}%';

  @override
  Widget build(BuildContext context) {
    final tournament = dto.tournament!;
    final standings = {
      for (final standing in standingsOf(tournament)) standing.player: standing,
    };
    final isOver = dto.status == .finished;
    return TournamentPanel(
      title: isOver ? 'Final Standings' : 'Standings',
      children: [
        for (final (index, number) in TournamentRules.ranking(
          tournament,
        ).indexed)
          _row(context, index + 1, standings[number]!, tournament),
        Text(
          'A win or a bye is worth 3 points. '
          'With as many points, whoever had the stronger opponents is higher: '
          'first how much those have won, then how much their opponents have.'
          '${tournament.seeds.isEmpty ? '' : ' How far somebody comes in the '
                    'bracket counts more than all of that.'}',
          style: context.texts.small,
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    int place,
    TournamentStanding standing,
    Tournament tournament,
  ) {
    final number = standing.player;
    final name = dto.nameOf(number);
    final isOut = tournament.player(number).isOut;
    final isMe = number == dto.me;
    final record = [
      '${standing.wins} won, ${standing.losses} lost',
      if (standing.byes > 0) counted(standing.byes, 'bye'),
      if (isOut) 'left',
    ].join(', ');
    final rates =
        'opponents ${_percent(standing.opponentsWinRate)}, '
        'theirs ${_percent(standing.theirOpponentsWinRate)}';
    return TournamentRow(
      key: ValueKey('corsair_tournament_standing_$number'),
      isMarked: isMe,
      child: Row(
        spacing: 12,
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(26),
            child: Text(
              '$place.',
              textAlign: .right,
              style: const TextStyle(
                fontWeight: .w700,
                fontFeatures: [.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  nameInList(dto, number),
                  style: const TextStyle(fontWeight: .w700),
                ),
                if (decks[number] case final deck?)
                  Text(deck, style: const TextStyle(fontSize: 14.5)),
                Text(
                  [record, if (isWide) rates].join(' · '),
                  style: const TextStyle(fontSize: 14.5),
                ),
              ],
            ),
          ),
          Text(
            counted(standing.points, 'point'),
            style: const TextStyle(fontWeight: .w700),
          ),
          if (onRemove case final onRemove? when !isOut && !isMe)
            Semantics(
              identifier: 'corsair_tournament_remove_$number',
              child: RealmIconButton(
                key: ValueKey('corsair_tournament_remove_$number'),
                tooltip: 'Take out $name',
                onPressed: () => onRemove(number),
                icon: const Icon(RealmIcons.userMinus),
              ),
            ),
        ],
      ),
    );
  }
}
