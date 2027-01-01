import 'dart:async';

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart' show SharedMatchMode;
import 'package:corsair_review/corsair_review.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

import 'app_version.dart';
import 'match_review.dart';
import 'settings_page.dart';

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

  /// The [catalog] of the app, for those who watch: they have the same.
  required final CardCatalog appCatalog,
  required final SharedMatchMode mode,

  /// What the player and the opponent have for the whole match.
  final List<Treasure> treasures = const [],
  final List<Treasure> opponentTreasures = const [],

  /// Decides the deal, or `null` for a new one each time.
  final int? seed,

  /// How the bot teaches, if this is a lesson.
  final LessonHelp? lesson,
});

/// How long each step of the bot is shown, in every solo match.
const Duration opponentStepInterval = Duration(milliseconds: 900);

/// The slots of all solo modes. Their matches go when the player signs out.
const List<String> modeSlots = [
  voyageSlot,
  learningSlot,
  arenaSlot,
  botTournamentSlot,
];

/// The slot of voyages.
const String voyageSlot = 'voyage';

/// The slot of the arena.
const String arenaSlot = 'arena';

/// The slot of the tournament against bots.
const String botTournamentSlot = PlayedResult.botTournamentMode;

/// The slot of the learning path.
const String learningSlot = 'learning';

/// The name of the unfinished match in [slot], or `null` if there is none that
/// can go on with [catalog]. Plays that match through to find out.
String? unfinishedModeMatch(
  AppStorage storage,
  String slot, {
  required CardCatalog catalog,
}) {
  final matches = LocalMatchStore(storage, slot: slot);
  final name = matches.load(.soloBot)?.record.matchId;
  if (name == null) {
    return null;
  }
  final table = TableCubit(catalog: catalog, localMatches: matches);
  final canResume = table.canResumeLocalMatch(.soloBot);
  unawaited(table.close());
  return canResume ? name : null;
}

/// Builds the table of a mode once, when its page opens. The app builds its
/// pages again when the cards or the player change, but a match goes on with
/// what it began with.
class ModeMatchPage extends StatefulWidget {
  /// Creates a [ModeMatchPage].
  const ModeMatchPage({required this.open, super.key});

  /// Makes the table.
  final ModeMatchScreen Function() open;

  @override
  State<ModeMatchPage> createState() => _ModeMatchPageState();
}

class _ModeMatchPageState extends State<ModeMatchPage> {
  late final ModeMatchScreen _screen = widget.open();

  @override
  Widget build(BuildContext context) => _screen;
}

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
    required this.leaveLabel,
    super.key,
    this.openBotThinker,
    this.onlyContinues = false,
  });

  /// What to play. Fixed once the table is open.
  final ModeMatch match;

  /// Keeps the match while it is unfinished.
  final AppStorage storage;

  /// What the player is called.
  final String playerHandle;

  /// Called once with the last state, in which the player sits at `bottomSeat`.
  /// This comes before the last steps of the bot are shown, so that a player who
  /// leaves or closes the page meanwhile still gets the result.
  /// A concession counts as a loss, and leaving the table does not end a match.
  final void Function(TableActive end, {required bool won}) onEnded;

  /// Goes back to the mode.
  final VoidCallback onLeave;

  /// What the button for [onLeave] says at the end of the match.
  final String leaveLabel;

  /// Opens another thread for the bot, see [TableCubit].
  final OpenBotThinker? openBotThinker;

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
    matchLogs: MatchLogStore(widget.storage),
    flagStore: ReplayFlagStore(widget.storage),
    appVersion: appVersion,
    openBotThinker: widget.openBotThinker,
    opponentStepInterval: opponentStepInterval,
  );
  late final _treasures = {
    PlayerSeat.p1: _match.treasures,
    PlayerSeat.p2: _match.opponentTreasures,
  };
  bool _hasEnded = false;

  /// Whether there is nothing to go on with, see [ModeMatchScreen.onlyContinues].
  bool _leaves = false;

  @override
  void initState() {
    super.initState();
    _open();
    // Not while the page is built: both callbacks change other pages.
    scheduleMicrotask(() {
      if (!mounted) {
        return;
      }
      if (_leaves) {
        widget.onLeave();
      } else {
        // The last steps of the bot can have ended a match that goes on.
        _onTable();
      }
    });
  }

  @override
  void dispose() {
    unawaited(_table.close());
    super.dispose();
  }

  /// Has the match ready for the first frame, or the player would see a table
  /// without one until the cards are dealt. This table has no online matches,
  /// so it waits for nothing.
  void _open() {
    unawaited(_table.resumeLocalMatch(.soloBot, matchId: _match.name));
    if (_table.state is! TableIdle) {
      return;
    }
    if (widget.onlyContinues) {
      _leaves = true;
      return;
    }
    unawaited(
      _table.startSoloBot(
        playerDeck: _match.deck,
        botDeck: _match.opponentDeck,
        difficulty: _match.difficulty,
        seed: _match.seed ?? newMatchSeed(),
        playerHandle: widget.playerHandle,
        botHandle: _match.opponentName,
        terms: _match.terms,
        matchId: _match.name,
      ),
    );
  }

  void _onTable() {
    if (_hasEnded) {
      return;
    }
    if (_table.localOutcome case final end?
        when end.projectedState.isGameOver) {
      _hasEnded = true;
      widget.onEnded(end, won: end.projectedState.winner == end.bottomSeat);
    }
  }

  @override
  Widget build(BuildContext context) =>
      _leaves ? const RealmPage(child: SizedBox.shrink()) : _buildTable();

  Widget _buildTable() => BlocProvider.value(
    value: _table,
    child: BlocListener<TableCubit, TableState>(
      listener: (_, _) => _onTable(),
      child: MatchReviewScope(
        child: SharesMatch(
          mode: _match.mode,
          cards: [
            for (final card in _match.catalog.byId.values)
              if (_match.appCatalog[card.id] == null) card,
          ],
          treasures: _treasures,
          child: GameTableScreen(
            onBack: widget.onLeave,
            exitLabel: widget.leaveLabel,
            treasures: _treasures,
            storage: widget.storage,
            reviewBuilder: buildMatchReview,
            openCoach: openCoach,
            lesson: _match.lesson,
            onOpenMusic: musicOpener(context),
            onOpenSettings: (context) =>
                unawaited(showSettingsPage(context, catalog: _match.catalog)),
            cardArtBuilder: (context, card, fallback) => CorsairCardArt(
              card: card,
              tint: CardArtTint.maybeOf(context),
              catalog: _match.catalog,
              fallback: fallback,
            ),
          ),
        ),
      ),
    ),
  );
}
