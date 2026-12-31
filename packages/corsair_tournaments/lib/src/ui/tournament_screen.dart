import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/tournaments_cubit.dart';
import '../cubit/tournaments_state.dart';
import 'my_game_panel.dart';
import 'rounds_panel.dart';
import 'standings_panel.dart';
import 'tournament_parts.dart';
import 'tournaments_screen.dart';

/// One tournament, from the sign-up to its winner.
class const TournamentScreen({
  required final String id,
  required final TournamentDeckPicker pickDeck,

  /// Opens the table of a match, to play or to watch.
  required final ValueChanged<String> onOpenMatch,
  required final VoidCallback onSignIn,

  /// Goes back to all tournaments.
  required final VoidCallback onBack,
  super.key,
}) extends StatefulWidget {
  @override
  State<TournamentScreen> createState() => _TournamentScreenState();
}

class _TournamentScreenState extends State<TournamentScreen> {
  late final TournamentsCubit _cubit = context.read<TournamentsCubit>();

  @override
  void initState() {
    super.initState();
    _cubit.watch(widget.id);
  }

  @override
  void dispose() {
    _cubit.unwatch(widget.id);
    super.dispose();
  }

  Future<void> _join() async {
    final deckId = await widget.pickDeck(context);
    if (deckId != null) {
      await _cubit.join(widget.id, deckId: deckId);
    }
  }

  Future<void> _leave() async {
    // The host may have started it a moment ago, and then there is no way back.
    await _cubit.refresh();
    if (!mounted) {
      return;
    }
    final status = switch (_cubit.state) {
      final TournamentsReady state =>
        state.tournament(widget.id)?.tournament.status,
      _ => null,
    };
    if (status == .signUp ||
        await confirmInTournament(
          context,
          title: 'Leave the tournament?',
          text:
              'You cannot come back. If you have an opponent in this round, '
              'they win.',
          confirm: 'Leave for Good',
        )) {
      await _cubit.leave(widget.id);
    }
  }

  Future<void> _remove(TournamentDto dto, int player) async {
    final name = dto.nameOf(player);
    if (await confirmInTournament(
      context,
      title: 'Take out $name?',
      text: dto.status == .signUp
          ? '$name can sign up again.'
          : '$name cannot come back, and loses this round.',
      confirm: 'Take Out',
    )) {
      await _cubit.remove(widget.id, player);
    }
  }

  Future<void> _cancel() async {
    if (await confirmInTournament(
      context,
      title: 'Cancel the tournament?',
      text: 'It ends for everybody, without a winner.',
      confirm: 'Cancel It',
    )) {
      await _cubit.cancel(widget.id);
    }
  }

  @override
  Widget build(BuildContext context) => TournamentsGate(
    onSignIn: widget.onSignIn,
    builder: (context, state) {
      final seen = state.tournament(widget.id);
      if (seen == null) {
        return state.missingId == widget.id
            ? TournamentMessage(
                name: 'corsair_tournament_missing',
                text: 'This tournament is not there any more.',
                button: NamedButton(
                  name: 'corsair_tournament_missing_back',
                  label: 'All Tournaments',
                  onPressed: widget.onBack,
                ),
              )
            : const Center(child: RealmSpinner());
      }
      return LayoutBuilder(
        builder: (context, constraints) {
          final isWide =
              constraints.maxWidth >=
              MediaQuery.textScalerOf(context).scale(900);
          return SingleChildScrollView(
            padding: const .all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1400),
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  children: [
                    _header(context, seen.tournament),
                    if (state.problem case final problem?) ProblemTag(problem),
                    ..._body(context, state, seen, isWide: isWide),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );

  Widget _header(BuildContext context, TournamentDto dto) => Row(
    crossAxisAlignment: .start,
    spacing: 4,
    children: [
      RealmIconButton(
        key: const ValueKey('corsair_tournament_back'),
        tooltip: 'All tournaments',
        onPressed: widget.onBack,
        icon: const Icon(RealmIcons.arrowLeft),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: .start,
          spacing: 6,
          children: [
            Semantics(
              header: true,
              child: Text(dto.name, style: context.texts.title),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: .center,
              children: [
                Text(
                  '${counted(dto.players.length, 'player')} · hosted by '
                  '${dto.hostHandle}',
                  style: context.texts.small,
                ),
                StatusTag(status: dto.status),
              ],
            ),
          ],
        ),
      ),
    ],
  );

  List<Widget> _body(
    BuildContext context,
    TournamentsReady state,
    SeenTournament seen, {
    required bool isWide,
  }) {
    final dto = seen.tournament;
    final tournament = dto.tournament;
    if (tournament == null) {
      final players = _Players(
        dto: dto,
        onRemove: dto.isHost && dto.status == .signUp && !state.isBusy
            ? (player) => unawaited(_remove(dto, player))
            : null,
      );
      final signUp = dto.status == .signUp
          ? _signUp(context, dto, isBusy: state.isBusy)
          : Text(
              'The host has cancelled it before it began, or nobody has '
              'started it for a week.',
              style: context.texts.body,
            );
      return [_beside(isWide: isWide, signUp, players)];
    }
    return [
      if (dto.status == .running && dto.isPlaying)
        MyGamePanel(
          seen: seen,
          isBusy: state.isBusy,
          onOpenMatch: widget.onOpenMatch,
        ),
      if (dto.status == .finished) _winner(context, dto, tournament),
      _beside(
        // A bracket with several rounds takes the whole width.
        isWide:
            isWide &&
            !(tournament.seeds.length > 2 && tournament.rounds.last.isBracket),
        RoundsPanel(
          key: const ValueKey('corsair_tournament_rounds'),
          dto: dto,
          onWatch: dto.status == .running ? widget.onOpenMatch : null,
        ),
        StandingsPanel(
          dto: dto,
          isWide: isWide,
          onRemove: dto.isHost && dto.status == .running && !state.isBusy
              ? (player) => unawaited(_remove(dto, player))
              : null,
        ),
      ),
      if (dto.status == .running && (dto.isPlaying || dto.isHost))
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            if (dto.isPlaying)
              NamedButton(
                name: 'corsair_tournament_leave',
                label: 'Leave the Tournament',
                icon: RealmIcons.signOut,
                onPressed: state.isBusy ? null : () => unawaited(_leave()),
              ),
            if (dto.isHost)
              NamedButton(
                name: 'corsair_tournament_cancel',
                label: 'Cancel the Tournament',
                icon: RealmIcons.xCircle,
                onPressed: state.isBusy ? null : () => unawaited(_cancel()),
              ),
          ],
        ),
    ];
  }

  Widget _beside(Widget first, Widget second, {required bool isWide}) => isWide
      ? Row(
          crossAxisAlignment: .start,
          spacing: 16,
          children: [
            Expanded(child: first),
            Expanded(child: second),
          ],
        )
      : Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [first, second],
        );

  Widget _signUp(
    BuildContext context,
    TournamentDto dto, {
    required bool isBusy,
  }) {
    final count = dto.players.length;
    final canStart = count >= TournamentRules.minPlayers;
    return TournamentPanel(
      title: dto.me == null ? 'Sign up' : 'You are signed up',
      children: [
        if (dto.deckName case final deck?)
          Text('Your deck: $deck', style: context.texts.name),
        Text(
          canStart
              ? 'With $count players: ${formatText(count, dto.bracketSize)}'
              : 'It needs at least two players.',
          style: context.texts.body,
        ),
        Text(
          'You play with the same deck to the end. A game that takes longer '
          'than ${TournamentRules.gameTime.inMinutes} minutes gets '
          '${TournamentRules.lastTurns} more turns, and then whoever has more '
          'Life wins. Before each game, you have '
          '${TournamentRules.timeToGetReady.inMinutes} minutes to say that you '
          'are ready.',
          style: context.texts.small,
        ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            if (dto.isHost)
              NamedButton(
                name: 'corsair_tournament_start',
                label: 'Start the Tournament',
                icon: RealmIcons.play,
                kind: RealmButton.new,
                onPressed: canStart && !isBusy
                    ? () => unawaited(_cubit.start(widget.id))
                    : null,
              ),
            NamedButton(
              name: 'corsair_tournament_join',
              label: dto.me == null ? 'Sign Up with a Deck' : 'Change Deck',
              icon: RealmIcons.cards,
              kind: dto.isHost || dto.me != null
                  ? RealmButton.outline
                  : RealmButton.new,
              onPressed: isBusy ? null : () => unawaited(_join()),
            ),
            if (dto.me != null)
              NamedButton(
                name: 'corsair_tournament_leave',
                label: 'Sign Off',
                onPressed: isBusy ? null : () => unawaited(_leave()),
              ),
            if (dto.isHost)
              NamedButton(
                name: 'corsair_tournament_cancel',
                label: 'Cancel the Tournament',
                onPressed: isBusy ? null : () => unawaited(_cancel()),
              ),
          ],
        ),
        if (!dto.isHost && dto.me != null)
          Text(
            '${dto.hostHandle} starts it. Keep Corsair open: it tells you when '
            'your first game is due.',
            style: context.texts.small,
          ),
      ],
    );
  }

  Widget _winner(
    BuildContext context,
    TournamentDto dto,
    Tournament tournament,
  ) {
    final ranking = TournamentRules.ranking(tournament);
    final place = switch (dto.me) {
      final me? => ranking.indexOf(me) + 1,
      null => 0,
    };
    return RealmCard(
      key: const ValueKey('corsair_tournament_winner'),
      padding: const .all(16),
      child: Row(
        spacing: 16,
        children: [
          Icon(RealmIcons.trophy, size: 40, color: context.colors.rare),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  place == 1
                      ? 'You won the tournament!'
                      : '${dto.nameOf(ranking.first)} won the tournament',
                  style: context.texts.title,
                ),
                if (place > 1)
                  Text(
                    'You are number $place of ${ranking.length}.',
                    style: context.texts.body,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Who has signed up.
class const _Players({
  required final TournamentDto dto,

  /// Takes out a player, or `null` if whoever looks cannot.
  required final ValueChanged<int>? onRemove,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => TournamentPanel(
    title: 'Players',
    trailing: Text(
      '${dto.players.length} of ${TournamentRules.maxPlayers}',
      style: context.texts.label,
    ),
    children: [
      if (dto.players.isEmpty)
        Text('Nobody has signed up yet.', style: context.texts.body),
      for (final MapEntry(key: number, value: name) in dto.players.entries)
        TournamentRow(
          key: ValueKey('corsair_tournament_player_$number'),
          isMarked: number == dto.me,
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  number == dto.me ? '$name (you)' : name,
                  style: const TextStyle(fontWeight: .w700),
                ),
              ),
              if (onRemove case final onRemove? when number != dto.me)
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
        ),
    ],
  );
}
