import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'ability.dart';
import 'bot_network.dart';
import 'bot_style.dart';
import 'card_catalog.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'json_fields.dart';
import 'match_rules.dart';
import 'rng.dart';
import 'solo_bot.dart';

/// How long a [PlanningBot] thinks about one decision.
@immutable
class const PlanningEffort({
  /// Guesses of the hidden cards. Every move is tried with each of them.
  final int guesses = 3,

  /// Different moves that it compares.
  final int moves = 8,

  /// How much the table after the next player's turn counts, from 0 to 1. The
  /// rest is the table before that turn. Above 0, a decision takes two to three
  /// times as long.
  final double answer = 0,
}) {
  this
    : assert(guesses > 0 && moves > 0, 'It needs something to compare.'),
      assert(answer >= 0 && answer <= 1, 'It is a share.');
}

/// What a [PlanningBot] thinks that things on the table are worth, in steps on
/// the scale of [chanceOf].
@immutable
class const PlanningWeights({
  /// One for each of [PositionFeature.values], for the player whose turn it is.
  final List<double> now = _now,

  /// The same for the other player.
  final List<double> next = _next,

  /// Other numbers for the players of some Leaders, by card ID. A deck that
  /// gets its Energy back each turn, for example, has less need to save it.
  final Map<String, PlanningWeights> leaders = const {},

  /// What single cards are worth on top of that in hand and in play, by card
  /// ID.
  final Map<String, ({double hand, double play})> cards = const {},

  /// What judges the table and suggests moves in place of the numbers above, if
  /// it is there.
  final BotNetwork? network,

  /// What judges the table instead of [network], which then only suggests
  /// moves. Each can learn its own job that way.
  final BotNetwork? judge,

  /// Whether [network] may make every move that the game allows. Otherwise the
  /// rules of the simple bot leave out what looks bad, finish an opponent who
  /// can be beaten, and give the network a hint.
  final bool isFree = false,
}) {
  /// Reads what [toJson] wrote. A feature that is missing is worth nothing.
  factory PlanningWeights.fromJson(Map<String, Object?> json) {
    final fields = JsonFields(json, 'the bot');
    final features = fields.object('features');
    (double, double) pairOf(JsonFields from, String name) =>
        switch (from[name]) {
          [final num first, final num second] => (
            first.toDouble(),
            second.toDouble(),
          ),
          null => (0, 0),
          _ => from.refuse(name, 'must be two numbers.'),
        };
    final pairs = [
      for (final feature in PositionFeature.values)
        pairOf(features, feature.name),
    ];
    features.done();
    final leaders = fields.object('leaders');
    final cards = fields.object('cards');
    final network = fields['network'];
    final judge = fields['judge'];
    final isFree = fields.flag('isFree');
    if (isFree && network == null) {
      fields.refuse('isFree', 'needs a network.');
    }
    fields.done();
    return PlanningWeights(
      now: [for (final (now, _) in pairs) now],
      next: [for (final (_, next) in pairs) next],
      leaders: {
        for (final id in leaders.names)
          id: PlanningWeights.fromJson(
            JsonFields.asObject(leaders[id], 'the bot for $id'),
          ),
      },
      cards: {
        for (final id in cards.names)
          if (pairOf(cards, id) case (final hand, final play))
            id: (hand: hand, play: play),
      },
      network: network == null ? null : BotNetwork.fromJson(network),
      judge: judge == null ? null : BotNetwork.fromJson(judge),
      isFree: isFree,
    );
  }

  /// One that finds everything worth nothing, to start a training with.
  static final PlanningWeights blank = PlanningWeights(
    now: List.filled(PositionFeature.values.length, 0),
    next: List.filled(PositionFeature.values.length, 0),
  );

  /// Learned from 9,800 matches between 11 different decks.
  static const _now = <double>[
    .161,
    .449,
    .329,
    .191,
    .067,
    .053,
    -.006,
    .009,
    .04,
    .06,
    .008,
    .138,
    .138,
    .024,
    .016,
    -.035,
    .059,
    .418,
    .003,
    .039,
    .14,
    -.013,
    -.063,
    .066,
    .834,
    -.16,
    .029,
    .287,
    .011,
    -.625,
  ];
  static const _next = <double>[
    .386,
    .66,
    .457,
    .295,
    .176,
    .073,
    -.03,
    .016,
    .017,
    .047,
    .023,
    .137,
    .12,
    .022,
    .014,
    .1,
    .105,
    -.035,
    .011,
    -.009,
    .18,
    -.014,
    .114,
    .056,
    .089,
    -1.364,
    .022,
    .2,
    .004,
    -.698,
  ];

  /// Rounds all numbers, because more digits say nothing.
  Map<String, Object?> toJson() => _toJson(withNetworks: true);

  /// [toJson] as text. See [CardCatalog.jsonPieces].
  Iterable<String> get jsonPieces sync* {
    yield '{';
    for (final (name, network) in [('network', network), ('judge', judge)]) {
      if (network == null) continue;
      yield '"$name":';
      yield* network.jsonPieces;
      yield ',';
    }
    yield jsonEncode(_toJson(withNetworks: false)).substring(1);
  }

  Map<String, Object?> _toJson({required bool withNetworks}) {
    double round(double value) => (value * 1000).round() / 1000;
    return {
      'features': {
        for (final PositionFeature(:index, :name) in PositionFeature.values)
          name: [round(now[index]), round(next[index])],
      },
      if (leaders.isNotEmpty)
        'leaders': {
          for (final MapEntry(:key, :value) in leaders.entries)
            key: value.toJson(),
        },
      if (cards.isNotEmpty)
        'cards': {
          for (final MapEntry(:key, :value) in cards.entries)
            key: [round(value.hand), round(value.play)],
        },
      if (withNetworks) ...{
        'network': ?network?.toJson(),
        'judge': ?judge?.toJson(),
      },
      if (isFree) 'isFree': true,
    };
  }

  /// How likely [seat] wins from [state], from 0 to 1.
  double chanceOf(GameState state, PlayerSeat seat, CardCatalog catalog) =>
      1 /
      (1 +
          math.exp(
            _worthOf(state, seat.opponent, catalog) -
                _worthOf(state, seat, catalog),
          ));

  double _worthOf(GameState state, PlayerSeat seat, CardCatalog catalog) {
    final own = leaders[state.boardOf(seat).leader.cardId] ?? this;
    final values = state.activePlayer == seat ? own.now : own.next;
    final features = PositionFeature.of(state, seat, catalog);
    var sum = 0.0;
    for (var i = 0; i < features.length; i++) {
      sum += features[i] * values[i];
    }
    if (cards.isNotEmpty) {
      final board = state.boardOf(seat);
      for (final card in board.hand) {
        sum += cards[card.cardId]?.hand ?? 0;
      }
      for (final card in board.characters) {
        sum += cards[card.cardId]?.play ?? 0;
      }
    }
    return sum;
  }
}

/// What a [PlanningBot] looks at to tell who is ahead.
enum PositionFeature {
  /// The first to the fifth Life card.
  life1,
  life2,
  life3,
  life4,
  life5,

  /// Cards in hand, how many of them are more than six, and what they add as
  /// Counters, in thousands.
  hand,
  handAboveSix,
  counter,

  /// Cards in hand that can be paid for soon, and what the dearest one costs.
  playable,
  playableCost,

  /// Characters in play, and those with at least 5000 power or a cost of 8.
  characters,
  strongCharacters,
  dearCharacters,
  cost,
  power,
  blockers,
  keywords,

  /// Characters that the opponent can attack.
  rested,
  leaderPower,
  energy,
  stage,

  /// Characters in the trash, up to ten.
  trash,

  /// Characters that can hit the opponent's Leader, and the Counters of 1000
  /// that it takes to stop them all.
  attackers,
  hits,

  /// [attackers] divided by the Life that the opponent has left.
  pressure,

  /// The attackers of the opponent, divided by what is there to stop them.
  danger,

  /// Things that are worth more together.
  lifeTimesHand,
  lifeTimesEnergy,
  powerTimesEnergy,

  /// Cards that are missing from a deck of five.
  deckOut;

  /// How much of each [seat] has.
  static List<double> of(
    GameState state,
    PlayerSeat seat,
    CardCatalog catalog,
  ) {
    final result = Float64List(values.length);
    void add(PositionFeature feature, num amount) =>
        result[feature.index] += amount;
    final board = state.boardOf(seat);
    final opponent = state.boardOf(seat.opponent);
    final life = board.life.length;
    final energy = board.totalEnergy - board.energyDeck;
    for (var i = 0; i < life; i++) {
      result[math.min(i, 4)]++;
    }
    add(.hand, board.hand.length);
    add(.handAboveSix, math.max(0, board.hand.length - 6));
    var counter = 0;
    var dearest = 0;
    for (final card in board.hand) {
      counter += state.counterOf(card, catalog);
      final cost = catalog.of(card).cost ?? 0;
      // Two more Energy cards come before the next turn.
      if (cost <= energy + 2) {
        add(.playable, 1);
        dearest = math.max(dearest, cost);
      }
    }
    add(.counter, counter / 1000);
    add(.playableCost, dearest);
    final ownLeader = state.effectivePower(seat, board.leader, catalog);
    final theirLeader = state.effectivePower(
      seat.opponent,
      opponent.leader,
      catalog,
    );
    add(.leaderPower, ownLeader / 1000);
    var attackers = 0;
    var total = 0;
    for (final card in board.characters) {
      final power = state.effectivePower(seat, card, catalog);
      final cost = catalog.of(card).cost ?? 0;
      add(.characters, 1);
      add(.cost, cost);
      add(.power, power / 1000);
      total += math.min(power, 12000);
      if (power >= 5000) {
        add(.strongCharacters, 1);
      }
      if (cost >= 8) {
        add(.dearCharacters, 1);
      }
      if (state.hasKeyword(card, .blocker, catalog)) {
        add(.blockers, 1);
      }
      for (final keyword in _strong) {
        if (state.hasKeyword(card, keyword, catalog)) {
          add(.keywords, 1);
        }
      }
      if (card.rested) {
        add(.rested, 1);
      }
      if (power >= theirLeader &&
          !state.hasKeyword(card, .cannotAttack, catalog)) {
        attackers++;
        add(.hits, math.min(5, (power - theirLeader) ~/ 1000 + 1));
      }
    }
    add(.attackers, attackers);
    add(.pressure, attackers / (1 + opponent.life.length));
    var threats = 1;
    for (final card in opponent.characters) {
      if (state.effectivePower(seat.opponent, card, catalog) >= ownLeader) {
        threats++;
      }
    }
    add(.danger, threats / (1 + life + counter / 2000));
    add(.energy, energy);
    add(.lifeTimesHand, life * board.hand.length);
    add(.lifeTimesEnergy, life * energy / 10);
    add(.powerTimesEnergy, total * energy / 10000);
    if (board.stage != null) {
      add(.stage, 1);
    }
    var trashed = 0;
    for (final card in board.trash) {
      if (catalog.of(card).type == .character) {
        trashed++;
      }
    }
    add(.trash, math.min(trashed, 10));
    add(.deckOut, math.max(0, 5 - board.deck.length));
    return result;
  }

  static const _strong = <CardKeyword>[
    .doubleAttack,
    .banish,
    .evasive,
    .steadfast,
  ];
}

/// A network that is ready to look at a table.
typedef _Sense = ({NetworkInput input, NetworkRun run});

/// A bot that plays every move that it thinks about to the end of the turn, or
/// of the next one as well ([PlanningEffort.answer]), several times, and takes
/// the one that ends best.
///
/// It looks at nothing that a player at the table would not see: the cards in
/// the opponent's hand, in the decks, and in Life are guessed anew each time.
/// It does know which cards the opponent's deck is made of.
class PlanningBot {
  PlanningBot(
    this.catalog, {
    this.effort = const PlanningEffort(),
    this.weights = const PlanningWeights(),
    this.style = .balanced,
  }) : _engine = GameEngine(catalog, writesLog: false),
       _policy = SoloBot(catalog) {
    if (!_needsCards) {
      _sense = _senseOf(weights.network, catalog, isFixed: false);
      _judge = _senseOf(weights.judge, catalog, isFixed: false);
    }
  }

  /// [isFixed] is for a copy that only this bot has. A trainer goes on to change
  /// its own one.
  static _Sense? _senseOf(
    BotNetwork? network,
    CardCatalog catalog, {
    required bool isFixed,
  }) => network == null
      ? null
      : (
          input: NetworkInput(network, catalog),
          run: NetworkRun(network, isFixed: isFixed),
        );

  final CardCatalog catalog;
  final PlanningEffort effort;
  final PlanningWeights weights;

  /// What decides between moves that are about as good.
  final BotStyle style;
  final GameEngine _engine;
  final SoloBot _policy;
  _Sense? _sense;
  _Sense? _judge;

  late final bool _needsCards =
      (weights.network?.needsCards ?? false) ||
      (weights.judge?.needsCards ?? false);
  Set<String> _cards = const {};

  /// Gets the networks ready for the cards of the match, if they need that. The
  /// cards stay the same for the whole match.
  void _meet(GameState state) {
    if (!_needsCards) {
      return;
    }
    final cards = {
      for (final board in [state.p1, state.p2]) ...[
        board.leader.cardId,
        ?board.stage?.cardId,
        for (final card in [
          ...board.characters,
          ...board.hand,
          ...board.life,
          ...board.deck,
          ...board.trash,
        ])
          card.cardId,
      ],
      ...switch (state.pendingPrompt) {
        SelectFromRevealedPrompt(:final revealedCards) => [
          for (final card in revealedCards) card.cardId,
        ],
        ArrangeCardsPrompt(:final cards) => [
          for (final card in cards) card.cardId,
        ],
        LifeTriggerPrompt(:final lifeCard) => [lifeCard.cardId],
        _ => const <String>[],
      },
    };
    // Not for a part of them either: a bot that is kept between matches has to
    // play like a new one.
    if (_cards.length == cards.length && _cards.containsAll(cards)) {
      return;
    }
    _cards = cards;
    _sense = _senseOf(
      weights.network?.forCards(catalog, cards),
      catalog,
      isFixed: true,
    );
    _judge = _senseOf(
      weights.judge?.forCards(catalog, cards),
      catalog,
      isFixed: true,
    );
  }

  bool get _isFree => weights.isFree && weights.network != null;

  /// The moves that a free network chooses from: those of [legal] but to
  /// concede, and to use an ability again in this turn that costs nothing. A bot
  /// that likes such an ability would use it without end. Who may choose several
  /// targets also gets all the ways to do that, of which [legal] has only a few.
  static List<GameAction> freeMoves(
    List<GameAction> legal,
    GameState state,
    CardCatalog catalog,
  ) => [
    for (final action in legal)
      if (switch (action) {
        ConcedeAction() => false,
        ActivateAbilityAction(:final sourceInstanceId, :final abilityId) =>
          !state
              .findInPlay(sourceInstanceId)!
              .$2
              .usedOncePerTurnAbilityIds
              .contains(abilityId),
        SelectTargetsAction(:final targetInstanceIds) =>
          targetInstanceIds.length < 2,
        _ => true,
      })
        action,
    if (state.pendingPrompt case final SelectTargetsPrompt prompt
        when prompt.maxTargets > 1 && legal.isNotEmpty)
      ..._severalTargets(state, prompt, catalog),
  ];

  /// More ways to choose than this are only there for a part of them.
  static const _mostChoices = 1000;

  /// How many sets of cards to look at for them, also those that do not fit.
  static const _mostSets = 20000;

  /// Every choice of two or more cards that answers [prompt], from the smallest
  /// on. Copies of a card out of play are the same.
  static List<GameAction> _severalTargets(
    GameState state,
    SelectTargetsPrompt prompt,
    CardCatalog catalog,
  ) {
    final copies = _outOfPlay(state, prompt.player);
    final groups = <String, List<String>>{};
    for (final id in prompt.candidateInstanceIds) {
      (groups[copies[id] ?? id] ??= []).add(id);
    }
    final cards = groups.values.toList();
    final target = switch (prompt.pendingEffect) {
      // This is about who makes room.
      PlayCardEffect(chosenId: _?) => null,
      TargetedEffect(:final target) => target,
      _ => null,
    };
    bool fits(List<String> ids) =>
        target == null || state.fitTogether(target, ids, catalog);
    // One more card can bring a total down again only if its power is below 0.
    final staysTooMuch = target?.maxTotalPower == null;

    final found = <GameAction>[];
    var sets = 0;
    bool isTooMuch() => found.length >= _mostChoices || sets >= _mostSets;
    void walk(int group, int left, List<String> chosen) {
      if (left == 0) {
        if (fits(chosen)) {
          found.add(SelectTargetsAction(targetInstanceIds: chosen));
        }
        return;
      }
      for (var i = group; i < cards.length; i++) {
        for (var n = 1; n <= math.min(left, cards[i].length); n++) {
          final more = [...chosen, ...cards[i].take(n)];
          sets++;
          if (isTooMuch() || staysTooMuch && !fits(more)) {
            break;
          }
          walk(i + 1, left - n, more);
        }
      }
    }

    final least = math.max(2, prompt.minTargets);
    final most = math.min(
      prompt.maxTargets,
      prompt.candidateInstanceIds.length,
    );
    for (var size = least; size <= most; size++) {
      walk(0, size, const []);
    }
    if (!isTooMuch()) {
      return found;
    }
    // The first ones would always leave out the same cards.
    var rng = SeededRng(state.rngState ^ state.sequence);
    final some = <String, GameAction>{};
    for (var i = 0; i < _mostChoices; i++) {
      final (mixed, next) = rng.shuffle(prompt.candidateInstanceIds);
      rng = next;
      final size = least + i % (most - least + 1);
      final chosen = <String>[];
      for (final id in mixed) {
        if (chosen.length < size && fits([...chosen, id])) {
          chosen.add(id);
        }
      }
      if (chosen.length >= least) {
        final names = [for (final id in chosen) copies[id] ?? id]..sort();
        some[names.join(' ')] ??= SelectTargetsAction(
          targetInstanceIds: chosen,
        );
      }
    }
    return some.values.toList();
  }

  /// The card ID of each instance of which a copy is just as good.
  static Map<String, String> _outOfPlay(GameState state, PlayerSeat seat) {
    final board = state.boardOf(seat);
    return {
      for (final card in [
        ...board.hand,
        ...board.trash,
        ...switch (state.pendingPrompt) {
          SelectFromRevealedPrompt(:final revealedCards) => revealedCards,
          _ => const <CardInstance>[],
        },
      ])
        card.instanceId: card.cardId,
    };
  }

  /// Selects a legal action for [seat] in [state]. The same state always gives
  /// the same action.
  GameAction chooseAction(GameState state, PlayerSeat seat) =>
      decide(state, seat).action;

  /// [chooseAction], with what the bot thinks of the other moves.
  PlannedMove decide(GameState state, PlayerSeat seat) {
    _meet(state);
    final all = _engine.legalActions(state, seat);
    // Where a Character lies changes nothing.
    if (asksForSpot(state.pendingPrompt)) {
      return PlannedMove([all.last], const [0], why: .onlyMove);
    }
    final legal = _isFree
        ? freeMoves(all, state, catalog)
        : _policy.withoutWaste(all, state, seat);
    if (legal.length == 1) {
      return PlannedMove([legal.first], const [0], why: .onlyMove);
    }
    final usual = _isFree ? null : _policy.chooseFrom(legal, state, seat);
    if (state.pendingPrompt is ChooseTurnOrderPrompt) {
      return PlannedMove(
        [usual ?? _likelyMoves(state, seat, legal, null).$1.first],
        const [0],
      );
    }
    if (!_isFree && state.pendingPrompt == null && state.battle == null) {
      if (_policy.chooseLethal(state, seat, legal) case final move?) {
        final chance = _policy.lethalPlanOf(state, seat)?.chance;
        return PlannedMove([move], const [0], chances: [?chance], why: .lethal);
      }
    }
    final distinct = distinctMoves(state, seat, legal, usual ?? legal.first);
    final (moves, hunches) = _sense == null
        ? (_movesToTry(state, seat, distinct), null)
        : _likelyMoves(state, seat, distinct, usual);
    if (moves.length == 1) {
      return PlannedMove(moves, const [0], why: .onlyMove);
    }
    var rng = SeededRng(
      state.rngState ^ (state.sequence * 7919) ^ (seat == .p1 ? 1 : 2),
    );
    // Warm up, because near seeds start alike.
    for (var i = 0; i < 4; i++) {
      rng = rng.nextUint32().$2;
    }
    final sums = List<double>.filled(moves.length, 0);
    final tries = List<int>.filled(moves.length, 0);
    var left = [for (var i = 0; i < moves.length; i++) i];
    // How good a move is after its tries. A hunch settles what they leave open.
    double worth(int i) =>
        sums[i] / tries[i] * _trust * math.min(effort.guesses, _mostGuesses) +
        (hunches == null ? 0 : hunches[i]);
    int byWorth(int a, int b) {
      final order = worth(b).compareTo(worth(a));
      return order != 0 ? order : a.compareTo(b);
    }

    for (var guess = 0; guess < effort.guesses; guess++) {
      final (world, next) = _guess(state, seat, rng);
      rng = next;
      for (final i in left) {
        final result = _engine.applyAction(world, seat, moves[i]).valueOrNull;
        tries[i]++;
        sums[i] += result == null
            ? 0
            : _playOut(
                result,
                seat,
                turn: state.turnNumber,
                mover: state.activePlayer,
              );
      }
      // The worse half is out after a third of the guesses.
      if (guess + 1 == (effort.guesses / 3).ceil() &&
          guess + 1 < effort.guesses &&
          left.length > 3) {
        left = (left..sort(byWorth)).sublist(0, (left.length + 1) ~/ 2);
      }
    }
    left.sort(byWorth);
    final top = worth(left.first);
    // On the scale that the styles and [_quieter] know. What the tries put
    // behind the best move does not count as better than it.
    double known(int i) =>
        sums[i] / tries[i] * _oldTrust + (hunches == null ? 0 : hunches[i]);
    double liking(int i) => math.min(known(i), known(left.first));
    // A quieter move must not cost a chance to win that the old scale hides
    // behind a hunch.
    double quiet(int i) =>
        sums[i] / tries[i] <
            sums[left.first] / tries[left.first] - _doubt / _oldTrust
        ? double.negativeInfinity
        : liking(i);
    // A free network may see a reason to waste a card or an attack, but a style
    // has none.
    final sensible = !_isFree || style == .balanced
        ? legal
        : state.battle != null
        ? _policy.withoutWaste(legal, state, seat)
        : _policy.withoutVoid(legal, state, seat);
    final favorite =
        left[style.choose([
          for (final i in left)
            (
              worth: liking(i),
              chance: sums[i] / tries[i],
              liked: sensible.contains(moves[i])
                  ? style.likes(state, seat, moves[i], catalog)
                  : null,
            ),
        ], hasHunches: hunches != null)];
    // A style knows better than to be quiet.
    final isStyled = favorite != left.first;
    final instead = isStyled
        ? favorite
        : _isFree
        ? null
        : _quieter(state, seat, moves, left, quiet);
    if (instead != null) {
      left
        ..remove(instead)
        ..insert(0, instead);
    }
    final out = [
      for (var i = 0; i < moves.length; i++)
        if (!left.contains(i)) i,
    ]..sort(byWorth);
    // What is out had fewer tries, so it never counts as better than the rest.
    final least = worth(left.last);
    return PlannedMove(
      [for (final i in left) moves[i], for (final i in out) moves[i]],
      [
        for (final i in left)
          if (i == instead) top else worth(i),
        for (final i in out) math.min(worth(i), least),
      ],
      chances: [
        for (final i in [...left, ...out]) sums[i] / tries[i],
      ],
      why: isStyled
          ? .style
          : instead == null
          ? .compared
          : .quieter,
      ownScore: instead == null ? null : worth(instead),
    );
  }

  /// How each of [moves] turns out for [seat] in [state], from 0 to 1, once for
  /// each guess of the hidden cards.
  ///
  /// Each guess is the same for all [moves], so two of them can be compared
  /// guess by guess. They are not those of [decide], because the move that it
  /// likes best was lucky there.
  ///
  /// The rest of the turn is played quickly, which can miss a win that a move
  /// left open. [isCareful] compares the moves of [seat] there, too, which
  /// takes many times as long.
  Iterable<List<double>> tryOut(
    GameState state,
    PlayerSeat seat,
    List<GameAction> moves, {
    bool isCareful = false,
  }) sync* {
    _meet(state);
    var rng = SeededRng(
      state.rngState ^ (state.sequence * 104729) ^ (seat == .p1 ? 5 : 6),
    );
    // Near seeds start alike.
    for (var i = 0; i < 4; i++) {
      rng = rng.nextUint32().$2;
    }
    while (true) {
      final (world, next) = _guess(state, seat, rng);
      rng = next;
      yield [
        for (final move in moves)
          switch (_engine.applyAction(world, seat, move).valueOrNull) {
            final result? => _playOut(
              result,
              seat,
              turn: state.turnNumber,
              mover: state.activePlayer,
              thinker: isCareful ? seat : null,
            ),
            null => 0,
          },
      ];
    }
  }

  /// How likely [seat] wins with the attacks of this turn, or `null` if it is
  /// not free to attack or has too little for it.
  double? winNowOf(GameState state, PlayerSeat seat) =>
      state.activePlayer == seat &&
          state.pendingPrompt == null &&
          state.battle == null &&
          !state.isGameOver
      ? _policy.lethalPlanOf(state, seat)?.chance
      : null;

  /// A move of [left], the best first, that is about as good as the best but
  /// tells the opponent less, or `null`. It attacks before it plays what does
  /// not help, and keeps the Energy for other attacks open until their turn.
  int? _quieter(
    GameState state,
    PlayerSeat seat,
    List<GameAction> moves,
    List<int> left,
    double Function(int move) worth,
  ) {
    final best = moves[left.first];
    final ready = _policy.preparedAttacker(state, seat);
    final target = switch (best) {
      AttachEnergyAction(:final targetInstanceId)
          when targetInstanceId != ready =>
        targetInstanceId,
      PlayCardAction() when _policy.canPlayAfterAttacks(state, best) => null,
      _ => '',
    };
    if (target == '') {
      return null;
    }
    for (final i in left.skip(1)) {
      if (worth(i) < worth(left.first) - _doubt) {
        continue;
      }
      final isQuieter = switch (moves[i]) {
        DeclareAttackAction(:final attackerInstanceId) =>
          ready == null
              ? attackerInstanceId != target
              : attackerInstanceId == ready,
        AttachEnergyAction(:final targetInstanceId) =>
          target == null || targetInstanceId == ready,
        _ => false,
      };
      if (isQuieter) {
        return i;
      }
    }
    return null;
  }

  /// Moves that differ by less than this are about as good.
  static const _doubt = 0.5;

  /// How much a better chance to win counts against a hunch of the network,
  /// for each guess of the hidden cards: more guesses tell more.
  ///
  /// Found in matches of the same network against itself. With 3 guesses, 75
  /// and 250 in all won 55.9% and 54.8% against 25. With 1 guess, 75 was even
  /// with 25, and 250 lost.
  static const _trust = 50.0;

  /// The most guesses that [_trust] counts, because nobody measured more.
  static const _mostGuesses = 6;

  /// What [_trust] was for any number of guesses when the styles and
  /// [_quieter] found out how much worse a move may be.
  static const _oldTrust = 25.0;

  /// The moves of [distinct] that look best to the network, and how good.
  (List<GameAction>, List<double>) _likelyMoves(
    GameState state,
    PlayerSeat seat,
    List<GameAction> distinct,
    GameAction? usual,
  ) {
    final scores = _scoresOf(state, seat, distinct, usual);
    final order = [for (var i = 0; i < distinct.length; i++) i]
      ..sort((a, b) {
        final byScore = scores[b].compareTo(scores[a]);
        return byScore != 0 ? byScore : a.compareTo(b);
      });
    final best = order.take(effort.moves);
    return (
      [for (final i in best) distinct[i]],
      [for (final i in best) scores[i]],
    );
  }

  List<double> _scoresOf(
    GameState state,
    PlayerSeat seat,
    List<GameAction> moves,
    GameAction? usual,
  ) {
    final (:input, :run) = _sense!;
    input
      ..readState(state, seat, seesAll: false)
      ..readMoves(state, seat, moves, usual);
    run.readState(input);
    return run.scoresOf(input);
  }

  /// What the bot does while it plays a turn through in its head.
  GameAction _quickMove(GameState state, PlayerSeat seat) {
    final all = _engine.legalActions(state, seat);
    if (all.length == 1) {
      return all.first;
    }
    final legal = _isFree
        ? freeMoves(all, state, catalog)
        : _policy.withoutVoid(all, state, seat);
    final usual = _isFree ? null : _policy.chooseFrom(legal, state, seat);
    if (_sense == null || legal.length == 1) {
      return usual ?? legal.first;
    }
    final scores = _scoresOf(state, seat, legal, usual);
    var best = 0;
    for (var i = 1; i < scores.length; i++) {
      if (scores[i] > scores[best]) {
        best = i;
      }
    }
    return legal[best];
  }

  /// [legal] without a second move that does the same with a copy of a card.
  /// The first is [usual].
  static List<GameAction> distinctMoves(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
    GameAction usual,
  ) {
    final cards = _outOfPlay(state, seat);
    String nameOf(GameAction action) => switch (action) {
      PlayCardAction(:final handInstanceId, :final trashCharacterInstanceId) =>
        'play ${cards[handInstanceId]} $trashCharacterInstanceId',
      PlayCounterCardAction(:final handInstanceId) =>
        'counter ${cards[handInstanceId]}',
      SelectTargetsAction(:final targetInstanceIds) =>
        'targets ${([for (final id in targetInstanceIds) cards[id] ?? id]..sort()).join(' ')}',
      SelectRevealedCardAction(:final chosenInstanceId) =>
        'take ${cards[chosenInstanceId] ?? chosenInstanceId}',
      SelectRevealedCardsAction(:final chosenInstanceIds) =>
        'take all ${([for (final id in chosenInstanceIds) cards[id] ?? id]..sort()).join(' ')}',
      _ => action.toJson().toString(),
    };
    final seen = {nameOf(usual)};
    return [
      usual,
      for (final action in legal)
        if (action is! ConcedeAction && seen.add(nameOf(action))) action,
    ];
  }

  /// The moves worth a thought, the usual one first.
  List<GameAction> _movesToTry(
    GameState state,
    PlayerSeat seat,
    List<GameAction> distinct,
  ) {
    final board = state.boardOf(seat);
    final costs = {
      for (final card in board.hand)
        card.instanceId: catalog.of(card).cost ?? 0,
    };
    final others = <(GameAction, int)>[];
    for (final action in distinct.skip(1)) {
      final rank = switch (action) {
        DeclareAttackAction(
          :final attackerInstanceId,
          :final targetInstanceId,
        ) =>
          _rankAttack(state, seat, attackerInstanceId, targetInstanceId),
        AttachEnergyAction(:final targetInstanceId) =>
          state.turnNumber < catalog.rules.firstAttackTurn ||
                  !state.canAttack(
                    state.findInPlay(targetInstanceId)!.$2,
                    catalog,
                  )
              ? null
              : 20,
        PlayCardAction(:final handInstanceId) =>
          30 +
              costs[handInstanceId]! -
              (board.characters.length >= catalog.rules.maxCharacters ? 25 : 0),
        ActivateAbilityAction() => 35,
        EndMainPhaseAction() => 25,
        DeclareBlockerAction() || PassCounterStepAction() => 40,
        _ => 10,
      };
      if (rank != null) {
        others.add((action, rank));
      }
    }
    // Sorting is not stable, so the position decides between equal ones.
    final order = [for (var i = 0; i < others.length; i++) i]
      ..sort((a, b) {
        final byRank = others[b].$2.compareTo(others[a].$2);
        return byRank != 0 ? byRank : a.compareTo(b);
      });
    return [
      distinct.first,
      for (final i in order.take(effort.moves - 1)) others[i].$1,
    ];
  }

  int? _rankAttack(
    GameState state,
    PlayerSeat seat,
    String attackerId,
    String targetId,
  ) {
    final (_, attacker) = state.findInPlay(attackerId)!;
    final (_, target) = state.findInPlay(targetId)!;
    final lead =
        state.effectivePower(seat, attacker, catalog) -
        state.effectivePower(seat.opponent, target, catalog);
    return lead < (catalog.rules.tieHits ? 0 : 1)
        ? null
        : catalog.of(target).type == .leader
        ? 32
        : 31;
  }

  /// The first guess of what [seat] can't see in [state].
  @visibleForTesting
  GameState guessFor(GameState state, PlayerSeat seat, int seed) =>
      _guess(state, seat, SeededRng(seed)).$1;

  /// [state] with other cards in all places that [seat] can't see. What the
  /// opponent has shown stays in their hand.
  (GameState, SeededRng) _guess(
    GameState state,
    PlayerSeat seat,
    SeededRng rng,
  ) {
    // What a choice shows is known.
    final known = cardsShownIn(state.pendingPrompt);
    var random = rng;
    PlayerBoardState mix(PlayerBoardState board, {required bool hideHand}) {
      bool isHidden(CardInstance card) =>
          !card.faceUp && !known.contains(card.instanceId);
      final places = [if (hideHand) board.hand, board.deck, board.life];
      final shown = hideHand ? hiddenShown(board, known) : const <String>[];
      // Sorted first, so that where the cards are has no part in it.
      final others = [
        for (final place in places)
          for (final card in place)
            if (isHidden(card)) card.cardId,
      ]..sort();
      shown.forEach(others.remove);
      final (mixed, next) = random.shuffle(others);
      random = next;
      // The hand comes first.
      final ids = [...shown, ...mixed];
      var i = 0;
      List<CardInstance> filled(List<CardInstance> place) => [
        for (final card in place)
          if (isHidden(card))
            CardInstance(instanceId: card.instanceId, cardId: ids[i++])
          else
            card,
      ];
      final hand = hideHand ? filled(board.hand) : board.hand;
      return board.copyWith(
        hand: hand,
        deck: filled(board.deck),
        life: filled(board.life),
      );
    }

    final p1 = mix(state.p1, hideHand: seat != .p1);
    final p2 = mix(state.p2, hideHand: seat != .p2);
    final (seed, next) = random.nextUint32();
    return (
      state.copyWith(
        p1: p1,
        p2: p2,
        // It thinks as in the matches that it learned from.
        choosers: const {},
        rngState: seed,
        log: const [],
      ),
      next,
    );
  }

  /// How well [start] turns out for [seat], from 0 to 1, when both players go
  /// on with the simple bot until [turn] is over.
  ///
  /// [mover] is the player whose turn it was before the move, which can have
  /// ended that turn. [thinker] compares their moves in the rest of the turn.
  double _playOut(
    GameState start,
    PlayerSeat seat, {
    required int turn,
    required PlayerSeat mover,
    PlayerSeat? thinker,
  }) {
    final state = _playTurn(start, turn: turn, mover: mover, thinker: thinker);
    final value = _valueOf(state, seat);
    if (effort.answer == 0 || state.isGameOver) {
      return value;
    }
    final answered = _playTurn(
      state,
      turn: state.turnNumber,
      mover: state.activePlayer,
    );
    return value + effort.answer * (_valueOf(answered, seat) - value);
  }

  /// Compares the moves after the one that [tryOut] is about. It guesses the
  /// hidden cards again, so it does not know those of the guess it plays in.
  late final PlanningBot _thinker = PlanningBot(
    catalog,
    effort: const PlanningEffort(moves: 6),
    weights: weights,
  );

  /// The rest of the turn [turn] of [mover].
  GameState _playTurn(
    GameState start, {
    required int turn,
    required PlayerSeat mover,
    PlayerSeat? thinker,
  }) {
    var state = start;
    for (
      var i = 0;
      i < 200 &&
          !state.isGameOver &&
          (state.turnNumber <= turn ||
              // An extra turn belongs to the plan.
              state.turnNumber == turn + 1 && state.activePlayer == mover);
      i++
    ) {
      final actor =
          state.pendingPrompt?.player ??
          state.battle?.defenderSeat ??
          state.activePlayer;
      final move = actor == thinker
          ? _thinker.chooseAction(state, actor)
          : _quickMove(state, actor);
      final next = _engine.applyAction(state, actor, move).valueOrNull;
      if (next == null) {
        break;
      }
      state = next;
    }
    return state;
  }

  double _valueOf(GameState state, PlayerSeat seat) {
    if (state.isGameOver) {
      return state.winner == seat ? 1 : 0;
    }
    if (_judge ?? _sense case (:final input, :final run)) {
      input.readState(state, state.activePlayer, seesAll: true);
      run.readState(input);
      final lead = run.leadOf(input);
      return 1 / (1 + math.exp(state.activePlayer == seat ? -lead : lead));
    }
    return weights.chanceOf(state, seat, catalog);
  }
}

/// What made a bot choose its move.
enum MoveReason {
  /// It follows rules and compares nothing.
  rules,

  /// There was no other move worth a thought.
  onlyMove,

  /// Its attacks are likely enough to win in this turn.
  lethal,

  /// It played several moves through, and this one ended best.
  compared,

  /// Like [compared], but it took one that is about as good as the best and
  /// tells the opponent less.
  quieter,

  /// Like [compared], but its [BotStyle] prefers another one that is nearly as
  /// good as the best.
  style,
}

/// What a [PlanningBot] found out about one decision.
class const PlannedMove(
  /// The moves that it compared, the best first.
  final List<GameAction> moves,

  /// How good each of [moves] is: what the network thinks of it, where a move
  /// that is 1 ahead of another is about three times as likely to be the best,
  /// and its chance to win, which counts more with every guess of the hidden
  /// cards.
  final List<double> scores, {

  /// How likely each of [moves] wins, from 0 to 1, as far as the bot tried them.
  /// For [MoveReason.lethal], how likely the attacks of this turn win.
  final List<double> chances = const [],
  final MoveReason why = .rules,

  /// For [MoveReason.quieter] and [MoveReason.style], what the first move itself
  /// scored. In [scores] it has the score of the best one, so that a training
  /// prefers it.
  final double? ownScore,
}) {
  GameAction get action => moves.first;
}

/// The IDs of the cards that [board] has shown in its hand, without those that a
/// choice shows at the moment, whose instances are [inPrompt].
List<String> hiddenShown(PlayerBoardState board, Set<String> inPrompt) {
  final shown = [...board.shownInHand];
  if (shown.isNotEmpty && inPrompt.isNotEmpty) {
    for (final card in board.hand) {
      if (inPrompt.contains(card.instanceId)) shown.remove(card.cardId);
    }
  }
  return shown;
}

/// The instances of the cards that [prompt] shows to the player who chooses.
Set<String> cardsShownIn(PendingPrompt? prompt) => switch (prompt) {
  SelectFromRevealedPrompt(:final revealedCards) => {
    for (final card in revealedCards) card.instanceId,
  },
  ArrangeCardsPrompt(:final cards) => {
    for (final card in cards) card.instanceId,
  },
  _ => const {},
};
