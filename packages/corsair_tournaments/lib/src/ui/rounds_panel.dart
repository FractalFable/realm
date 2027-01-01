import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'tournament_parts.dart';

/// Who plays whom in each round, and how it ended. It follows the tournament
/// until somebody chooses another round.
class const RoundsPanel({
  required final TournamentDto dto,

  /// Opens the table of a game to watch it, or `null` if none goes on.
  required final ValueChanged<String>? onWatch,

  /// The decks of the players by their number, if everybody may know them.
  final Map<int, String> decks = const {},
  super.key,
}) extends StatefulWidget {
  @override
  State<RoundsPanel> createState() => _RoundsPanelState();
}

/// The bracket is one page, so all of its rounds have the index of the first.
class _RoundsPanelState extends State<RoundsPanel> {
  int? _chosen;

  @override
  void didUpdateWidget(RoundsPanel old) {
    super.didUpdateWidget(old);
    if (old.dto.id != widget.dto.id ||
        old.dto.tournament?.rounds.length !=
            widget.dto.tournament?.rounds.length) {
      _chosen = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dto = widget.dto;
    final tournament = dto.tournament!;
    final rounds = tournament.rounds;
    if (rounds.isEmpty) {
      return const TournamentPanel(
        title: 'Rounds',
        children: [Text('Nobody has played.')],
      );
    }
    final bracket = rounds.indexWhere((round) => round.isBracket);
    final pages = [
      for (final (index, round) in rounds.indexed)
        if (!round.isBracket) index,
      if (bracket >= 0) bracket,
    ];
    final shown = _chosen ?? pages.last;
    final left = tournament.swissRounds - rounds.length;
    return TournamentPanel(
      title: shown == bracket ? 'Bracket' : roundName(tournament, shown),
      trailing: shown == bracket
          ? null
          : Text(
              'of ${tournament.swissRounds}'
              '${tournament.bracketSize == 0 ? '' : ', then the best '
                        '${tournament.bracketSize}'}',
              style: context.texts.label,
            ),
      children: [
        if (pages.length > 1)
          Wrap(
            spacing: 8,
            children: [
              for (final page in pages)
                Semantics(
                  identifier: 'corsair_tournament_round_$page',
                  child: RealmChip(
                    key: ValueKey('corsair_tournament_round_$page'),
                    selected: page == shown,
                    onSelected: (_) => setState(() => _chosen = page),
                    child: Text(
                      page == bracket ? 'Bracket' : 'Round ${page + 1}',
                    ),
                  ),
                ),
            ],
          ),
        if (shown == bracket)
          BracketView(
            dto: dto,
            first: bracket,
            onWatch: widget.onWatch,
            decks: widget.decks,
          )
        else
          for (final (table, pairing) in rounds[shown].pairings.indexed)
            PairingRow(
              key: ValueKey('corsair_tournament_pairing_${shown}_$table'),
              dto: dto,
              pairing: pairing,
              isBracket: false,
              onWatch: widget.onWatch,
              decks: widget.decks,
            ),
        if (shown == rounds.length - 1 && left > 0 && dto.status == .running)
          Text(
            'The next round begins as soon as all of these are over.',
            style: context.texts.small,
          ),
      ],
    );
  }
}

/// Two players, how they stand, and a way to watch them.
class const PairingRow({
  required final TournamentDto dto,
  required final TournamentPairing pairing,

  /// Whether they play more than one game.
  required final bool isBracket,
  required final ValueChanged<String>? onWatch,

  /// The decks of the players by their number, if everybody may know them.
  final Map<int, String> decks = const {},
  super.key,
}) extends StatelessWidget {
  bool get _isMine => dto.me != null && pairing.has(dto.me!);

  String get _status {
    final TournamentPairing(:first, :second, :winner) = pairing;
    if (second == null) {
      return 'Bye';
    }
    if (pairing.isOver) {
      return winner == null ? 'Nobody came' : '${dto.nameOf(winner)} won';
    }
    if (dto.status != .running) {
      return 'Not played';
    }
    if (pairing.matchId != null) {
      return isBracket ? 'Playing game ${pairing.game}' : 'Playing';
    }
    final ready = [
      for (final player in [first, second])
        if (pairing.ready.contains(player)) dto.nameOf(player),
    ];
    return ready.isEmpty ? 'Getting ready' : '${ready.first} is ready';
  }

  Widget _player(int number) {
    final hasWon = pairing.winner == number;
    return Row(
      spacing: 6,
      children: [
        Expanded(
          child: Row(
            spacing: 6,
            children: [
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text: nameInList(dto, number),
                    style: TextStyle(
                      fontWeight: hasWon || !pairing.isOver ? .w700 : .w400,
                    ),
                    children: [
                      if (decks[number] case final deck?)
                        TextSpan(
                          text: ' · $deck',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: .w400,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (hasWon) const Icon(RealmIcons.trophy, size: 16),
            ],
          ),
        ),
        if (isBracket)
          Text(
            '${pairing.winsOf(number)}',
            semanticsLabel: counted(pairing.winsOf(number), 'win'),
            style: const TextStyle(
              fontWeight: .w700,
              fontFeatures: [.tabularFigures()],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final matchId = pairing.matchId;
    return TournamentRow(
      isMarked: _isMine,
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              spacing: 2,
              children: [
                _player(pairing.first),
                if (pairing.second case final second?) _player(second),
                Text(_status, style: const TextStyle(fontSize: 14.5)),
              ],
            ),
          ),
          if (onWatch case final onWatch?
              when matchId != null && !pairing.isOver && !_isMine)
            NamedButton(
              name: 'corsair_tournament_watch',
              label: 'Watch',
              icon: RealmIcons.eye,
              semanticsLabel:
                  'Watch ${dto.nameOf(pairing.first)} and '
                  '${dto.nameOf(pairing.second!)}',
              onPressed: () => onWatch(matchId),
            ),
        ],
      ),
    );
  }
}

/// The rounds of the bracket side by side, up to the final, or below each other
/// where there is little room.
class const BracketView({
  required final TournamentDto dto,

  /// The index of its first round.
  required final int first,
  required final ValueChanged<String>? onWatch,

  /// The decks of the players by their number, if everybody may know them.
  final Map<int, String> decks = const {},
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final tournament = dto.tournament!;
    final count = (math.log(tournament.seeds.length) / math.ln2).round();
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth / count <
              MediaQuery.textScalerOf(context).scale(230)
          ? Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              // The one that goes on is the one that people look for.
              children: [
                for (var i = count - 1; i >= 0; i--)
                  _round(context, tournament, i),
              ],
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: .stretch,
                spacing: 12,
                children: [
                  for (var i = 0; i < count; i++)
                    Expanded(
                      child: _round(context, tournament, i, isColumn: true),
                    ),
                ],
              ),
            ),
    );
  }

  /// With [isColumn], each table is halfway between the two that lead to it.
  Widget _round(
    BuildContext context,
    Tournament tournament,
    int index, {
    bool isColumn = false,
  }) {
    final round = tournament.rounds.elementAtOrNull(first + index);
    final tables = tournament.seeds.length >> (index + 1);
    final pairings = Column(
      crossAxisAlignment: .stretch,
      mainAxisAlignment: .spaceAround,
      spacing: 8,
      children: [
        for (var table = 0; table < tables; table++)
          if (round == null)
            TournamentRow(child: Text(_open(tournament, index, table)))
          else
            PairingRow(
              key: ValueKey(
                'corsair_tournament_pairing_${first + index}_$table',
              ),
              dto: dto,
              pairing: round.pairings[table],
              isBracket: true,
              onWatch: onWatch,
              decks: decks,
            ),
      ],
    );
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Text(roundName(tournament, first + index), style: context.texts.label),
        if (isColumn) Expanded(child: pairings) else pairings,
      ],
    );
  }

  /// Who is known to play at a [table] of a round that has not begun.
  String _open(Tournament tournament, int index, int table) {
    final before = tournament.rounds
        .elementAtOrNull(first + index - 1)
        ?.pairings;
    String name(int at) => switch (before?[at].winner) {
      final winner? => dto.nameOf(winner),
      null => 'open',
    };
    final names = '${name(table * 2)} vs ${name(table * 2 + 1)}';
    return names == 'open vs open' ? 'Not known yet' : names;
  }
}
