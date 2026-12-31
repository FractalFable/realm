import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/online_arena_cubit.dart';
import '../cubit/online_arena_state.dart';
import 'arena_parts.dart';
import 'arena_run_page.dart';
import 'arena_stage_views.dart';

/// The arena against people. Runs go as against bots, but the server keeps them,
/// and opponents are players who have won about as often.
class OnlineArenaScreen extends StatefulWidget {
  /// Creates an [OnlineArenaScreen].
  const OnlineArenaScreen({
    required this.cardBuilder,
    required this.smallCardBuilder,
    required this.onOpenMatch,
    required this.onSaveDeck,
    required this.onSignIn,
    required this.onOpenBots,
    super.key,
  });

  /// Draws a card.
  final ArenaCardBuilder cardBuilder;

  /// Draws a card so small that only its picture and its numbers matter.
  final ArenaCardBuilder smallCardBuilder;

  /// Opens the table for the match with this ID.
  final ValueChanged<String> onOpenMatch;

  /// Puts the deck of a run into the decks of the player.
  final Future<bool> Function(DeckList deck) onSaveDeck;

  /// Opens the page to sign in.
  final VoidCallback onSignIn;

  /// Opens the arena against bots.
  final VoidCallback onOpenBots;

  @override
  State<OnlineArenaScreen> createState() => _OnlineArenaScreenState();
}

class _OnlineArenaScreenState extends State<OnlineArenaScreen> {
  @override
  void initState() {
    super.initState();
    // A match can have ended since the page was here last.
    unawaited(context.read<OnlineArenaCubit>().refresh());
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      ArenaSwitch(isOnline: true, onSwitch: widget.onOpenBots),
      Expanded(
        child: BlocBuilder<OnlineArenaCubit, OnlineArenaState>(
          builder: (context, state) {
            final cubit = context.read<OnlineArenaCubit>();
            return switch (state) {
              OnlineArenaLoading() => const Center(child: RealmSpinner()),
              OnlineArenaSignedOut() => ArenaNotice(
                name: 'corsair_arena_signed_out',
                text:
                    'Here you draft a deck and play it against other people who '
                    'have won as often as you. You need an account for that.',
                button: NamedButton(
                  name: 'corsair_arena_sign_in',
                  label: 'Sign In to Play Online',
                  icon: RealmIcons.signIn,
                  kind: RealmButton.new,
                  onPressed: widget.onSignIn,
                ),
              ),
              OnlineArenaFailure(:final message) => ArenaNotice(
                name: 'corsair_arena_failure',
                text: message,
                button: NamedButton(
                  name: 'corsair_arena_retry',
                  label: 'Try Again',
                  icon: RealmIcons.refresh,
                  onPressed: () => unawaited(cubit.retry()),
                ),
              ),
              final OnlineArenaReady state => _ready(cubit, state),
            };
          },
        ),
      ),
    ],
  );

  Widget _ready(OnlineArenaCubit cubit, OnlineArenaReady state) {
    final problem = switch (state.problem) {
      null => null,
      final problem => Semantics(
        liveRegion: true,
        child: RealmTag(
          key: const ValueKey('corsair_arena_problem'),
          tone: .bad,
          icon: const Icon(RealmIcons.warning),
          child: Text(problem),
        ),
      ),
    };
    final view = state.view;
    if (view == null) {
      return _Start(cubit: cubit, state: state, problem: problem);
    }
    return ArenaRunPage(
      game: cubit,
      view: view,
      cardBuilder: widget.cardBuilder,
      smallCardBuilder: widget.smallCardBuilder,
      onSaveDeck: widget.onSaveDeck,
      warning: problem,
      canEnd: state.matchId == null,
      matchBuilder: (_) => _OpponentView(
        cubit: cubit,
        run: view.run,
        state: state,
        onOpenMatch: widget.onOpenMatch,
      ),
    );
  }
}

/// Before the first run, or after one that cannot go on.
class const _Start({
  required final OnlineArenaCubit cubit,
  required final OnlineArenaReady state,
  required final Widget? problem,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const .all(16),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: RealmCard(
          padding: const .all(16),
          child: Column(
            crossAxisAlignment: .start,
            spacing: 12,
            children: [
              ?problem,
              const ArenaTitle('Play the arena against people'),
              if (state.isLost)
                const RealmTag(
                  key: ValueKey('corsair_arena_lost'),
                  tone: .attention,
                  icon: Icon(RealmIcons.warning),
                  child: Text(
                    'Your last run needs cards that this server no longer has, '
                    'so it cannot go on.',
                  ),
                ),
              const Text(
                'Draft a deck, then play it until you have won $maxArenaWins '
                'matches or lost $maxArenaLosses. Each opponent is a player who '
                'has won as often with a deck of their own draft.',
              ),
              if (state.best case final best?)
                Text(
                  'Your best run: ${counted(best, 'win')}',
                  key: const ValueKey('corsair_arena_best'),
                  style: context.texts.label,
                ),
              NamedButton(
                name: 'corsair_arena_start',
                label: 'Start a Run',
                icon: RealmIcons.play,
                kind: RealmButton.new,
                onPressed: state.isBusy ? null : () => unawaited(cubit.start()),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Who fits a player with so many [wins] after they have [waited], in words.
String arenaOpponents(int wins, Duration waited) {
  final difference =
      waited.inMilliseconds ~/ OnlineArenaDto.waitPerWin.inMilliseconds;
  final fewest = math.max(0, wins - difference);
  final most = math.min(maxArenaWins - 1, wins + difference);
  return switch ((fewest, most)) {
    (0, const (maxArenaWins - 1)) => 'anybody who is in the arena now',
    _ when fewest == most =>
      'somebody who has won ${counted(wins, 'match', 'matches')}, like you',
    _ => 'somebody who has won $fewest to $most matches',
  };
}

/// Looks for the next opponent, or leads to the match with them.
class const _OpponentView({
  required final OnlineArenaCubit cubit,
  required final ArenaRun run,
  required final OnlineArenaReady state,
  required final ValueChanged<String> onOpenMatch,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final OnlineArenaReady(:waited, :matchId, :isBusy) = state;
    return RealmCard(
      padding: const .all(16),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 12,
        children: [
          RealmTag(child: Text('Match ${run.wins + run.losses + 1}')),
          ArenaTitle(
            matchId != null
                ? 'Your match goes on'
                : waited != null
                ? 'Looking for an opponent'
                : 'Your deck is ready',
          ),
          if (matchId != null)
            const Text(
              'Your opponent waits for you, and your time runs. If you do not '
              'come back, you lose.',
            )
          else if (waited != null) ...[
            Row(
              crossAxisAlignment: .start,
              spacing: 12,
              children: [
                const RealmSpinner(size: 20),
                Expanded(
                  child: Text(
                    'We look for ${arenaOpponents(run.wins, waited)}.',
                    key: const ValueKey('corsair_arena_waiting'),
                  ),
                ),
              ],
            ),
            const Text(
              'The match opens by itself. You can look at other pages until '
              'then, but keep the app open.',
            ),
          ] else
            Text(
              'Your opponent will be ${arenaOpponents(run.wins, .zero)}. If '
              'nobody like that is there, others will do after a while.',
            ),
          if (matchId == null)
            Text(lossesText(run), style: context.texts.small),
          if (matchId != null)
            NamedButton(
              name: 'corsair_arena_rejoin',
              label: 'Go to the Match',
              icon: RealmIcons.sword,
              kind: RealmButton.new,
              onPressed: () => onOpenMatch(matchId),
            )
          else if (waited != null)
            NamedButton(
              name: 'corsair_arena_stop',
              label: 'Stop Looking',
              onPressed: isBusy ? null : () => unawaited(cubit.stop()),
            )
          else
            NamedButton(
              name: 'corsair_arena_find',
              label: 'Find an Opponent',
              icon: RealmIcons.sword,
              kind: RealmButton.new,
              onPressed: isBusy ? null : () => unawaited(cubit.find()),
            ),
        ],
      ),
    );
  }
}
