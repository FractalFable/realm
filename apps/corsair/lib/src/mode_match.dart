import 'dart:async';

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';

/// A match against the bot that belongs to a solo mode with matches of its own.
@immutable
class const ModeMatch({
  /// Which match of the mode this is. A match that was left is only continued
  /// under the same name.
  required final String name,

  /// Whose matches these are. Each mode keeps one unfinished match.
  required final String slot,

  /// The cards of this match, which can be others than those of the app.
  required final CardCatalog catalog,
  required final DeckList deck,
  required final DeckList opponentDeck,
  required final String opponentName,
  required final BotDifficulty difficulty,
  required final MatchTerms terms,
});

/// The name of the unfinished match in [slot], or `null` if there is none.
String? unfinishedModeMatch(AppStorage storage, String slot) =>
    LocalMatchStore(storage, slot: slot).load(.soloBot)?.record.matchId;

/// The table for a [ModeMatch], with a cubit of its own so that it leaves the
/// normal matches alone.
class ModeMatchScreen extends StatefulWidget {
  /// Creates a [ModeMatchScreen].
  const ModeMatchScreen({
    required this.match,
    required this.storage,
    required this.playerHandle,
    required this.onEnded,
    required this.onLeave,
    super.key,
    this.onlyContinues = false,
  });

  /// What to play. Fixed once the table is open.
  final ModeMatch match;

  /// Keeps the match while it is unfinished.
  final AppStorage storage;

  /// What the player is called.
  final String playerHandle;

  /// Called once with the last state, in which the player sits at `bottomSeat`.
  /// A concession counts as a loss, and leaving the table does not end a match.
  final void Function(TableActive end, {required bool won}) onEnded;

  /// Goes back to the mode.
  final VoidCallback onLeave;

  /// Whether to leave at once if [match] has not begun, as when the page was
  /// loaded again after its end.
  final bool onlyContinues;

  @override
  State<ModeMatchScreen> createState() => _ModeMatchScreenState();
}

class _ModeMatchScreenState extends State<ModeMatchScreen> {
  late final ModeMatch _match = widget.match;
  late final TableCubit _table = TableCubit(
    catalog: _match.catalog,
    localMatches: LocalMatchStore(widget.storage, slot: _match.slot),
  );
  bool _hasEnded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    unawaited(_table.close());
    super.dispose();
  }

  Future<void> _open() async {
    if (await _table.resumeLocalMatch(.soloBot, matchId: _match.name)) {
      return;
    }
    if (!mounted) {
      return;
    }
    if (widget.onlyContinues) {
      widget.onLeave();
      return;
    }
    await _table.startSoloBot(
      playerDeck: _match.deck,
      botDeck: _match.opponentDeck,
      difficulty: _match.difficulty,
      seed: newMatchSeed(),
      playerHandle: widget.playerHandle,
      botHandle: _match.opponentName,
      terms: _match.terms,
      matchId: _match.name,
    );
  }

  void _onTable(BuildContext context, TableState state) {
    // Watching the match again afterwards is a replay, which ends, too.
    if (state is TableActive &&
        state.mode == .soloBot &&
        state.projectedState.isGameOver &&
        !_hasEnded) {
      _hasEnded = true;
      widget.onEnded(
        state,
        won: state.projectedState.winner == state.bottomSeat,
      );
    }
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: _table,
    child: BlocListener<TableCubit, TableState>(
      listener: _onTable,
      child: GameTableScreen(
        onBack: widget.onLeave,
        cardArtBuilder: (context, card, fallback) => CorsairCardArt(
          card: card,
          catalog: _match.catalog,
          fallback: fallback,
        ),
      ),
    ),
  );
}
