import 'dart:async';

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_review/corsair_review.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';

import 'match_review.dart';
import 'settings_page.dart';
import 'tournament_pages.dart';

/// What a table opens with.
sealed class TableLaunch {
  const TableLaunch();
}

/// A match against the bot.
final class SoloLaunch extends TableLaunch {
  const SoloLaunch({
    this.deck,
    this.opponentDeck,
    this.difficulty = .planning,
    this.style = .balanced,
    this.seed,
    this.resume = false,
  });

  final DeckList? deck;

  /// What the bot plays, or `null` for a random one of the decks that are on
  /// in [BotDeckStore]. With a [seed], `null` is always the same starter deck.
  final DeckList? opponentDeck;
  final BotDifficulty difficulty;
  final BotStyle style;

  /// Which deal to play, or `null` for a new one.
  final int? seed;

  /// Whether to go on with the match that the device kept, if there is one.
  final bool resume;
}

/// A match without an opponent.
final class GoldfishLaunch extends TableLaunch {
  const GoldfishLaunch({this.deck, this.seed, this.resume = false});

  final DeckList? deck;

  /// Which deal to play, or `null` for a new one.
  final int? seed;

  /// Whether to go on with the match that the device kept, if there is one.
  final bool resume;
}

/// A match in which the player plays both decks.
final class BothSidesLaunch extends TableLaunch {
  const BothSidesLaunch({this.setup, this.seed});

  /// The decks, or `null` to go on with the match that the device kept.
  final BothSidesSetupDraft? setup;

  /// Which deal to play, or `null` for a new one.
  final int? seed;
}

/// A match on the server.
final class OnlineMatchLaunch extends TableLaunch {
  const OnlineMatchLaunch({required this.matchId});

  final String matchId;
}

/// A match that is over, or the last one of this device.
final class ReplayLaunch extends TableLaunch {
  const ReplayLaunch({this.replay, this.played});

  final MatchReplayResponse? replay;

  /// A match from this device instead.
  final MatchRecord? played;
}

/// A try from a step of a match that this device has kept.
final class TryLaunch extends TableLaunch {
  const TryLaunch({required this.match, required this.step});

  final MatchRecord match;
  final int step;
}

/// A match of two bots.
final class WatchLaunch extends TableLaunch {
  const WatchLaunch(this.setup);

  final WatchSetupDraft setup;
}

/// The page of a table, which opens with [launch].
class TablePage extends StatefulWidget {
  const TablePage({
    required this.launch,
    required this.storage,
    required this.resolveDefaultDeck,
    required this.resolvePlayerHandle,
    required this.onBack,
    this.onRematch,
    this.onLeft,
    this.exitLabel,
    super.key,
  });

  /// Runs when the page of an online match is gone, however the player left.
  final VoidCallback? onLeft;

  /// Opens the next match with the same opponent.
  final ValueChanged<String>? onRematch;
  final TableLaunch launch;
  final AppStorage storage;
  final DeckList Function() resolveDefaultDeck;
  final String Function() resolvePlayerHandle;
  final VoidCallback onBack;

  /// Where [onBack] leads after the match, or `null` for the lobby.
  final String? exitLabel;

  @override
  State<TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<TablePage> {
  /// Where the last match of this page began.
  TableCubit? _table;

  @override
  void initState() {
    super.initState();
    _triggerLaunch(widget.launch);
  }

  /// The browser's way back leaves the table, too. Otherwise the opponent would
  /// see somebody there who is gone, and two bots would play on for nobody.
  @override
  void dispose() {
    if (widget.launch case OnlineMatchLaunch(:final matchId)) {
      unawaited(_table?.leaveOnlineMatch(matchId));
      widget.onLeft?.call();
    }
    if (widget.launch is WatchLaunch) {
      // Nobody can hear of it while the page closes.
      scheduleMicrotask(() => _table?.pauseReplay());
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant TablePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldRelaunch(oldWidget.launch, widget.launch)) {
      _triggerLaunch(widget.launch);
    }
  }

  bool _shouldRelaunch(TableLaunch previous, TableLaunch next) => switch ((
    previous,
    next,
  )) {
    (
      SoloLaunch(
        deck: final a,
        opponentDeck: final oppA,
        difficulty: final dA,
        style: final styleA,
        seed: final seedA,
      ),
      SoloLaunch(
        deck: final b,
        opponentDeck: final oppB,
        difficulty: final dB,
        style: final styleB,
        seed: final seedB,
      ),
    ) =>
      !_sameDeck(a, b) ||
          !_sameDeck(oppA, oppB) ||
          dA != dB ||
          styleA != styleB ||
          seedA != seedB,
    (
      GoldfishLaunch(deck: final a, seed: final seedA),
      GoldfishLaunch(deck: final b, seed: final seedB),
    ) =>
      !_sameDeck(a, b) || seedA != seedB,
    (
      OnlineMatchLaunch(matchId: final a),
      OnlineMatchLaunch(matchId: final b),
    ) =>
      a != b,
    (
      ReplayLaunch(replay: final a, played: final playedA),
      ReplayLaunch(replay: final b, played: final playedB),
    ) =>
      a?.summary.matchId != b?.summary.matchId || playedA?.id != playedB?.id,
    (
      BothSidesLaunch(setup: final a, seed: final seedA),
      BothSidesLaunch(setup: final b, seed: final seedB),
    ) =>
      !identical(a, b) || seedA != seedB,
    (
      TryLaunch(match: final a, step: final stepA),
      TryLaunch(match: final b, step: final stepB),
    ) =>
      a.id != b.id || stepA != stepB,
    (WatchLaunch(setup: final a), WatchLaunch(setup: final b)) => !identical(
      a,
      b,
    ),
    _ => true,
  };

  static bool _sameDeck(DeckList? a, DeckList? b) {
    if (identical(a, b)) {
      return true;
    }
    if (a == null || b == null) {
      return false;
    }
    if (a.name != b.name ||
        a.leaderId != b.leaderId ||
        a.mainDeck.length != b.mainDeck.length) {
      return false;
    }
    for (var i = 0; i < a.mainDeck.length; i++) {
      if (a.mainDeck[i].cardId != b.mainDeck[i].cardId ||
          a.mainDeck[i].count != b.mainDeck[i].count) {
        return false;
      }
    }
    return true;
  }

  Future<void> _startLocal(
    TableCubit table, {
    required TableMode mode,
    required bool resume,
    required Future<void> Function() start,
  }) async {
    // Asked before, because the answer of the other call comes only after the
    // first frame, which would show a table without a match.
    if (resume && table.canResumeLocalMatch(mode)) {
      await table.resumeLocalMatch(mode);
    } else {
      await start();
    }
  }

  DeckList? _randomBotDeck(TableCubit table, DeckList playerDeck) {
    final decks = soloDecks(
      catalog: table.catalog,
      saved: switch (context.read<DeckBuilderCubit>().state) {
        DeckBuilderReady(:final decks) => decks,
        DeckBuilderLoading() || DeckBuilderFailure() => const [],
      },
    );
    return randomSoloOpponent(
      decks: decks,
      against: playerDeck,
      off: BotDeckStore(widget.storage).offAmong(decks),
    );
  }

  void _triggerLaunch(TableLaunch launch) {
    final table = _table = context.read<TableCubit>();
    final handle = widget.resolvePlayerHandle();
    switch (launch) {
      case SoloLaunch(
        :final deck,
        :final opponentDeck,
        :final difficulty,
        :final style,
        :final seed,
        :final resume,
      ):
        unawaited(
          _startLocal(
            table,
            mode: .soloBot,
            resume: resume,
            start: () {
              final playerDeck = deck ?? widget.resolveDefaultDeck();
              return table.startSoloBot(
                replacesKept: !resume,
                playerDeck: playerDeck,
                botDeck:
                    opponentDeck ??
                    (seed == null ? _randomBotDeck(table, playerDeck) : null),
                difficulty: difficulty,
                seed: seed ?? newMatchSeed(),
                playerHandle: handle,
                style: style,
                botHandle: soloBotName(difficulty, style),
              );
            },
          ),
        );
      case GoldfishLaunch(:final deck, :final seed, :final resume):
        unawaited(
          _startLocal(
            table,
            mode: .goldfish,
            resume: resume,
            start: () => table.startGoldfish(
              replacesKept: !resume,
              playerDeck: deck ?? widget.resolveDefaultDeck(),
              seed: seed ?? newMatchSeed(),
              playerHandle: handle,
            ),
          ),
        );
      case BothSidesLaunch(:final setup, :final seed):
        final resume = setup == null && seed == null;
        final first = setup?.first ?? widget.resolveDefaultDeck();
        final second =
            setup?.second ??
            table.catalog.opponentDeck(against: first) ??
            first;
        final (firstName, secondName) = soloSideNames(first, second);
        unawaited(
          _startLocal(
            table,
            mode: .bothSides,
            resume: resume,
            start: () => table.startBothSides(
              replacesKept: !resume,
              firstDeck: first,
              secondDeck: second,
              firstHandle: firstName,
              secondHandle: secondName,
              seed: seed ?? newMatchSeed(),
            ),
          ),
        );
      case WatchLaunch(:final setup):
        final (first, second) = setup.names;
        unawaited(
          table.watchBots(
            p1: setup.first,
            p2: setup.second,
            p1Handle: first,
            p2Handle: second,
            seed: newMatchSeed(),
          ),
        );
      case OnlineMatchLaunch(:final matchId):
        if (matchId.trim().isNotEmpty) {
          unawaited(table.joinOnlineMatch(matchId: matchId));
        }
      case TryLaunch(:final match, :final step):
        unawaited(table.tryPlayedMatch(match, step));
      case ReplayLaunch(:final replay, :final played):
        if (replay != null) {
          unawaited(
            table.loadReplay(
              record: replay.record,
              p1Handle: replay.summary.p1Handle,
              p2Handle: replay.summary.p2Handle,
              // Players see their own match from their side.
              viewer: handle == replay.summary.p1Handle
                  ? .p1
                  : handle == replay.summary.p2Handle
                  ? .p2
                  : .spectator,
              // People played it, but nobody kept what it looked like.
              looks: const {},
            ),
          );
        } else if (played != null) {
          unawaited(table.loadPlayedMatch(played));
        } else if (table.localReplayRecord != null) {
          unawaited(table.openLocalReplay());
        }
    }
  }

  /// The next match with the same opponent, once it has started.
  String? _rematchOf(TableState state) => switch ((widget.launch, state)) {
    (
      OnlineMatchLaunch(:final matchId),
      TableActive(:final projectedState, :final rematch?),
    )
        when projectedState.matchId == matchId =>
      rematch.nextMatchId,
    _ => null,
  };

  @override
  Widget build(BuildContext context) => BlocListener<TableCubit, TableState>(
    listenWhen: (before, after) => _rematchOf(before) != _rematchOf(after),
    listener: (_, state) {
      if (_rematchOf(state) case final next?) {
        widget.onRematch?.call(next);
      }
    },
    child: MatchReviewScope(
      child: SharesMatch(
        child: TableWithTournamentNotice(
          child: GameTableScreen(
            onBack: widget.onBack,
            exitLabel: widget.exitLabel ?? 'Return to Lobby',
            storage: widget.storage,
            reviewBuilder: buildMatchReview,
            openCoach: openCoach,
            onOpenMusic: musicOpener(context),
            onOpenSettings: (context) => unawaited(
              showSettingsPage(
                context,
                catalog: context.read<TableCubit>().catalog,
              ),
            ),
            cardArtBuilder: (context, card, fallback) => CorsairCardArt(
              card: card,
              tint: CardArtTint.maybeOf(context),
              catalog: context.read<TableCubit>().catalog,
              fallback: fallback,
            ),
          ),
        ),
      ),
    ),
  );
}
