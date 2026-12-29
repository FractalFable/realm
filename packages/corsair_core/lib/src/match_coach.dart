import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'bot_thoughts.dart';
import 'card_catalog.dart';
import 'deck.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'planning_bot.dart';
import 'projector.dart';
import 'rng.dart';
import 'solo_bot.dart';

/// One thing that a player could do now, as a [MatchCoach] sees it.
@immutable
class const CoachIdea({
  required final GameAction action,

  /// What it is, in words for the player.
  required final String move,

  /// How likely the player wins after it, from 0 to 1. `null` where the bot
  /// compares nothing.
  final double? chance,
}) {
  /// Decodes what [toJson] wrote.
  factory CoachIdea.fromJson(Map<String, Object?> json) => CoachIdea(
    action: GameAction.fromJson((json['action']! as Map).cast()),
    move: json['move']! as String,
    chance: (json['chance'] as num?)?.toDouble(),
  );

  /// The cards that [action] is about, by instance.
  Set<String> get cards => switch (action) {
    AttachEnergyAction(:final targetInstanceId) => {targetInstanceId},
    PlayCardAction(:final handInstanceId, :final trashCharacterInstanceId) => {
      handInstanceId,
      ?trashCharacterInstanceId,
    },
    ActivateAbilityAction(:final sourceInstanceId) => {sourceInstanceId},
    DeclareAttackAction(:final attackerInstanceId, :final targetInstanceId) => {
      attackerInstanceId,
      targetInstanceId,
    },
    DeclareBlockerAction(:final blockerInstanceId) => {?blockerInstanceId},
    PlayCounterCardAction(:final handInstanceId) => {handInstanceId},
    SelectTargetsAction(:final targetInstanceIds) => {...targetInstanceIds},
    SelectRevealedCardAction(:final chosenInstanceId) => {?chosenInstanceId},
    _ => const {},
  };

  /// Encodes this idea to JSON.
  Map<String, Object?> toJson() => {
    'action': action.toJson(),
    'move': move,
    'chance': ?chance,
  };

  @override
  bool operator ==(Object other) =>
      other is CoachIdea &&
      MatchCoach._isSame(other.action, action) &&
      other.move == move &&
      other.chance == chance;

  @override
  int get hashCode => Object.hash(move, chance);
}

/// What a [MatchCoach] says about one decision.
///
/// It is an estimate: the bot plays only this turn through, guesses the hidden
/// cards, and misjudges some cards.
@immutable
class const CoachAdvice({
  /// The best first, and at least one.
  required final List<CoachIdea> ideas,

  /// Whether the first idea is better than the second by more than chance. If
  /// not, they are about as good.
  final bool isClear = false,

  /// How likely the attacks of this turn win the match, if that is likely.
  final double? winNow,
}) {
  /// Decodes what [toJson] wrote.
  factory CoachAdvice.fromJson(Map<String, Object?> json) => CoachAdvice(
    ideas: [
      for (final idea in json['ideas']! as List<Object?>)
        CoachIdea.fromJson((idea! as Map).cast()),
    ],
    isClear: json['isClear'] as bool? ?? false,
    winNow: (json['winNow'] as num?)?.toDouble(),
  );

  CoachIdea get best => ideas.first;

  /// Encodes this advice to JSON.
  Map<String, Object?> toJson() => {
    'ideas': [for (final idea in ideas) idea.toJson()],
    if (isClear) 'isClear': true,
    'winNow': ?winNow,
  };
}

/// Gives advice in a match that is still going on. Where the bot thinks does
/// not matter to who asks.
abstract interface class Coach {
  /// What the player at [seat] could do after all actions of [record]. `null` if
  /// they have nothing to choose. Fails if there can be no advice.
  Future<CoachAdvice?> advise(ReplayRecord record, PlayerSeat seat);

  /// Stops what is still going on. Answers that are awaited fail or never come.
  void close();
}

/// Opens a [Coach] for matches with the cards of a catalog.
typedef OpenCoach = Coach Function(CardCatalog catalog);

/// Says what a [PlanningBot] would do in the place of a player, with the same
/// knowledge: the hidden cards are guessed, so neither the advice nor its numbers
/// depend on what they are.
class MatchCoach {
  /// Uses the bot of the card pack, whichever that is.
  MatchCoach(this.catalog)
    : _engine = GameEngine(catalog, writesLog: false),
      _rules = SoloBot(catalog),
      _bot = PlanningBot(
        catalog,
        effort: const PlanningEffort(guesses: 9, moves: 12),
        weights: catalog.manifest.bot ?? const PlanningWeights(),
      );

  final CardCatalog catalog;
  final GameEngine _engine;
  final SoloBot _rules;
  final PlanningBot _bot;

  /// The most ideas for one decision.
  static const mostIdeas = 3;

  /// Guesses of the hidden cards with which the ideas are compared.
  static const _guesses = 18;

  /// A difference that is smaller says nothing.
  static const _least = 0.04;

  /// A win in this turn that is less likely is not worth a word.
  static const _leastToWin = 0.5;

  (ReplayRecord, GameState)? _last;

  /// How many actions [adviseIn] has played so far.
  @visibleForTesting
  int replayed = 0;

  /// [advise] after all actions of [record]. If it goes on from the one before,
  /// only the new actions are played.
  CoachAdvice? adviseIn(ReplayRecord record, PlayerSeat seat) {
    final state = _stateAfter(record);
    _last = (record, state);
    return advise(state, seat);
  }

  GameState _stateAfter(ReplayRecord record) {
    final (state, done) = switch (_last) {
      (final last, final state) when _goesOnFrom(last, record) => (
        state,
        last.actions.length,
      ),
      _ => (
        _engine
            .createMatch(
              matchId: record.matchId,
              p1Deck: record.p1Deck,
              p2Deck: record.p2Deck,
              seed: record.seed,
              terms: record.terms,
            )
            .valueOrNull,
        0,
      ),
    };
    var now = state;
    for (final ReplayActionEntry(:actor, :action) in record.actions.skip(
      done,
    )) {
      replayed++;
      now = now == null
          ? null
          : _engine.applyAction(now, actor, action).valueOrNull;
    }
    return now ?? (throw StateError('The match cannot be played again.'));
  }

  static bool _goesOnFrom(ReplayRecord last, ReplayRecord record) =>
      last.matchId == record.matchId &&
      last.seed == record.seed &&
      last.terms == record.terms &&
      _isSameDeck(last.p1Deck, record.p1Deck) &&
      _isSameDeck(last.p2Deck, record.p2Deck) &&
      last.actions.length <= record.actions.length &&
      last.actions.indexed.every(
        (entry) =>
            entry.$2.actor == record.actions[entry.$1].actor &&
            _isSame(entry.$2.action, record.actions[entry.$1].action),
      );

  /// Another thread gets a copy of the record with each question.
  static bool _isSameDeck(DeckList a, DeckList b) =>
      identical(a, b) || a.toJson().toString() == b.toJson().toString();

  static bool _isSame(GameAction a, GameAction b) =>
      identical(a, b) || a.toJson().toString() == b.toJson().toString();

  /// What the player at [seat] could do in [state], or `null` if they have
  /// nothing to choose. The same state always gives the same advice.
  ///
  /// The bot knows both decks, but not where their cards are. Against a person,
  /// [guessesDeck] keeps the deck of the opponent from it, too: the player does
  /// not know it, and must not learn of it from the advice.
  CoachAdvice? advise(
    GameState state,
    PlayerSeat seat, {
    bool guessesDeck = false,
  }) => _advise(
    guessesDeck ? withGuessedDeck(state, seat, catalog) : state,
    seat,
  );

  CoachAdvice? _advise(GameState state, PlayerSeat seat) {
    final legal = [
      for (final action in _engine.legalActions(state, seat))
        if (action is! ConcedeAction) action,
    ];
    if (legal.length < 2) {
      return null;
    }
    final planned = _bot.decide(state, seat);
    final moves = _usefulOf(planned.moves, legal, state, seat);
    final winNow = _bot.winNowOf(state, seat) ?? 0;
    final canWin = winNow >= _leastToWin;
    // How to win with the attacks of this turn is worked out more exactly than
    // the bot plays it.
    final finish = canWin ? _rules.chooseLethal(state, seat, legal) : null;
    if (finish != null) {
      moves
        ..removeWhere((move) => _isSame(move, finish))
        ..insert(0, finish);
    }
    final compared = moves.take(mostIdeas).toList();
    final canCompare = state.pendingPrompt is! ChooseTurnOrderPrompt;
    final results = canCompare
        ? _bot.tryOut(state, seat, compared).take(_guesses).toList()
        : const <List<double>>[];
    double chance(int i) => math.max(
      results.fold<double>(0, (sum, result) => sum + result[i]) /
          results.length,
      i == 0 && finish != null ? winNow : 0,
    );
    final order = [for (var i = 0; i < compared.length; i++) i];
    if (canCompare && finish == null) {
      // What the bot likes best stays first, unless another one is clearly
      // better.
      for (final i in order.skip(1).toList()) {
        if (_isBetter(results, i, order.first)) {
          order
            ..remove(i)
            ..insert(0, i);
        }
      }
    }
    // Numbers with more digits would look more certain than they are.
    double round(double value) => (value * 100).round() / 100;
    return CoachAdvice(
      ideas: [
        for (final i in order)
          CoachIdea(
            action: compared[i],
            move: moveInWords(catalog, state, compared[i], seenBy: seat),
            chance: canCompare ? round(chance(i)) : null,
          ),
      ],
      isClear:
          canCompare &&
          order.length > 1 &&
          order.skip(1).every((i) => _isBetter(results, order.first, i)),
      winNow: finish != null ? round(winNow) : null,
    );
  }

  /// Those of [liked] that do something. A free bot also likes an attack that is
  /// too weak to hit, a Counter that does not stop one, and Energy for nothing.
  List<GameAction> _usefulOf(
    List<GameAction> liked,
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
  ) {
    List<GameAction> useful;
    if (state.pendingPrompt == null && state.battle != null) {
      // Whether one Counter is enough depends on all the others in the hand.
      final allowed = _rules.withoutWaste(legal, state, seat);
      useful = [
        for (final move in liked)
          if (allowed.any((action) => _isSame(action, move))) move,
      ];
      if (useful.isEmpty) useful = allowed;
    } else {
      useful = [
        for (final move in _rules.withoutVoid(liked, state, seat))
          if (move is! AttachEnergyAction ||
              _rules.withoutWaste([move], state, seat).isNotEmpty)
            move,
      ];
    }
    return [...useful.isEmpty ? liked : useful];
  }

  /// Whether move [a] is better than move [b] by more than chance.
  static bool _isBetter(List<List<double>> results, int a, int b) {
    final leads = [for (final result in results) result[a] - result[b]];
    final mean =
        leads.fold<double>(0, (sum, lead) => sum + lead) / leads.length;
    final spread = leads.fold<double>(
      0,
      (sum, lead) => sum + (lead - mean) * (lead - mean),
    );
    final error = math.sqrt(spread / (leads.length - 1) / leads.length);
    return mean >= _least && mean > 2 * error;
  }
}

/// [state] with other cards of the opponent in all places that [seat] can't see.
/// They come from decks that go with what everybody sees of them.
GameState withGuessedDeck(
  GameState state,
  PlayerSeat seat,
  CardCatalog catalog,
) {
  final board = state.boardOf(seat.opponent);
  final shown = cardsShownIn(state.pendingPrompt);
  bool isHidden(CardInstance card) =>
      !card.faceUp && !shown.contains(card.instanceId);
  final hidden = [
    ...board.hand,
    ...board.deck,
    ...board.life,
  ].where(isHidden).length;
  final seen = [
    ...board.characters,
    ?board.stage,
    ...board.trash,
    ...board.life.where((card) => card.faceUp),
  ].map((card) => card.cardId).toList();
  final leader = catalog.require(board.leader.cardId);
  // Nothing hidden may have a part in this, or the advice could tell of it.
  var rng = SeededRng(
    state.matchId.codeUnits.fold(
      7,
      (seed, unit) => (seed * 31 + unit) & 0x7fffffff,
    ),
  );
  final guess = <String>[];
  for (final cards in _decksFor(leader, seen, catalog)) {
    if (guess.length >= hidden) break;
    final rest = [...cards];
    seen.forEach(rest.remove);
    final (mixed, next) = rng.shuffle(rest);
    rng = next;
    guess.addAll(mixed);
  }
  if (guess.isEmpty) guess.addAll(seen);
  // Without a card to go by, there is nothing that the player does not know.
  if (guess.isEmpty) guess.add(leader.id);
  var i = 0;
  List<CardInstance> filled(List<CardInstance> place) => [
    for (final card in place)
      if (isHidden(card))
        CardInstance(
          instanceId: card.instanceId,
          cardId: guess[i++ % guess.length],
        )
      else
        card,
  ];
  return state
      .withBoard(
        seat.opponent,
        board.copyWith(
          hand: filled(board.hand),
          deck: filled(board.deck),
          life: filled(board.life),
        ),
      )
      .copyWith(rngState: rng.state, log: const []);
}

/// The cards of decks that someone with [leader] and the [seen] cards could
/// have, the most likely first: the ready decks with that Leader, then those that
/// share the most cards, each with only what [leader] allows, and at the end
/// whatever else it allows.
Iterable<List<String>> _decksFor(
  CardDefinition leader,
  List<String> seen,
  CardCatalog catalog,
) sync* {
  bool isAllowed(CardDefinition? card) =>
      card != null &&
      card.type != .leader &&
      catalog.allowsColors(card, leader) &&
      leader.allowsInDeck(card);
  final played = seen.toSet();
  final decks =
      [
        for (final (i, deck) in catalog.readyDecks.values.indexed)
          (
            place: i,
            isSame: deck.leaderId == leader.id,
            shared: deck.mainDeck
                .where((entry) => played.contains(entry.cardId))
                .length,
            cards: [
              for (final DeckEntry(:cardId, :count) in deck.mainDeck)
                if (isAllowed(catalog[cardId]))
                  for (var n = 0; n < count; n++) cardId,
            ],
          ),
      ]..sort((a, b) {
        if (a.isSame != b.isSame) return a.isSame ? -1 : 1;
        final byCards = b.shared.compareTo(a.shared);
        return byCards != 0 ? byCards : a.place.compareTo(b.place);
      });
  for (final deck in decks) {
    if (deck.cards.isNotEmpty) yield deck.cards;
  }
  yield [
    for (final card in catalog.byId.values)
      if (isAllowed(card)) card.id,
  ]..sort();
}

/// Thinks on the thread that asks, which the app notices for a moment. For where
/// there is no other thread.
class LocalCoach implements Coach {
  /// Creates a [LocalCoach] for matches with the cards of [catalog].
  LocalCoach(CardCatalog catalog) : _coach = MatchCoach(catalog);

  final MatchCoach _coach;
  bool _isClosed = false;

  @override
  Future<CoachAdvice?> advise(ReplayRecord record, PlayerSeat seat) =>
      // Only a timer lets a browser draw first.
      Future(() {
        if (_isClosed) throw StateError('This coach is closed.');
        return _coach.adviseIn(record, seat);
      });

  @override
  void close() => _isClosed = true;
}
