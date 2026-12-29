import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../players/open_pair_player.dart'
    if (dart.library.js_interop) '../players/open_pair_player_web.dart';
import 'deck_helper_state.dart';
import 'deck_names.dart';
import 'meta_state.dart';
import 'paced_run.dart';

/// Helps with one deck: fills it up if cards are missing, plays it against the
/// decks of the meta, and tries other cards, but never touches those that the
/// player wants to keep.
///
/// It goes on while the player does something else in the app.
class DeckHelperCubit extends Cubit<DeckHelperState> {
  /// [saveDeck] keeps a deck as a new one and returns what went wrong, or
  /// `null`. The others are for tests.
  DeckHelperCubit({
    required this.catalog,
    required this.saveDeck,
    int Function()? newSeed,
    ImproverEffort Function(MetaEffort effort)? effortOf,
    this.difficulty = .planning,
    PairPlayer Function(CardCatalog catalog) openPlayer = openPairPlayer,
  }) : _run = PacedRun(() => openPlayer(catalog)),
       _newSeed = newSeed ?? (() => math.Random().nextInt(0x7FFFFFFF) + 1),
       _effortOf = effortOf ?? ((effort) => effort.effort),
       super(DeckHelperState());

  final CardCatalog catalog;
  final Future<String?> Function(DeckList deck) saveDeck;

  /// Who plays the deck. The best bot there is, so that the advice gets better
  /// whenever that one does.
  final BotDifficulty difficulty;
  final int Function() _newSeed;
  final ImproverEffort Function(MetaEffort effort) _effortOf;
  final PacedRun _run;

  /// Brings [deck], which may lack cards. The same deck again keeps what was
  /// chosen and found. During a run, another deck has to wait.
  void open(DeckList deck, {GameFormat? format}) {
    final current = state.deck;
    if (current != null &&
        current.leaderId == deck.leaderId &&
        current.name == deck.name &&
        state.format?.id == format?.id &&
        deckDifference(current, deck).isEmpty) {
      emit(state.copyWith(next: () => null));
      return;
    }
    if (state.isRunning) {
      emit(state.copyWith(next: () => (deck: deck, format: format)));
      return;
    }
    final missing = catalog.rules.minDeckSize - deck.mainDeckCount;
    emit(
      DeckHelperState(
        deck: deck,
        format: format,
        issues: [
          for (final issue in validateDeck(deck, catalog, format: format))
            if (issue.code != .wrongMainDeckSize || missing <= 0) issue,
        ],
        missingCards: math.max(0, missing),
        // Whoever brings only a few cards means those.
        keep: missing > 0
            ? {for (final entry in deck.mainDeck) _base(entry.cardId)}
            : const {},
        opponents: _opponents(format),
        reach: state.reach,
        effort: state.effort,
        owned: state.owned,
        isOwnedOnly: state.isOwnedOnly,
      ),
    );
  }

  /// Turns to the deck that waits, and gives up what runs.
  void openNext() {
    if (state.next case (:final deck, :final format)) {
      stop();
      open(deck, format: format);
    }
  }

  /// Builds a whole deck for [leaderId], or for any Leader but the last one.
  /// If the helper is busy, the Leader waits like another deck. A chosen one has
  /// to be among [leadersFor].
  Future<void> build({String? leaderId, GameFormat? format}) async {
    final leader = leaderId == null
        ? _anyLeader(format)
        : catalog.require(leaderId);
    if (leader == null) {
      return;
    }
    open(
      DeckList(
        name: leader.nameWithId,
        leaderId: leader.id,
        mainDeck: const [],
      ),
      format: format,
    );
    if (state.next == null) {
      await help();
    }
  }

  /// The Leaders for whom [build] can make a deck in [format].
  List<CardDefinition> leadersFor(GameFormat? format) =>
      _leaders[format?.id] ??= DeckForge(catalog).leadersFor(format);

  final Map<String?, List<CardDefinition>> _leaders = {};

  CardDefinition? _anyLeader(GameFormat? format) {
    final all = leadersFor(format);
    final owned = [
      if (state.isOwnedOnly)
        for (final leader in all)
          if (state.owned?.containsKey(leader.baseCardId) ?? false) leader,
    ];
    final whole = [
      for (final leader in owned)
        if (_lackingFor(leader, format) == 0) leader,
    ];
    // If no Leader has enough cards, the screen says so for one of them.
    final leaders = [
      whole,
      owned,
      all,
    ].firstWhere((leaders) => leaders.isNotEmpty, orElse: () => const []);
    final last = state.deck?.leaderId;
    final others = [
      for (final leader in leaders)
        if (last == null || leader.baseCardId != _base(last)) leader,
    ];
    final choices = others.isEmpty ? leaders : others;
    return choices.isEmpty
        ? null
        : choices[SeededRng(_newSeed()).nextInt(choices.length).$1];
  }

  /// What a new deck for [leader] would lack. What the player does not want in
  /// the open deck is no wish for another one.
  int _lackingFor(CardDefinition leader, GameFormat? format) => _lacking(
    DeckList(name: leader.name, leaderId: leader.id, mainDeck: const []),
    format,
    const {},
  );

  int _lacking(DeckList deck, GameFormat? format, Set<String> avoid) {
    final missing = catalog.rules.minDeckSize - deck.mainDeckCount;
    return missing <= 0
        ? 0
        : math.max(
            0,
            missing -
                DeckForge(catalog).roomFor(
                  deck,
                  format: format,
                  avoid: avoid,
                  owned: state.ownedLimit,
                ),
          );
  }

  /// How many cards the deck would still lack with all that may come in. Above
  /// 0, [help] does nothing.
  int get lackingCards => switch (state.deck) {
    final deck? when state.canRun => _lacking(deck, state.format, state.avoid),
    _ => 0,
  };

  /// The cards that the player owns, by base ID, or `null` while nobody knows. A
  /// run goes on with those that it began with.
  void setOwned(Map<String, int>? owned) =>
      emit(state.copyWith(owned: () => owned));

  /// Whether only cards that the player owns may come into the deck.
  void setOwnedOnly({required bool isOwnedOnly}) {
    if (!state.isRunning) {
      emit(state.copyWith(isOwnedOnly: isOwnedOnly));
    }
  }

  static String _base(String cardId) => normalizeBaseCardId(cardId);

  /// The decks of the meta that come with the cards. If the pack knows how
  /// people do with some of them, only those.
  List<HelperOpponent> _opponents(GameFormat? format) {
    final results = catalog.manifest.results;
    final legal = [
      for (final starter in catalog.starterDecks)
        if (validateDeck(starter.deck, catalog, format: format).isEmpty)
          starter.deck,
    ];
    final known = [
      for (final deck in legal)
        if ((results?.matchesOf(deck.leaderId) ?? 0) > 0) deck,
    ];
    final opponents = [
      for (final deck in known.isEmpty ? legal : known)
        HelperOpponent(
          meta: MetaDeck(
            deck: deck,
            weight: known.isEmpty ? 1 : results!.matchesOf(deck.leaderId),
          ),
          isIncluded: true,
          botAdvantage: results?.botAdvantage(deck.leaderId),
        ),
    ];
    final trusted = [
      for (final opponent in opponents)
        opponent.copyWith(isIncluded: !opponent.isMisplayed),
    ];
    return trusted.any((o) => o.isIncluded) ? trusted : opponents;
  }

  /// Whether all copies of [cardId] have to stay.
  void setKept(String cardId, {required bool isKept}) {
    if (!state.isRunning) {
      final base = _base(cardId);
      emit(
        state.copyWith(
          keep: isKept
              ? {...state.keep, base}
              : ({...state.keep}..remove(base)),
        ),
      );
    }
  }

  /// Whether the helper must not suggest [cardId].
  void setAvoided(String cardId, {required bool isAvoided}) {
    if (!state.isRunning) {
      final base = _base(cardId);
      emit(
        state.copyWith(
          avoid: isAvoided
              ? {...state.avoid, base}
              : ({...state.avoid}..remove(base)),
        ),
      );
    }
  }

  void setIncluded(HelperOpponent opponent, {required bool isIncluded}) {
    if (!state.isRunning) {
      emit(
        state.copyWith(
          opponents: [
            for (final o in state.opponents)
              if (identical(o, opponent))
                o.copyWith(isIncluded: isIncluded)
              else
                o,
          ],
        ),
      );
    }
  }

  void setReach(HelperReach reach) {
    if (!state.isRunning) {
      emit(state.copyWith(reach: reach));
    }
  }

  void setEffort(MetaEffort effort) {
    if (!state.isRunning) {
      emit(state.copyWith(effort: effort));
    }
  }

  /// Looks for the best way to play the idea of the deck.
  Future<void> help() async {
    final deck = state.deck;
    if (deck == null || !state.canRun || lackingCards > 0) {
      return;
    }
    final format = state.format;
    final wasFilledUp = state.missingCards > 0;
    final effort = _effortOf(state.effort);
    final opponents = [for (final o in state.included) o.meta];
    final copies = <String, int>{};
    for (final entry in deck.mainDeck) {
      final base = _base(entry.cardId);
      if (state.keep.contains(base)) {
        copies.update(
          base,
          (n) => n + entry.count,
          ifAbsent: () => entry.count,
        );
      }
    }
    final wishes = DeckWishes(
      keep: copies,
      avoid: state.avoid,
      // The cards that only fill up the deck are nobody's idea.
      maxChanges: wasFilledUp ? null : state.reach.cards,
      owned: state.ownedLimit,
    );
    emit(
      state.copyWith(
        run: () => const HelperRun(
          progress: 0,
          timeLeft: null,
          swaps: [],
          isChecking: false,
        ),
        hasFailed: false,
      ),
    );
    var most = effort.maxGames;
    try {
      final hasEnded = await _run.follow(
        (player) {
          final drafts = DeckForge(catalog).drafts(
            deck,
            models: [
              for (final starter in catalog.starterDecks)
                if (validateDeck(starter.deck, catalog, format: format).isEmpty)
                  starter.deck,
            ],
            format: format,
            avoid: wishes.avoid,
            owned: wishes.owned,
          );
          most = effort.maxGamesWith(drafts.length);
          return DeckImprover(
            catalog: catalog,
            meta: opponents,
            format: format,
            effort: effort,
            difficulty: difficulty,
            // More guesses take much longer and hardly play better.
            thinking: const PlanningEffort(guesses: 1),
            wishes: wishes,
            seed: _newSeed(),
          ).run(drafts.first, others: drafts.sublist(1), player: player);
        },
        (step, timeLeft) => emit(
          step is ImproverDone
              ? state.copyWith(
                  advice: () => HelperAdvice(
                    start: step.first,
                    deck: step.deck,
                    wasFilledUp: wasFilledUp,
                    result: step,
                    bot: difficulty,
                    opponents: opponents,
                  ),
                )
              : state.copyWith(
                  run: () => HelperRun(
                    progress: step.gamesPlayed / most,
                    timeLeft: timeLeft(step.gamesPlayed, most),
                    swaps: step.swaps,
                    isChecking: step is ImproverChecking,
                  ),
                ),
        ),
        isImportant: (step) => step is ImproverDone,
      );
      if (!hasEnded) {
        return;
      }
    } on Object catch (error, stackTrace) {
      // An operator's own cards can hold combinations that nobody has tried.
      addError(error, stackTrace);
      emit(state.copyWith(hasFailed: true));
    }
    emit(state.copyWith(run: () => null));
  }

  /// Ends the run without new advice.
  void stop() {
    if (state.isRunning) {
      _run.stop();
      emit(state.copyWith(run: () => null));
    }
  }

  /// Forgets the deck, because the next one belongs to somebody else.
  void reset() {
    _run.stop();
    emit(
      DeckHelperState(
        reach: state.reach,
        effort: state.effort,
        isOwnedOnly: state.isOwnedOnly,
      ),
    );
  }

  /// Saves the deck of the advice as a new one.
  Future<void> save() async {
    final advice = state.advice;
    if (advice == null ||
        !advice.hasNewDeck ||
        advice.saving == .now ||
        advice.saving == .done) {
      return;
    }
    void mark(ImprovementSaving saving) {
      if (!isClosed && identical(state.advice?.result, advice.result)) {
        emit(state.copyWith(advice: () => state.advice?.withSaving(saving)));
      }
    }

    mark(.now);
    try {
      final deck = DeckList(
        name: nameWithSuffix(
          advice.deck.name,
          state.isFromLeader ? '' : ' (helped)',
        ),
        leaderId: advice.deck.leaderId,
        mainDeck: advice.deck.mainDeck,
      );
      mark(await saveDeck(deck) == null ? .done : .failed);
    } on Object catch (error, stackTrace) {
      mark(.failed);
      addError(error, stackTrace);
    }
  }

  @override
  Future<void> close() {
    _run.stop();
    return super.close();
  }
}
