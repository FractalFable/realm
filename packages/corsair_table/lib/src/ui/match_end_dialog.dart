import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import '../sound/table_sound.dart';
import 'checkpoint_dialog.dart';

/// Tells the player that the match of [active] has just ended, a moment after
/// the last blow was seen on [child].
///
/// A match that is already over when it opens has been told before, and the end
/// of a replay is none.
class const MatchEndNotice({
  required final TableActive active,

  /// What the button that leaves the table says.
  required final String exitLabel,

  /// Leaves the table, or `null` if there is nowhere to go.
  required final VoidCallback? onExit,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<MatchEndNotice> createState() => _MatchEndNoticeState();
}

class _MatchEndNoticeState extends State<MatchEndNotice> {
  Timer? _soon;

  @override
  void didUpdateWidget(MatchEndNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.active;
    final after = widget.active;
    if (!_isEndOf(after, after.projectedState.matchId)) {
      _soon?.cancel();
    } else if (before.mode == after.mode &&
        before.projectedState.matchId == after.projectedState.matchId &&
        !before.projectedState.isGameOver) {
      _soon?.cancel();
      _soon = Timer(matchEndDelay, _show);
    }
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  void _show() {
    final cubit = context.read<TableCubit>();
    unawaited(
      showRealmDialog<void>(
        context: context,
        builder: (_) => BlocProvider.value(
          value: cubit,
          child: _MatchEndDialog(
            end: widget.active,
            table: context,
            exitLabel: widget.exitLabel,
            onExit: widget.onExit,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Whether [state] still shows the end of the match [matchId].
bool _isEndOf(TableState state, String matchId) =>
    state is TableActive &&
    state.mode != .replay &&
    state.projectedState.isGameOver &&
    state.projectedState.matchId == matchId;

/// Who has won, in a few words to the player.
String matchEndTitle(TableActive end) {
  final ProjectedGameState(:winner, :viewer) = end.projectedState;
  return switch (winner) {
    null => "It's a draw",
    _ when viewer.seat == null => '${end.handleOf(winner)} won',
    _ when viewer.seat == winner => 'You won!',
    _ => 'You lost',
  };
}

/// Why the match is over, as a sentence to the player, or `null` if nobody said.
String? matchEndReason(TableActive end, GameWords words) {
  final ProjectedGameState(:winner, :viewer, :endReason) = end.projectedState;
  if (winner == null) return null;
  final loser = winner.opponent;
  final isYou = viewer.seat == loser;
  final who = isYou ? 'You' : end.handleOf(loser);
  return switch (endReason) {
    .zeroLifeDamage => '$who took damage with no ${words.life} left.',
    .deckOut =>
      isYou
          ? 'Your deck ran out of cards.'
          : 'The deck of $who ran out of cards.',
    .concede => '$who conceded.',
    .disconnectForfeit => '$who lost the connection for too long.',
    .effect => 'The effect of a card decided the match.',
    .timeLimit => '$who ran out of time.',
    null => null,
  };
}

/// What there is to know about another match with the same opponent.
String? rematchNote(TableActive active) {
  final opponent = active.topHandle;
  return switch (active.rematch) {
    MatchRematchMessage(nextMatchId: _?) => 'The rematch begins.',
    MatchRematchMessage(opponentHere: false) => '$opponent has left.',
    MatchRematchMessage(:final problem?) => problem,
    MatchRematchMessage(asked: true) => 'Waiting for $opponent to accept.',
    MatchRematchMessage(opponentAsked: true, wasRated: true) =>
      '$opponent wants a rematch, without ratings.',
    MatchRematchMessage(opponentAsked: true) => '$opponent wants a rematch.',
    MatchRematchMessage(wasRated: true) => 'A rematch does not change ratings.',
    _ => null,
  };
}

/// The rematch that the viewer of [active] can ask for or accept, if any.
MatchRematchMessage? openRematch(TableActive active) =>
    switch (active.rematch) {
      final rematch?
          when !rematch.asked &&
              rematch.opponentHere &&
              rematch.nextMatchId == null =>
        rematch,
      _ => null,
    };

/// What the button for [rematch] says.
String rematchLabel(MatchRematchMessage rematch) =>
    rematch.opponentAsked ? 'Accept Rematch' : 'Rematch';

class const _MatchEndDialog({
  required final TableActive end,

  /// The table behind this, which is still there when this has closed.
  required final BuildContext table,
  required final String exitLabel,
  required final VoidCallback? onExit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => BlocConsumer<TableCubit, TableState>(
    // Such as when the rematch begins, which nobody has to wait for.
    listenWhen: (_, state) => !_isEndOf(state, end.projectedState.matchId),
    listener: (context, _) {
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    },
    buildWhen: (_, state) => _isEndOf(state, end.projectedState.matchId),
    builder: (context, state) => _build(
      context,
      _isEndOf(state, end.projectedState.matchId) ? state as TableActive : end,
    ),
  );

  Widget _build(BuildContext context, TableActive active) {
    final cubit = context.read<TableCubit>();
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final ProjectedGameState(:winner, :viewer) = active.projectedState;
    final hasWon = winner != null && (viewer.seat ?? winner) == winner;
    final note = active.isTry
        ? 'This was a try, so it does not count.'
        : rematchNote(active);
    // A phone on its side has no room for more than words and buttons.
    final hasIcon = MediaQuery.sizeOf(context).height >= 480;

    /// Closes this first, because [then] can lead away from the table.
    VoidCallback closing([VoidCallback? then]) => () {
      Navigator.of(context).pop();
      then?.call();
    };
    Widget button(
      String name,
      Widget Function(Key key, Widget child) build,
      String label,
    ) {
      final id = 'corsair_match_end_$name';
      return Semantics(
        identifier: id,
        child: build(ValueKey(id), Text(label, textAlign: .center)),
      );
    }

    return RealmDialogFrame(
      key: const ValueKey('corsair_match_end'),
      maxWidth: 400,
      isAlert: true,
      child: SingleChildScrollView(
        padding: const .fromLTRB(24, 24, 24, 20),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            if (hasIcon)
              Center(
                child: _Emblem(
                  icon: hasWon ? RealmIcons.trophy : RealmIcons.flagPennant,
                  background: hasWon ? colors.brand : colors.sunken,
                  foreground: hasWon ? colors.onBrand : colors.inkSoft,
                ),
              ),
            Semantics(
              header: true,
              namesRoute: true,
              container: true,
              child: Text(
                matchEndTitle(active),
                key: const ValueKey('corsair_match_end_title'),
                style: texts.display,
                textAlign: .center,
              ),
            ),
            if (matchEndReason(active, cubit.catalog.words) case final reason?)
              Text(reason, textAlign: .center),
            if (note != null)
              Text(note, style: texts.small, textAlign: .center),
            const SizedBox(height: 4),
            if (active.isTry)
              button(
                'review',
                (key, child) => RealmButton(
                  key: key,
                  onPressed: closing(() => unawaited(cubit.backToReplay())),
                  child: child,
                ),
                'Back to Review',
              )
            else if (onExit case final onExit?)
              button(
                'exit',
                (key, child) => RealmButton(
                  key: key,
                  onPressed: closing(onExit),
                  child: child,
                ),
                exitLabel,
              ),
            if (active.isTry)
              button(
                'try_again',
                (key, child) => RealmButton.outline(
                  key: key,
                  onPressed: closing(
                    cubit.canGoBackToCheckpoint
                        ? () => unawaited(goBackToCheckpoint(table, cubit))
                        : cubit.tryAgain,
                  ),
                  child: child,
                ),
                cubit.canGoBackToCheckpoint
                    ? 'Back to Checkpoint'
                    : 'Try Again',
              )
            else if (cubit.canPlayAgain)
              button(
                'play_again',
                (key, child) => RealmButton.outline(
                  key: key,
                  onPressed: closing(() => unawaited(cubit.playAgain())),
                  child: child,
                ),
                'Play Again',
              )
            else if (openRematch(active) case final rematch?)
              button(
                'rematch',
                (key, child) => RealmButton.outline(
                  key: key,
                  // This stays open and says what the opponent answers.
                  onPressed: active.reconnecting
                      ? null
                      : () => unawaited(cubit.askForRematch()),
                  child: child,
                ),
                rematchLabel(rematch),
              ),
            button(
              'close',
              (key, child) => RealmButton.quiet(
                key: key,
                onPressed: closing(),
                child: child,
              ),
              'Look at the Board',
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture above the words, which grows to its size.
class const _Emblem({
  required final IconData icon,
  required final Color background,
  required final Color foreground,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(
      begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0.4,
      end: 1,
    ),
    duration: const Duration(milliseconds: 450),
    curve: Curves.easeOutBack,
    builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
    child: DecoratedBox(
      decoration: BoxDecoration(color: background, shape: .circle),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Icon(icon, size: 44, color: foreground),
      ),
    ),
  );
}
