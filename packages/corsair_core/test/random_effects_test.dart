import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:test/test.dart';

/// Matches between made-up cards whose abilities are put together at random.
///
/// Effects that work alone can break a match together, and nobody writes a test
/// for each pair. After every action the match has to add up, and everybody has
/// to get it from a server ([sendingProblem]). An ability that a player starts
/// must not cost more Energy, Life, or cards in hand than there are. When you
/// give an effect or a cost a new option, add it here.
///
/// `EFFECT_ROUNDS=2000 dart test test/random_effects_test.dart` looks further
/// than CI does. `EFFECT_SEED=123` plays that round again, or with
/// `EFFECT_ROUNDS` begins there.
void main() {
  final environment = Platform.environment;
  final start = environment['EFFECT_SEED'];
  final rounds = int.parse(
    environment['EFFECT_ROUNDS'] ?? (start == null ? '150' : '1'),
  );

  test('no two effects break a match', timeout: .none, () {
    final failures = <String>[];
    final used = <String>{};
    final first = int.parse(start ?? '0');
    for (var seed = first; seed < first + rounds; seed++) {
      if (_play(seed, used) case final failure?) {
        failures.add(failure);
      }
    }
    expect(
      failures,
      isEmpty,
      reason:
          '${failures.length} of $rounds rounds:\n${failures.take(5).join('\n\n')}',
    );
    if (start == null) {
      // Otherwise this test could get weaker and nobody would know.
      expect(
        _everyKind.difference(used),
        isEmpty,
        reason: 'never in an ability that happened',
      );
    }
  });
}

/// What the match with [seed] did wrong, or `null`. Adds the kinds of costs and
/// effects of cards that somebody played to [used].
String? _play(int seed, Set<String> used) {
  final make = _Maker(Random(seed));
  final pack = CardPackManifest(
    packId: 'random',
    name: 'Random',
    version: '1',
    cards: [
      for (var i = 0; i < 2; i++) make.card('L$i', 'leader'),
      for (var i = 0; i < 12; i++) make.card('C$i', 'character'),
      for (var i = 0; i < 4; i++) make.card('E$i', 'event'),
      make.card('S0', 'stage'),
    ],
  );
  final catalog = CardCatalog.fromManifest(pack);
  final engine = GameEngine(catalog);
  final random = Random(seed + 1);
  DeckList deck(String leader) => DeckList(
    name: leader,
    leaderId: leader,
    mainDeck: [
      for (final card in pack.cards)
        if (card.type != .leader)
          DeckEntry(cardId: card.id, count: card.type == .stage ? 2 : 3),
    ],
  );
  var state = engine
      .createMatch(
        matchId: 'random',
        p1Deck: deck('L0'),
        p2Deck: deck('L1'),
        seed: seed + 1,
        terms: MatchTerms(
          freeDecks: true,
          // Also players who choose each target themselves.
          choosers: {
            for (final seat in PlayerSeat.values)
              if (random.nextBool()) seat,
          },
          choosersPlace: true,
          placesAtOnce: random.nextInt(4) > 0,
          choosersOrder: true,
        ),
      )
      .valueOrNull!;
  final recorder = MatchRecorder(catalog, state);
  // One of them also tests what the bot makes of such cards.
  final bot = SoloBot(catalog, difficulty: .tactical);
  final done = <String>[];

  String failed(String what) => [
    'EFFECT_SEED=$seed, action ${done.length}: $what',
    ...done.reversed.take(3).toList().reversed,
    ...state.log.reversed
        .take(6)
        .toList()
        .reversed
        .map((e) => '  ${e.fullMessage}'),
    for (final card in pack.cards)
      if (state.log.reversed
          .take(12)
          .any((e) => e.fullMessage.contains('(${card.id})')))
        '  ${card.id}: ${jsonEncode([for (final a in card.abilities) a.toJson()])}',
  ].join('\n');

  while (!state.isGameOver && done.length < 250) {
    final seat =
        state.pendingPrompt?.player ??
        state.battle?.defenderSeat ??
        state.activePlayer;
    final legal = engine.legalActions(state, seat);
    if (legal.isEmpty) {
      return failed('${seat.name} can do nothing');
    }
    final before = state;
    try {
      // Ending each phase at once would show little.
      final action = seat == .p2 && random.nextInt(3) > 0
          ? bot.chooseFrom(legal, state, seat)
          : _severalAtOnce(catalog, state, random) ??
                legal[random.nextInt(legal.length)];
      done.add('  ${seat.name} ${jsonEncode(action.toJson())}');
      if (_cannotAfford(catalog, state, seat, action) case final reason?) {
        return failed('an ability can be used without its cost: $reason');
      }
      switch (engine.applyAction(state, seat, action)) {
        case EngineOk(:final value):
          state = value;
        case EngineErr(:final error):
          return failed('a legal action was refused: ${error.message}');
      }
      if (sendingProblem(state, catalog) case final problem?) {
        return failed(problem);
      }
      if (_goesOnTooEarly(state)) {
        return failed('a Character waits for its spot, and the effect goes on');
      }
      if (_staleNote(catalog, state) case final card?) {
        return failed('what the match remembers about $card is out of date');
      }
      if (_wronglyShown(before, state) case final problem?) {
        return failed(problem);
      }
      // Whatever goes wrong is what this looks for.
      // ignore: avoid_catches_without_on_clauses
    } catch (error, stack) {
      return failed('$error\n${'$stack'.split('\n').take(8).join('\n')}');
    }
    recorder.acted(state, 0);
    if (recorder.problems.firstOrNull case final problem?) {
      return failed('${problem.kind.name}: ${problem.text}');
    }
    for (final entry in state.log.skip(before.log.length)) {
      for (final card in pack.cards) {
        for (final ability in card.abilities) {
          if (entry.abilityId == ability.id &&
              entry.fullMessage.contains('(${card.id}) happened')) {
            _kindsIn(ability.toJson(), used);
          }
        }
      }
    }
  }
  return null;
}

/// Whether a player is asked for anything else before the spot of a Character
/// that has been played. To make room for the next one comes first.
bool _goesOnTooEarly(GameState state) =>
    state.placesAtOnce &&
    !state.isGameOver &&
    state.unplaced.isNotEmpty &&
    switch (state.pendingPrompt) {
      SelectTargetsPrompt(pendingEffect: PlayCardEffect(chosenId: _?)) => false,
      final prompt => !asksForSpot(prompt),
    };

/// What is wrong about the cards that everybody knows of in a hand after one
/// action, or `null`.
String? _wronglyShown(GameState before, GameState state) {
  for (final seat in PlayerSeat.values) {
    final board = state.boardOf(seat);
    final had = {for (final c in before.boardOf(seat).hand) c.instanceId};
    final hand = [for (final card in board.hand) card.cardId];
    if (!board.shownInHand.every(hand.remove)) {
      return 'nobody has shown ${board.shownInHand} in ${seat.name}, because '
          'they are not all in the hand';
    }
    final hidden = [
      ...board.deck,
      ...board.life.where((card) => !card.faceUp),
    ].any((card) => had.contains(card.instanceId));
    final isNew = board.hand.where((c) => !had.contains(c.instanceId)).length;
    final showed = state.log
        .skip(before.log.length)
        .any((entry) => entry.revealedCardIds.isNotEmpty);
    if (hidden && !showed && board.shownInHand.length > isNew) {
      return 'a card left the hand of ${seat.name} that nobody saw, and they '
          'still know ${board.shownInHand}';
    }
  }
  return null;
}

/// The first card about which [state] remembers something else than a copy that
/// has to work it out anew, or `null`. States pass on what they remember.
String? _staleNote(CardCatalog catalog, GameState state) {
  final fresh = state.copyWith(turnNumber: state.turnNumber);
  for (final seat in PlayerSeat.values) {
    final board = state.boardOf(seat);
    for (final card in [board.leader, ...board.characters, ...board.hand]) {
      (int, int, int, String) valuesIn(GameState state) => (
        state.effectivePower(seat, card, catalog),
        state.effectiveCost(card, catalog),
        state.counterOf(card, catalog),
        [for (final k in state.grantedKeywords(card, catalog)) k.name].join(),
      );
      if (valuesIn(state) != valuesIn(fresh)) {
        return card.cardId;
      }
    }
  }
  return null;
}

/// Now and then, more than one card of a search, as only a person takes them.
GameAction? _severalAtOnce(
  CardCatalog catalog,
  GameState state,
  Random random,
) {
  final prompt = state.pendingPrompt;
  if (prompt is! SelectFromRevealedPrompt ||
      prompt.picksLeft < 2 ||
      random.nextBool()) {
    return null;
  }
  final taken = <String>[];
  for (final id in [...prompt.eligibleInstanceIds]..shuffle(random)) {
    if (taken.length < prompt.picksLeft &&
        prompt.fitTogether([...taken, id], catalog)) {
      taken.add(id);
    }
  }
  return SelectRevealedCardsAction(chosenInstanceIds: taken);
}

/// Why [seat] cannot pay for the ability of [action], counted in another way
/// than the engine does: all costs together, from what is there before any.
String? _cannotAfford(
  CardCatalog catalog,
  GameState state,
  PlayerSeat seat,
  GameAction action,
) {
  if (action is! ActivateAbilityAction) {
    return null;
  }
  final (_, card) = state.findInPlay(action.sourceInstanceId)!;
  final ability = catalog
      .require(card.cardId)
      .abilities
      .firstWhere((a) => a.id == action.abilityId);
  final board = state.boardOf(seat);
  var (active, energy, hand, life) = (0, 0, 0, 0);
  for (final cost in ability.costs) {
    switch (cost) {
      case RestEnergyCost(:final amount) ||
          ReturnEnergyCost(:final amount, activeOnly: true):
        active += amount;
      case ReturnEnergyCost(:final amount, detaches: true)
          when [
                board.leader,
                ...board.characters,
              ].fold(0, (sum, c) => sum + c.attachedEnergy) <
              amount:
        return 'less than $amount Energy on cards';
      case ReturnEnergyCost(:final amount):
        energy += amount;
      case TrashFromHandCost(:final count):
        hand += count;
      case RestSelfCost() when card.rested:
        return 'it is rested already';
      case TakeLifeCost() || TrashLifeCost() || TurnLifeCost():
        life++;
      default:
        break;
    }
  }
  return board.activeEnergy < active
      ? '$active active Energy, not ${board.activeEnergy}'
      : board.totalEnergy - board.energyDeck < energy
      ? '$energy Energy in all'
      : board.hand.length < hand
      ? '$hand cards in hand'
      : board.life.length < life
      ? '$life Life'
      : null;
}

/// Adds the kinds of costs and effects in [json], also those in branches that
/// were not taken.
void _kindsIn(Object? json, Set<String> kinds, {bool isCost = false}) {
  switch (json) {
    case Map():
      if (json['kind'] case final String kind) {
        kinds.add(isCost ? 'cost $kind' : kind);
      }
      for (final MapEntry(:key, :value) in json.entries) {
        _kindsIn(value, kinds, isCost: isCost || key == 'costs');
      }
    case List():
      for (final value in json) {
        _kindsIn(value, kinds, isCost: isCost);
      }
  }
}

final _everyKind = {
  for (final kind in _costKinds) 'cost $kind',
  ..._stepKinds,
  ..._nestedKinds,
};
const _costKinds = {
  'restEnergy', 'restSelf', 'trashFromHand', 'returnEnergy', 'moveCards', //
  'restCards', 'koCards', 'revealFromHand', 'modifyPower', 'trashSelf',
  'takeLife', 'trashLife', 'turnLife', 'attachEnergy', 'detachEnergy',
};
const _stepKinds = {
  'draw', 'setPower', 'setCost', 'modifyPower', 'setBasePower', 'forbidPlay', //
  'forbidBlock', 'forbidEffect', 'dealDamage', 'swapBasePower', 'extraTurn',
  'winMatch',
  'modifyCost', 'koTarget', 'bounceToHand', 'bottomDeck', 'restTarget',
  'restEnergyCards', 'setActive', 'addEnergy', 'attachRestedEnergy',
  'attachEnergy', 'searchTopDeck', 'searchDeck', 'arrangeTopDeck',
  'arrangeTopLife', 'arrangeLife', 'revealFromHand', 'returnEnergy',
  'trashTopLife', 'trashLifeDownTo', 'discardDownTo', 'recoverLife', 'koAll',
  'grantKeyword', 'returnFromTrash', 'playFromTrash', 'drawThenTrash',
  'trashFaceUpLife',
  'moveCards',
  'turnLife',
  'playCard',
  'setEnergyActive',
  'redirectAttack',
  'activateEvent',
  'useLifeTrigger',
};
const _nestedKinds = {
  'conditional', 'mayDo', 'chooseOne', 'withTarget', 'atEndOfTurn', //
  'atEndOfBattle',
  'atOpponentsMain',
  'opponentDoes',
  'revealTopDeck',
  'revealTopLife',
  'guessTopDeck',
  'revealHand',
};

/// Makes cards up. What the loader refuses is made up again, so a card has only
/// what a pack can have.
class _Maker {
  _Maker(this._random);

  final Random _random;

  T _one<T>(List<T> of) => of[_random.nextInt(of.length)];
  bool _maybe([double share = .5]) => _random.nextDouble() < share;
  int _from(int low, int high) => low + _random.nextInt(high - low + 1);

  CardDefinition card(String id, String type) {
    final abilities = <Map<String, Object?>>[];
    final base = <String, Object?>{
      'id': id,
      'name': id,
      'type': type,
      'colors': [
        _one(['red', 'blue']),
      ],
      'traits': [_one(_traits)],
      if (type == 'leader') 'life': _from(2, 5) else 'cost': _from(0, 5),
      if (type == 'leader' || type == 'character') 'power': _from(1, 9) * 1000,
      if (type == 'character' && _maybe()) 'counter': 1000,
      if (type == 'character')
        'keywords': [
          for (final keyword in ['rush', 'blocker', 'doubleAttack', 'banish'])
            if (_maybe(.15)) keyword,
        ],
    };
    CardDefinition? card;
    final wanted = type == 'event' ? 1 : _from(1, 2);
    for (var tries = 0; abilities.length < wanted && tries < 500; tries++) {
      try {
        card = CardDefinition.fromJson({
          ...base,
          'abilities': [...abilities, _ability('a${abilities.length}', type)],
        });
        abilities.add(card.abilities.last.toJson());
        // How the loader refuses a card.
        // ignore: avoid_catching_errors
      } on ArgumentError {
        continue;
      }
    }
    return card ?? CardDefinition.fromJson(base);
  }

  static const _traits = ['Sailor', 'Diver'];

  Map<String, Object?> _ability(String id, String type) {
    final trigger = switch (type) {
      'event' => _one(['onPlay', 'onPlay', 'counter', 'lifeTrigger']),
      // Not all of the others come up often enough by themselves.
      _ when _maybe(.4) => 'activateMain',
      _ when type == 'character' && _maybe(.4) => 'onPlay',
      _ => _one(AbilityTrigger.values).name,
    };
    if (trigger == 'continuous') {
      return {
        'id': id,
        'trigger': trigger,
        'effects': [
          _one([
            {
              'kind': 'modifyPower',
              'target': _inPlay(),
              'delta': _one([1000, -2000]),
            },
            {'kind': 'setBasePower', 'target': _inPlay(), 'power': 7000},
            {
              'kind': 'setBasePower',
              'target': _inPlay(),
              'sameBaseAs': _filter('leader', _side()),
            },
            {
              'kind': 'modifyCost',
              'target': _inPlay(),
              'delta': _one([1, -2]),
            },
            {'kind': 'grantKeyword', 'target': _inPlay(), ..._keyword()},
          ]),
        ],
        if (_maybe()) 'conditions': [if (_maybe()) _condition() else _strong()],
      };
    }
    return {
      'id': id,
      'trigger': trigger,
      'effects': [for (var i = _from(1, 3); i > 0; i--) _step()],
      if (_maybe(.6)) 'costs': _costs(),
      if (_maybe(.2)) 'conditions': [_condition()],
      if (_maybe(.3)) 'optional': true,
      if (trigger != 'activateMain' ? _maybe(.3) : _maybe(.9))
        'oncePerTurn': true,
      if (_maybe(.2)) 'by': _one(AbilityCause.values).name,
      if (_maybe()) 'watch': _inPlay(),
      if (_maybe(.1)) ...{
        'orTrigger': _maybe() ? trigger : _one(AbilityTrigger.values).name,
        'orWatch': _inPlay(),
        if (_maybe()) 'orBy': _one(AbilityCause.values).name,
      },
      if (_maybe(.1)) 'to': 'hand',
    };
  }

  String _owner() => _one(['self', 'self', 'opponent', 'any']);
  String _side() => _one(['self', 'opponent']);
  String _until() => _one([
    for (final duration in ModifierDuration.values)
      if (duration != .continuous) duration.name,
  ]);
  Map<String, Object?> _keyword() {
    final keyword = _one(CardKeyword.values);
    return {
      'keyword': keyword.name,
      if (keyword == .moreAttributes)
        'attribute': _one(CardAttribute.values).name,
      if (keyword.isCounted) 'count': _from(1, 2),
      if (keyword == .cheaperNextPlay) 'against': _filter('hand', 'self'),
      if (keyword == .givenAbility)
        'ability': {
          'id': 'given',
          'trigger': 'insteadOfKo',
          'watch': _filter('character'),
          if (_maybe()) 'by': 'battle',
          if (_maybe()) 'optional': true,
          'costs': _costs(),
          'effects': <Object?>[],
        },
      // Only a Leader can have most of them, and only a card in hand one.
      if (keyword.isOfLeader && _maybe(.8))
        'target': _filter('leader', _side())
      else if (keyword == .notPlayedByEffects)
        'target': {'owner': 'self', 'zone': 'hand', 'onlySelf': true},
    };
  }

  /// How many cards, from "up to one" to "all".
  Map<String, Object?> _many() => switch (_random.nextInt(4)) {
    0 => {'maxTargets': 1, 'minTargets': 1},
    1 => {'maxTargets': 2},
    2 => {'allTargets': true},
    _ => {'maxTargets': 1},
  };

  Map<String, Object?> _filter(String zone, [String? owner]) => {
    'owner': owner ?? _owner(),
    'zone': zone,
    if (_maybe(.2)) 'maxCost': _from(1, 5),
    if (_maybe(.1)) 'requiredTrait': _one(_traits),
    if (_maybe(.1)) 'excludeSelf': true,
    if (_maybe(.05)) 'costIsAttachedEnergy': true,
    // Often without a cost that can tell which, and then refused.
    if (_maybe(.1)) _one(['paid', 'namedAsPaid']): true,
  };

  Map<String, Object?> _inPlay([String? owner]) => {
    ..._filter(
      _one(['character', 'character', 'leader', 'leaderOrCharacter', 'field']),
      owner,
    ),
    if (_maybe(.1)) 'onlySelf': true,
    if (_maybe(.1)) 'mustBeRested': true,
    if (_maybe(.1)) 'mustBeActive': true,
  };

  Map<String, Object?> _anywhere([String? owner]) => _maybe()
      ? _inPlay(owner)
      : _filter(_one(['hand', 'trash', 'life', 'deckTop']), owner);

  Map<String, Object?> _condition() => _one([
    {'kind': 'yourTurn'},
    {'kind': 'opponentTurn'},
    {'kind': 'playedThisTurn'},
    {'kind': 'handTrashedThisTurn'},
    {
      'kind': 'happenedThisTurn',
      'what': _one(TurnEvent.values).name,
      if (_maybe()) 'owner': _side(),
      if (_maybe(.3)) 'minBaseCost': 2,
    },
    {
      'kind': 'count',
      'of': _one(Countable.values).name,
      'owner': _owner(),
      'min': _from(0, 3),
    },
    {
      'kind': 'compareCount',
      'of': _one(Countable.values).name,
      'maxDifference': _from(-1, 1),
    },
    {'kind': 'matching', 'filter': _inPlay(), 'min': 1},
    {'kind': 'onlyMatching', 'filter': _inPlay()},
  ]);

  /// A continuous ability can change the power that another one asks for.
  Map<String, Object?> _strong() => {
    'kind': 'matching',
    'filter': {
      ..._inPlay(),
      _one(['minPower', 'maxPower', 'minBasePower']): _from(2, 8) * 1000,
    },
    'min': 1,
  };

  /// Often two that need the same thing, because together they can cost more
  /// than there is.
  List<Map<String, Object?>> _costs() => [
    if (_maybe(.3)) ...[
      _cost(_one(['restEnergy', 'returnEnergy', 'attachEnergy'])),
      _cost(_one(['restEnergy', 'returnEnergy', 'restCards', 'trashSelf'])),
    ] else
      for (var i = _from(1, 2); i > 0; i--) _cost(_one([..._costKinds])),
  ];

  Map<String, Object?> _cost(String kind) => switch (kind) {
    'restEnergy' => {
      'kind': 'restEnergy',
      'amount': _from(0, 2),
      if (_maybe(.2)) 'orMore': true,
    },
    'trashFromHand' => {
      'kind': 'trashFromHand',
      'count': _from(1, 2),
      if (_maybe(.2)) 'orMore': true,
    },
    'returnEnergy' => {
      'kind': 'returnEnergy',
      'amount': _from(1, 2),
      if (_maybe(.3)) _one(['choice', 'activeOnly', 'orMore']): true,
    },
    'detachEnergy' => {'kind': 'detachEnergy', 'amount': _from(1, 2)},
    'moveCards' => {
      'kind': 'moveCards',
      'target': _anywhere(_maybe(.8) ? 'self' : null),
      'count': _from(1, 2),
      'to': _one(CardDestination.values).name,
      if (_maybe(.2)) 'orMore': true,
      if (_maybe(.1)) 'faceUp': true,
    },
    'restCards' => {
      'kind': 'restCards',
      'target': {..._inPlay(_maybe(.8) ? 'self' : null), 'mustBeActive': true},
      'count': _from(1, 2),
      if (_maybe(.3)) 'orEnergy': true,
      if (_maybe(.2)) 'orMore': true,
    },
    'koCards' => {
      'kind': 'koCards',
      'target': _filter('character', 'self'),
      'count': 1,
    },
    'revealFromHand' => {
      'kind': 'revealFromHand',
      'filter': _filter('hand', 'self'),
      'count': _from(1, 2),
    },
    'modifyPower' => {
      'kind': 'modifyPower',
      'target': _inPlay('self'),
      'delta': -1000,
      'duration': _until(),
    },
    'takeLife' => {
      'kind': 'takeLife',
      if (_maybe(.3)) 'all': true else 'count': 1,
      if (_maybe(.3)) 'orBottom': true,
    },
    'trashLife' => {
      'kind': 'trashLife',
      if (_maybe(.3)) 'all': true else 'count': 1,
      if (_maybe(.3)) 'orBottom': true,
    },
    'turnLife' => {
      'kind': 'turnLife',
      'count': 1,
      'faceUp': _maybe(),
      if (_maybe(.3)) 'orBottom': true,
    },
    'attachEnergy' => {
      'kind': 'attachEnergy',
      'target': _inPlay(_side()),
      'count': _from(1, 2),
    },
    final alone => {'kind': alone},
  };

  /// Steps within another one. [chosen] is about the cards that it has chosen.
  List<Map<String, Object?>> _steps(int depth, {String? chosen}) => [
    for (var i = _from(1, 2); i > 0; i--)
      if (chosen != null && _maybe(.7))
        _one([
          {
            'kind': 'modifyPower',
            'target': _chosen(chosen),
            'delta': 2000,
            'duration': _until(),
          },
          {
            'kind': 'grantKeyword',
            'target': _chosen(chosen),
            ..._keyword(),
            'duration': _until(),
          },
          {
            'kind': 'moveCards',
            'target': _chosen(chosen),
            'to': _one(CardDestination.values).name,
          },
          {'kind': 'restTarget', 'target': _chosen(chosen)},
          {'kind': 'koTarget', 'target': _chosen(chosen)},
          {
            'kind': 'koTarget',
            'target': {..._chosen(chosen)..remove('chosen'), 'notChosen': true},
          },
          {
            'kind': 'playCard',
            'target': {
              ..._filter(_one(['hand', 'trash']), 'self'),
              'otherColorThanChosen': true,
            },
          },
        ])
      else
        _step(depth),
  ];

  static Map<String, Object?> _chosen(String zone) => {
    'owner': 'any',
    'zone': zone,
    'chosen': true,
  };

  Map<String, Object?> _step([int depth = 0]) => depth < 2 && _maybe(.3)
      ? _nested(depth + 1)
      : _plain(_one([..._stepKinds]));

  Map<String, Object?> _nested(int depth) {
    final kind = _one([..._nestedKinds]);
    return {
      'kind': kind,
      ...switch (kind) {
        'conditional' => {
          'conditions': [_condition()],
          'effects': _steps(depth),
          if (_maybe()) 'otherwise': _steps(depth),
        },
        'mayDo' => {
          'effects': _steps(depth),
          if (_maybe(.7)) 'ifDone': _steps(depth),
          if (_maybe(.2)) 'otherwise': _steps(depth),
          if (_maybe(.2)) 'chosenBy': 'opponent',
        },
        'chooseOne' => {
          'options': [
            for (final label in ['One', 'Two'])
              {'label': label, 'effects': _steps(depth)},
          ],
          if (_maybe(.3)) 'chosenBy': 'opponent',
        },
        'withTarget' => {
          'target': _filter('character'),
          ..._many(),
          'effects': _steps(depth, chosen: 'character'),
        },
        'atEndOfTurn' ||
        'atEndOfBattle' ||
        'atOpponentsMain' ||
        'opponentDoes' => {'effects': _steps(depth)},
        'revealTopDeck' => {
          'filter': _filter('deckTop', 'self'),
          'effects': _steps(depth),
          if (_maybe()) 'to': _one(CardDestination.values).name,
        },
        'revealTopLife' => {
          'filter': _filter('life', 'self'),
          'effects': _steps(depth, chosen: 'life'),
        },
        'guessTopDeck' => {'owner': _side(), 'effects': _steps(depth)},
        _ => {
          'owner': _side(),
          if (_maybe()) 'count': 1,
          'filter': _filter('hand'),
          'effects': _steps(depth),
        },
      },
    };
  }

  Map<String, Object?> _plain(String kind) {
    final upTo = {if (_maybe(.3)) 'upTo': true};
    final amount = _from(1, 3);
    return {
      'kind': kind,
      ...switch (kind) {
        'draw' => switch (_random.nextInt(4)) {
          0 => {'upToHand': 5},
          1 => {
            'count': 1,
            'per': {
              'of': _one(['paid', 'moved']),
            },
          },
          _ => {'count': amount, 'owner': _side(), ...upTo},
        },
        'setPower' => {
          'target': _inPlay(),
          'power': 0,
          'duration': _until(),
          ..._many(),
        },
        'setCost' => {
          'target': _filter('character'),
          'cost': 0,
          'duration': _until(),
          ..._many(),
        },
        'modifyPower' => {
          'target': _inPlay(),
          'delta': _one([3000, -3000]),
          'duration': _until(),
          ..._many(),
          if (_maybe(.3))
            'per': {
              'of': _one([
                ...['paid', 'moved', 'hand', 'trash', 'attachedToTarget'],
              ]),
            },
        },
        'modifyCost' => {
          'target': _filter('character'),
          'delta': _one([2, -2]),
          'duration': _until(),
          ..._many(),
        },
        'setBasePower' => {
          'target': _inPlay(),
          ..._one([
            {'power': 6000},
            for (final from in ['sameAs', 'sameBaseAs'])
              {
                from: {'owner': 'opponent', 'zone': 'leader'},
              },
          ]),
          'duration': _until(),
          ..._many(),
        },
        'swapBasePower' => {
          'targets': [_inPlay(), _inPlay()],
          'duration': _until(),
        },
        'forbidPlay' => {
          'filter': _filter('hand'),
          'duration': _until(),
          if (_maybe()) 'fromHand': true,
        },
        'forbidBlock' => {'filter': _filter('character'), 'duration': _until()},
        'forbidEffect' => {
          'what': _one(['draw', 'lifeToHand', 'setEnergyActive']),
          'duration': _until(),
        },
        'dealDamage' => {'owner': _side(), 'count': _from(1, 2)},
        'koTarget' || 'bounceToHand' || 'bottomDeck' => {
          'target': _filter('character'),
          'maxTargets': _from(1, 2),
        },
        'koAll' => {'target': _filter('character')},
        'restTarget' => {
          'target': _inPlay(),
          ..._many(),
          if (_maybe(.3)) 'orEnergy': true,
        },
        'setActive' => {'target': _inPlay('self'), ..._many()},
        'restEnergyCards' => {'count': amount, 'owner': _side(), ...upTo},
        'addEnergy' => {
          'count': amount,
          'owner': _side(),
          if (_maybe()) 'active': true,
          ...upTo,
        },
        'setEnergyActive' || 'recoverLife' => {'count': amount, ...upTo},
        'attachRestedEnergy' => {
          'target': _inPlay('self'),
          'count': _from(1, 2),
          'maxTargets': _from(1, 2),
          ...upTo,
        },
        'attachEnergy' => {
          ...{'target': _inPlay(_side()), 'count': _from(1, 2), ...upTo},
          if (_maybe())
            'from': _one(['activeEnergy', 'restedEnergy', 'attachedEnergy']),
        },
        'searchTopDeck' || 'searchDeck' => {
          if (kind == 'searchTopDeck') 'lookCount': _from(1, 5),
          'filter': {
            ..._filter('deckTop', 'self'),
            if (_maybe(.2)) 'differentNames': true,
          },
          'maxPicks': _from(1, 2),
          if (_maybe(.2)) ...{
            'orTrash': true,
            'to': 'play',
          } else if (_maybe())
            'to': _one(['play', 'trash', 'lifeTop']),
          if (_maybe(.3)) 'rest': _one(['deckTop', 'deckTopOrBottom', 'trash']),
          if (_maybe(.2)) 'reveal': true,
          if (_maybe(.2))
            'ifNone': [
              {'kind': 'draw', 'count': 1},
            ],
        },
        'arrangeTopDeck' => {
          'count': _from(1, 4),
          if (_maybe(.3)) 'atBottom': true,
        },
        'arrangeTopLife' => {'count': _from(1, 2), 'owner': _owner()},
        'arrangeLife' => _maybe() ? {'owner': _owner()} : {'firstToDeck': true},
        'revealFromHand' ||
        'useLifeTrigger' => {'target': _filter('hand', 'self')},
        'returnEnergy' => {
          if (_maybe(.3)) 'downTo': 'opponent' else 'amount': amount,
          'owner': _side(),
          if (_maybe(.3)) 'activeOnly': true,
        },
        'trashTopLife' => {'targetOwner': _side(), 'count': 1, ...upTo},
        'trashLifeDownTo' ||
        'discardDownTo' => {'count': _from(1, 3), 'owner': _side()},
        'grantKeyword' => {
          'target': _inPlay(),
          ..._keyword(),
          'duration': _until(),
          ..._many(),
          if (_maybe(.05)) ...{'keyword': 'staysRested', 'orEnergy': true},
        },
        'returnFromTrash' => {'target': _filter('trash', 'self')},
        'playFromTrash' => {'maxCost': _from(1, 5)},
        'drawThenTrash' => {
          'drawCount': _from(1, 2),
          'trashCount': _from(1, 2),
        },
        'moveCards' => {
          'target': _anywhere(),
          'to': _one(CardDestination.values).name,
          ..._many(),
          if (_maybe(.1)) 'faceUp': true,
          if (_maybe(.2)) 'chosenBy': _one(['opponent', 'chance']),
        },
        'turnLife' => {
          if (_maybe()) 'all': true else 'count': 1,
          'faceUp': _maybe(),
        },
        'playCard' => {
          'target': _filter(_one(['hand', 'trash']), 'self'),
          if (_maybe(.3)) 'rested': true,
        },
        'redirectAttack' => {'target': _filter('leaderOrCharacter', 'self')},
        'activateEvent' => {
          'target': _filter(_one(['hand', 'trash']), 'self'),
        },
        _ => const <String, Object?>{},
      },
    };
  }
}
