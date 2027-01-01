import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/tournaments_cubit.dart';
import '../cubit/tournaments_state.dart';
import 'tournament_parts.dart';

/// What the player has to do now in the tournament that they [seen]: get ready
/// for the next game, go to the table, or wait.
// realm-allow-unused: the pages come in the next PR.
class const MyGamePanel({
  required final SeenTournament seen,
  required final bool isBusy,

  /// Opens the table of the match.
  required final ValueChanged<String> onOpenMatch,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final dto = seen.tournament;
    final me = dto.me!;
    final tournament = dto.tournament!;
    final pairing = tournament.pairingOf(me);
    final round = roundName(tournament, tournament.rounds.length - 1);
    final opponent = switch (pairing?.opponentOf(me)) {
      final number? => dto.nameOf(number),
      null => null,
    };
    final isLast =
        tournament.bracketSize == 0 &&
        tournament.rounds.length == tournament.swissRounds;
    final (String title, String text, Widget? action) = switch (pairing) {
      null => (
        'You are done',
        'The best players go on in the bracket. You can watch their games '
            'below.',
        null,
      ),
      _ when opponent == null => (
        '$round: you have a bye',
        'There is an odd number of players, so you win this round without a '
            'game. ${isLast ? 'It is the last one, and the tournament ends' : 'The next one begins'} '
            'when the others are done.',
        null,
      ),
      TournamentPairing(isOver: true, :final winner) => (
        winner == me
            ? '$round: you beat $opponent'
            : winner == null
            ? '$round: nobody came'
            : '$round: $opponent won',
        tournament.rounds.last.isBracket && winner != me
            ? 'You are out of the bracket. You can watch the other games below.'
            : isLast
            ? 'That was the last round. The tournament ends when the others '
                  'are done.'
            : 'The next round begins when the others are done. Stay here, or '
                  'look at something else in the app: it tells you.',
        null,
      ),
      TournamentPairing(:final matchId?) => (
        '$round: you play $opponent',
        'Your game goes on.',
        NamedButton(
          name: 'corsair_tournament_open_match',
          label: 'Go to the Table',
          icon: RealmIcons.gameController,
          kind: RealmButton.new,
          onPressed: () => onOpenMatch(matchId),
        ),
      ),
      final pairing => (
        '$round: you play $opponent',
        _dueText(dto, pairing, opponent),
        _ReadyButton(seen: seen, pairing: pairing, isBusy: isBusy),
      ),
    };
    return Semantics(
      liveRegion: true,
      child: RealmCard(
        key: const ValueKey('corsair_tournament_my_game'),
        padding: const .all(16),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 12,
          children: [
            Text(title, style: texts.title),
            Text(text, style: texts.body),
            ?action,
          ],
        ),
      ),
    );
  }
}

String _dueText(TournamentDto dto, TournamentPairing pairing, String opponent) {
  final me = dto.me!;
  final wins = counted(pairing.winsOf(me), 'win');
  final score = dto.tournament!.rounds.last.isBracket
      ? 'Two of three games win. You have $wins, and $opponent has '
            '${pairing.winsOf(pairing.opponentOf(me)!)}. '
      : '';
  final ready = pairing.ready.contains(me)
      ? 'You are ready. The table opens as soon as $opponent is, too.'
      : pairing.ready.isNotEmpty
      ? '$opponent is ready and waits for you.'
      : 'The game begins as soon as both of you are ready.';
  return '$score$ready';
}

/// Says that the player is ready for the game of [pairing], or not after all,
/// beside the time that is left for that.
class const _ReadyButton({
  required final SeenTournament seen,
  required final TournamentPairing pairing,
  required final bool isBusy,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TournamentsCubit>();
    final isReady = pairing.ready.contains(seen.tournament.me);
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      crossAxisAlignment: .center,
      children: [
        NamedButton(
          name: isReady
              ? 'corsair_tournament_not_ready'
              : 'corsair_tournament_ready',
          label: isReady ? 'Not Ready After All' : 'I Am Ready',
          icon: isReady ? null : RealmIcons.check,
          kind: isReady ? RealmButton.outline : RealmButton.new,
          onPressed: isBusy
              ? null
              : () => unawaited(
                  cubit.setReady(seen.tournament, isReady: !isReady),
                ),
        ),
        ReadyClock(
          seen: seen,
          pairing: pairing,
          after: isReady
              ? 'until you win this game without playing'
              : 'to get ready',
        ),
      ],
    );
  }
}

/// How long the players of [pairing] still have to get ready.
class const ReadyClock({
  required final SeenTournament seen,
  required final TournamentPairing pairing,

  /// The words behind the time.
  required final String after,
  final TextStyle? style,
  final int? maxLines,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Countdown(
    left: seen.timeToGetReady(
      pairing,
      context.read<TournamentsCubit>().clock(),
    ),
    builder: (context, left) => Text(
      left == Duration.zero ? 'Time is up.' : '${clockText(left)} $after',
      maxLines: maxLines,
      overflow: maxLines == null ? null : .ellipsis,
      style: (style ?? context.texts.label).copyWith(
        fontFeatures: const [.tabularFigures()],
      ),
    ),
  );
}

/// Tells the player on every other page that their next game waits for them.
/// Shows nothing if there is nothing to do.
class const TournamentNotice({
  /// Opens the tournament with this ID.
  required final ValueChanged<String> onOpen,

  /// The ID of the tournament that the page shows anyway.
  final String? shownId,

  /// Whether nothing is above it, so that it has to keep clear of the edge of
  /// the screen.
  final bool isAtTop = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      BlocBuilder<TournamentsCubit, TournamentsState>(
        builder: (context, state) {
          // A game that goes on has its own notice.
          if (state case TournamentsReady(
            :final mine?,
            :final dueGame?,
            :final isBusy,
            :final problem,
          )) {
            if (mine.tournament.id != shownId) {
              final notice = Padding(
                padding: isAtTop
                    ? const .symmetric(horizontal: 8, vertical: 4)
                    : const .fromLTRB(16, 16, 16, 0),
                child: _notice(
                  context,
                  mine,
                  dueGame,
                  isBusy: isBusy,
                  problem: problem,
                ),
              );
              return isAtTop
                  ? ColoredBox(
                      color: context.colors.ground,
                      child: SafeArea(bottom: false, child: notice),
                    )
                  : notice;
            }
          }
          return const SizedBox.shrink();
        },
      );

  Widget _notice(
    BuildContext context,
    SeenTournament seen,
    TournamentPairing pairing, {
    required bool isBusy,
    required String? problem,
  }) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final TournamentDto(:me!, tournament: tournament!) = seen.tournament;
    final opponent = seen.tournament.nameOf(pairing.opponentOf(me)!);
    final isReady = pairing.ready.contains(me);
    final round = roundName(tournament, tournament.rounds.length - 1);
    final ink = colors.onBrandSoft;
    // A table on a phone has hardly any room to spare.
    final isTight = isAtTop && MediaQuery.sizeOf(context).shortestSide < 600;
    final maxLines = isTight ? 1 : null;
    final overflow = isTight ? TextOverflow.ellipsis : null;
    final words = Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text(
          '$round: you play $opponent',
          style: texts.name.copyWith(color: ink),
          maxLines: maxLines,
          overflow: overflow,
        ),
        ReadyClock(
          seen: seen,
          pairing: pairing,
          after: isReady ? 'for $opponent to get ready' : 'to get ready',
          style: texts.small.copyWith(color: ink),
          maxLines: maxLines,
        ),
        if (problem != null) ProblemTag(problem),
      ],
    );
    final buttons = [
      if (!isReady)
        NamedButton(
          name: 'corsair_tournament_notice_ready',
          label: 'I Am Ready',
          icon: isTight ? null : RealmIcons.check,
          kind: RealmButton.new,
          onPressed: isBusy
              ? null
              : () => unawaited(
                  context.read<TournamentsCubit>().setReady(seen.tournament),
                ),
        ),
      if (isReady || !isTight)
        NamedButton(
          name: 'corsair_tournament_notice_open',
          label: 'Tournament',
          onPressed: () => onOpen(seen.tournament.id),
        ),
    ];
    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        key: const ValueKey('corsair_tournament_notice'),
        decoration: RealmStyle.of(context)
            .plate(.card, color: colors.brandSoft, line: colors.brand),
        child: isTight
            ? Padding(
                padding: const .fromLTRB(12, 2, 4, 2),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(child: words),
                    ...buttons,
                  ],
                ),
              )
            : Padding(
                padding: const .all(12),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: .spaceBetween,
                  crossAxisAlignment: .center,
                  children: [
                    words,
                    Wrap(spacing: 8, runSpacing: 8, children: buttons),
                  ],
                ),
              ),
      ),
    );
  }
}
