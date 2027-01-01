import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/bot_tournament_cubit.dart';
import 'bot_tournament_dialog.dart';
import 'rounds_panel.dart';
import 'standings_panel.dart';
import 'tournament_parts.dart';

/// The tournament against bots, from its start to its winner.
class const BotTournamentScreen({
  /// Lets the player choose one of their finished decks.
  required final Future<DeckList?> Function(BuildContext context) pickDeck,

  /// What the player is called.
  required final String playerName,

  /// Opens the table for the game.
  required final ValueChanged<BotTournamentGame> onPlay,

  /// Goes back to all tournaments.
  required final VoidCallback onBack,

  /// The ID of the game that the player has left in the middle, if any.
  final String? unfinishedGame,
  super.key,
}) extends StatefulWidget {
  @override
  State<BotTournamentScreen> createState() => _BotTournamentScreenState();
}

class _BotTournamentScreenState extends State<BotTournamentScreen> {
  BotTournamentCubit get _cubit => context.read<BotTournamentCubit>();

  Future<void> _start() async {
    if (_cubit.state.run case final run? when run.isPlaying) {
      if (!await confirmInTournament(
        context,
        title: 'Begin a new tournament?',
        text: 'It takes the place of this one, which is not over.',
        confirm: 'New Tournament',
      )) {
        return;
      }
    }
    if (!mounted) {
      return;
    }
    final draft = await showBotTournamentDialog(context);
    if (draft == null || !mounted) {
      return;
    }
    final deck = await widget.pickDeck(context);
    if (deck == null || !mounted) {
      return;
    }
    _cubit.start(
      deck: deck,
      playerName: widget.playerName,
      players: draft.players,
      difficulty: draft.difficulty,
      bracketSize: draft.bracketSize,
    );
  }

  Future<void> _leave(BotTournament run) async {
    if (await confirmInTournament(
          context,
          title: 'Leave the tournament?',
          text: 'You cannot come back. The bots play to the end without you.',
          confirm: 'Leave for Good',
        ) &&
        mounted) {
      _cubit.leave(run);
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<BotTournamentCubit, BotTournamentState>(
    builder: (context, state) => TournamentPageLayout(
      builder: ({required isWide}) => [
        TournamentHeader(
          title: 'Tournament Against Bots',
          text: switch (state.run) {
            final run? =>
              '${counted(run.entrants.length, 'player')} · '
                  '${soloDifficultyLabel(run.difficulty)} bots',
            null => 'On this device, without an account',
          },
          status: switch (state.run) {
            null => null,
            final run => run.tournament.isOver ? .finished : .running,
          },
          onBack: widget.onBack,
        ),
        if (!state.isSaved)
          const ProblemTag(
            'This device has no room to keep the tournament. It is lost '
            'when you close the app.',
          ),
        if (state.run case final run?)
          ..._body(run, state, isWide: isWide)
        else
          TournamentPanel(
            title: 'Play a whole tournament alone',
            children: [
              Text(
                _cubit.canStart
                    ? 'You play one of your decks in every round, against '
                          'bots with the same record as you. The bots play '
                          'their games against each other for real. You can '
                          'stop at any time and go on later.'
                    : 'These cards come without a deck that the bots '
                          'could play.',
                style: context.texts.body,
              ),
              Align(alignment: .centerLeft, child: _newButton()),
            ],
          ),
      ],
    ),
  );

  Widget _newButton({bool isMain = true}) => NamedButton(
    name: 'corsair_bot_tournament_new',
    label: 'New Tournament',
    icon: RealmIcons.add,
    kind: isMain ? RealmButton.new : RealmButton.outline,
    onPressed: _cubit.canStart ? () => unawaited(_start()) : null,
  );

  List<Widget> _body(
    BotTournament run,
    BotTournamentState state, {
    required bool isWide,
  }) {
    final dto = _dtoOf(run);
    final decks = {
      for (final (number, entrant) in run.entrants.indexed)
        number: entrant.deck.nameWithLeader,
    };
    return [
      if (run.tournament.isOver)
        WinnerCard(dto: dto)
      else if (state.illegal.isNotEmpty)
        _illegal(run, state.illegal)
      else
        _MyGame(
          run: run,
          dto: dto,
          isUnfinished:
              widget.unfinishedGame != null &&
              _cubit.myGame?.id == widget.unfinishedGame,
          onPlay: widget.onPlay,
        ),
      SideBySide(
        isWide: isWide && !hasLargeBracket(run.tournament),
        RoundsPanel(dto: dto, onWatch: null, decks: decks),
        StandingsPanel(dto: dto, isWide: isWide, onRemove: null, decks: decks),
      ),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          _newButton(isMain: run.tournament.isOver),
          if (run.isPlaying)
            NamedButton(
              name: 'corsair_bot_tournament_leave',
              label: 'Leave the Tournament',
              icon: RealmIcons.signOut,
              onPressed: () => unawaited(_leave(run)),
            ),
        ],
      ),
    ];
  }

  Widget _illegal(BotTournament run, List<int> illegal) {
    final isMine = illegal.contains(BotTournament.me);
    return TournamentPanel(
      key: const ValueKey('corsair_bot_tournament_illegal'),
      title: 'The cards have changed',
      children: [
        Text(
          isMine
              ? 'Your deck is not legal any more, so this tournament cannot go '
                    'on. Begin a new one.'
              : 'The decks of these bots are not legal any more: '
                    '${[for (final number in illegal) run.entrants[number].name].join(', ')}.',
          style: context.texts.body,
        ),
        if (!isMine)
          Align(
            alignment: .centerLeft,
            child: NamedButton(
              name: 'corsair_bot_tournament_drop',
              label: 'Go On Without Them',
              kind: RealmButton.new,
              onPressed: _cubit.dropIllegal,
            ),
          ),
      ],
    );
  }
}

/// [run] as the parts that show tournaments know it.
TournamentDto _dtoOf(BotTournament run) => TournamentDto(
  id: '${run.seed}',
  name: 'Tournament Against Bots',
  status: run.tournament.isOver ? .finished : .running,
  hostHandle: '',
  isHost: false,
  players: {
    for (final (number, entrant) in run.entrants.indexed) number: entrant.name,
  },
  now: DateTime.utc(2000),
  me: BotTournament.me,
  tournament: run.tournament,
);

/// What the player can do now: play their game, or wait for the bots.
class const _MyGame({
  required final BotTournament run,
  required final TournamentDto dto,

  /// Whether the player has left their game in the middle.
  required final bool isUnfinished,
  required final ValueChanged<BotTournamentGame> onPlay,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const me = BotTournament.me;
    final tournament = run.tournament;
    final isBracket = tournament.rounds.last.isBracket;
    final round = roundName(tournament, tournament.rounds.length - 1);
    final pairing = tournament.pairingOf(me);
    final game = BotTournamentRules.myGame(run);
    final left = BotTournamentRules.botGames(run).length;
    final waiting =
        'The bots still play ${counted(left, 'game')} of this round.';
    final (title, text) = switch (pairing) {
      _ when !run.isPlaying => (
        'You have left the tournament',
        'The bots play to the end. $waiting',
      ),
      null => ('You are done', 'The best play on in the bracket. $waiting'),
      final pairing when game != null => (
        '$round: you play ${dto.nameOf(game.p2)}',
        'They play ${run.entrants[game.p2].deck.nameWithLeader}.'
            '${!isBracket ? '' : ' Two of three games win. You have '
                      '${counted(pairing.winsOf(me), 'win')}, and '
                      '${dto.nameOf(game.p2)} has ${pairing.winsOf(game.p2)}.'}',
      ),
      TournamentPairing(second: null) => (
        '$round: you have a bye',
        'There is an odd number of players, so you win this round without a '
            'game. $waiting',
      ),
      final pairing => (
        pairing.winner == me
            ? '$round: you beat ${dto.nameOf(pairing.opponentOf(me)!)}'
            : '$round: ${dto.nameOf(pairing.opponentOf(me)!)} won',
        isBracket && pairing.winner != me
            ? 'You are out of the bracket. $waiting'
            : waiting,
      ),
    };
    return Semantics(
      liveRegion: true,
      child: RealmCard(
        key: const ValueKey('corsair_bot_tournament_my_game'),
        padding: const .all(16),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 12,
          children: [
            Text(title, style: context.texts.title),
            Text(text, style: context.texts.body),
            if (game != null)
              NamedButton(
                name: 'corsair_bot_tournament_play',
                label: isUnfinished
                    ? 'Continue Game'
                    : pairing!.game > 1
                    ? 'Play Game ${pairing.game}'
                    : 'Play',
                icon: RealmIcons.play,
                kind: RealmButton.new,
                onPressed: () => onPlay(game),
              ),
          ],
        ),
      ),
    );
  }
}
