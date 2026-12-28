import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// What an effect does, as players would sort it. One [EffectStep] can be
/// several of these, and the steps that only hold others together are none.
enum EffectKind {
  raisePower,
  lowerPower,
  setPower,
  changeCost,
  changeCounter,
  knockOut,
  returnToHand,
  putInDeck,
  trashFromPlay,
  rest,
  setActive,
  play,
  draw,
  search,
  revealTop,
  arrange,
  revealHand,
  discard,
  takeFromTrash,
  trashFromDeck,
  gainLife,
  takeLife,
  trashLife,
  turnLife,
  dealDamage,
  addEnergy,
  readyEnergy,
  restEnergy,
  returnEnergy,
  attachEnergy,
  giveKeyword,
  restrict,
  silence,
  giveAbility,
  useEvent,
  useTrigger,
  repeatAbility,
  redirectAttack,
  chooseOne,
  deckRule,
  extraTurn,
  winMatch,
}

/// What a player pays for an ability.
enum CostKind {
  restEnergy,
  returnEnergy,
  attachEnergy,
  restSelf,
  trashSelf,
  discard,
  moveCards,
  restCards,
  knockOut,
  revealHand,
  lowerPower,
  life,
}

/// What an ability, or a part of it, asks for before it works.
enum ConditionKind {
  attachedEnergy,
  yourTurn,
  opponentTurn,
  leader,
  cardsInPlay,
  cardsInTrash,
  life,
  hand,
  energy,
  characters,
  trash,
  deck,
  restedCards,
  turnNumber,
  playedThisTurn,
  happenedThisTurn,
}

/// The `cards` that have `what` in common.
typedef Tally<K> = ({K what, List<CardDefinition> cards});

/// An effect that cards of a color have more often than others: `times` as
/// often as the average card.
typedef ColorStrength = ({
  EffectKind effect,
  double times,
  List<CardDefinition> cards,
});

/// Counts what cards do and what is printed on them. Every [Tally] has
/// cards, not effects, so a card that draws twice counts once.
class CardStatistics {
  /// Counts [cards]. Of several printings of a card, only the first counts.
  CardStatistics(Iterable<CardDefinition> cards)
    : cards = List.unmodifiable(
        {for (final card in cards.toList().reversed) card.baseCardId: card}
            .values
            .toList()
            .reversed,
      );

  /// The cards that count.
  final List<CardDefinition> cards;

  /// What their effects do, the most common first.
  late final List<Tally<EffectKind>> effects = _byCount(effectsOf);

  /// When their abilities work, the most common first.
  late final List<Tally<AbilityTrigger>> triggers = _byCount(triggersOf);

  /// What their abilities cost, the most common first.
  late final List<Tally<CostKind>> costs = _byCount(costsOf);

  /// What their abilities ask for, the most common first.
  late final List<Tally<ConditionKind>> conditions = _byCount(conditionsOf);

  /// The keywords that they have or give, the most common first.
  late final List<Tally<CardKeyword>> keywords = _byCount(keywordsOf);

  /// Their traits, the most common first.
  late final List<Tally<String>> traits = _byCount(
    (card) => {
      for (final trait in card.traits)
        if (trait.trim() case final trait when trait.isNotEmpty) trait,
    },
  );

  /// Their types, in the order of [CardType].
  late final List<Tally<CardType>> types = _byKey(
    (card) => [card.type],
    (type) => type.index,
  );

  /// Their colors, in the order of [CardColor]. A card can have two.
  late final List<Tally<CardColor>> colors = _byKey(
    (card) => card.colors,
    (color) => color.index,
  );

  /// Their attributes, in the order of [CardAttribute].
  late final List<Tally<CardAttribute>> attributes = _byKey(
    (card) => card.attributes,
    (attribute) => attribute.index,
  );

  /// What they cost to play, from the lowest.
  late final List<Tally<int>> playCosts = _byKey(
    (card) => [?card.cost],
    (cost) => cost,
  );

  /// The power of the Characters, from the lowest.
  late final List<Tally<int>> powers = _byKey(
    (card) => [if (card.type == .character) ?card.power],
    (power) => power,
  );

  /// The Counter of the Characters, from none.
  late final List<Tally<int>> counters = _byKey(
    (card) => [if (card.type == .character) card.counter],
    (counter) => counter,
  );

  /// Their sets, by name.
  late final List<Tally<String>> sets = _byKey(
    (card) => [card.setCode],
    (set) => set,
  );

  /// Those with a life trigger.
  late final List<CardDefinition> withLifeTrigger = _where(
    (card) => card.hasLifeTrigger,
  );

  /// Those without any effect or trigger.
  late final List<CardDefinition> withoutEffect = _where(
    (card) => !card.hasEffect && !card.hasLifeTrigger,
  );

  /// Those with something that works only once in a turn.
  late final List<CardDefinition> oncePerTurn = _where(
    (card) => _abilitiesOf(card).any((ability) => ability.oncePerTurn),
  );

  /// The cards made of the most parts, see [CardStatistics.partsOf].
  List<CardDefinition> longest(int count) {
    final parts = {for (final card in cards) card: partsOf(card)};
    return ([
          for (final card in cards)
            if (parts[card]! > 0) card,
        ]..sort((a, b) {
          final byParts = parts[b]!.compareTo(parts[a]!);
          return byParts != 0 ? byParts : a.id.compareTo(b.id);
        }))
        .take(count)
        .toList();
  }

  /// The effects of which each color has clearly more than others, the biggest
  /// difference first.
  ///
  /// An effect on fewer than `minCards` cards of the color can be chance.
  Map<CardColor, List<ColorStrength>> strengths({
    int minCards = 5,
    int count = 3,
  }) => {
    for (final (what: color, cards: ofColor) in colors)
      color: ([
        for (final (what: effect, cards: all) in effects)
          if ([
                for (final card in all)
                  if (card.colors.contains(color)) card,
              ]
              case final own when own.length >= minCards)
            if ((own.length / ofColor.length) / (all.length / cards.length)
                case final times when times >= 1.25)
              (effect: effect, times: times, cards: own),
      ]..sort((a, b) => b.times.compareTo(a.times))).take(count).toList(),
  };

  /// How many parts the effects of [card] are made of: what they do, what they
  /// cost, what they ask for, and the printed keywords.
  static int partsOf(CardDefinition card) {
    var parts = card.keywords.length;
    for (final ability in _abilitiesOf(card)) {
      parts +=
          ability.costs.length +
          _conditionsIn(ability).length +
          CardDefinition.allSteps(ability.effects)
              .where((step) => effectKindsOf(step).isNotEmpty)
              .length;
    }
    return parts;
  }

  /// What [card] does.
  static Set<EffectKind> effectsOf(CardDefinition card) => {
    for (final ability in _abilitiesOf(card))
      for (final step in CardDefinition.allSteps(ability.effects))
        ...effectKindsOf(step),
  };

  /// When the abilities of [card] work.
  static Set<AbilityTrigger> triggersOf(CardDefinition card) => {
    for (final ability in _abilitiesOf(card)) ...[
      ability.trigger,
      ?ability.orTrigger,
    ],
  };

  /// What the abilities of [card] cost.
  static Set<CostKind> costsOf(CardDefinition card) => {
    for (final ability in _abilitiesOf(card))
      for (final cost in ability.costs) costKindOf(cost),
  };

  /// What the abilities of [card] ask for.
  static Set<ConditionKind> conditionsOf(CardDefinition card) => {
    for (final ability in _abilitiesOf(card)) ..._conditionsIn(ability),
  };

  /// The keywords that [card] has or gives.
  static Set<CardKeyword> keywordsOf(CardDefinition card) => {
    ...card.keywords,
    for (final ability in _abilitiesOf(card))
      for (final step in CardDefinition.allSteps(ability.effects))
        if (step is GrantKeywordEffect) step.keyword,
  };

  /// The abilities of [card], and those that it gives to a player.
  static Iterable<CardAbility> _abilitiesOf(CardDefinition card) =>
      card.abilities.expand(_withGiven);

  static Iterable<CardAbility> _withGiven(CardAbility ability) => [
    ability,
    for (final step in CardDefinition.allSteps(ability.effects))
      if (step case GrantKeywordEffect(ability: final given?))
        ..._withGiven(given),
  ];

  static Iterable<ConditionKind> _conditionsIn(CardAbility ability) => [
    if (ability.energyRequired > 0) .attachedEnergy,
    for (final condition in ability.conditions) ..._kindsOf(condition),
    for (final step in CardDefinition.allSteps(ability.effects))
      if (step is ConditionalEffect)
        for (final condition in step.conditions) ..._kindsOf(condition),
  ];

  static Iterable<ConditionKind> _kindsOf(AbilityCondition condition) =>
      switch (condition) {
        AnyOfCondition(:final conditions) => conditions.expand(_kindsOf),
        LifeAtMostCondition() => const [.life],
        HandAtMostCondition() => const [.hand],
        ControlsTraitCondition() => const [.cardsInPlay],
        OpponentCharactersAtLeastCondition() => const [.characters],
        YourTurnCondition() => const [.yourTurn],
        OpponentTurnCondition() => const [.opponentTurn],
        PlayedThisTurnCondition() => const [.playedThisTurn],
        HandTrashedThisTurnCondition() ||
        HappenedThisTurnCondition() => const [.happenedThisTurn],
        TurnCondition() => const [.turnNumber],
        CountCondition(:final of) ||
        CompareCountCondition(:final of) => _countKinds(of),
        MatchingCardsCondition(:final filter) ||
        OnlyMatchingCondition(:final filter) => [
          switch (filter.zone) {
            .leader => .leader,
            .trash => .cardsInTrash,
            _ => .cardsInPlay,
          },
        ],
      };

  static List<ConditionKind> _countKinds(Countable of) => switch (of) {
    .life || .faceUpLife => const [.life],
    .hand => const [.hand],
    .lifeAndHand => const [.life, .hand],
    .deck => const [.deck],
    .trash => const [.trash],
    .characters || .characterCost => const [.characters],
    .restedCards => const [.restedCards],
    .energy || .activeEnergy || .restedEnergy => const [.energy],
    .attachedEnergy => const [.attachedEnergy],
  };

  List<CardDefinition> _where(bool Function(CardDefinition card) test) =>
      List.unmodifiable(cards.where(test));

  Map<K, List<CardDefinition>> _group<K>(
    Iterable<K> Function(CardDefinition card) keysOf,
  ) {
    final groups = <K, List<CardDefinition>>{};
    for (final card in cards) {
      for (final key in keysOf(card)) {
        (groups[key] ??= []).add(card);
      }
    }
    return groups;
  }

  List<Tally<K>> _byCount<K>(
    Iterable<K> Function(CardDefinition card) keysOf,
  ) =>
      [
        for (final MapEntry(:key, :value) in _group(keysOf).entries)
          (what: key, cards: value),
      ]..sort((a, b) {
        final byCount = b.cards.length.compareTo(a.cards.length);
        return byCount != 0 ? byCount : '${a.what}'.compareTo('${b.what}');
      });

  List<Tally<K>> _byKey<K>(
    Iterable<K> Function(CardDefinition card) keysOf,
    Comparable<Object> Function(K key) order,
  ) => [
    for (final MapEntry(:key, :value) in _group(keysOf).entries)
      (what: key, cards: value),
  ]..sort((a, b) => order(a.what).compareTo(order(b.what)));
}

/// What [step] itself does, without the steps within it.
@visibleForTesting
Set<EffectKind> effectKindsOf(EffectStep step) => switch (step) {
  ModifyPowerEffect(value: _?) ||
  SetBasePowerEffect() ||
  SwapBasePowerEffect() => const {.setPower},
  ModifyPowerEffect(:final delta) => {
    if (delta < 0) .lowerPower else .raisePower,
  },
  ModifyCostEffect() => const {.changeCost},
  ModifyCounterEffect() => const {.changeCounter},
  KoTargetEffect() || KoAllEffect() => const {.knockOut},
  BounceToHandEffect() => const {.returnToHand},
  BottomDeckEffect() => const {.putInDeck},
  ReturnFromTrashEffect() => const {.takeFromTrash},
  MoveCardsEffect(:final target, :final to) => {_moveKind(target.zone, to)},
  RestTargetEffect(:final orEnergy) => {.rest, if (orEnergy) .restEnergy},
  SetActiveEffect() => const {.setActive},
  PlayCardEffect() || PlayFromTrashEffect() => const {.play},
  DrawCardsEffect() => const {.draw},
  DrawThenTrashEffect() => const {.draw, .discard},
  SearchTopDeckEffect(:final play, :final to) => {
    .search,
    if (play) .play,
    if (to.isLife) .gainLife,
  },
  RevealTopDeckEffect() || GuessTopDeckEffect() => const {.revealTop},
  ArrangeCardsEffect() => const {.arrange},
  RevealHandEffect() || RevealFromHandEffect() => const {.revealHand},
  TrashDownToEffect(:final life) => {if (life) .trashLife else .discard},
  RecoverLifeFromDeckEffect() => const {.gainLife},
  TrashTopLifeEffect() || TrashFaceUpLifeEffect() => const {.trashLife},
  TurnLifeEffect() => const {.turnLife},
  DealDamageEffect() => const {.dealDamage},
  AddEnergyEffect() => const {.addEnergy},
  SetEnergyActiveEffect() => const {.readyEnergy},
  RestEnergyCardsEffect() => const {.restEnergy},
  ReturnEnergyEffect() => const {.returnEnergy},
  AttachRestedEnergyEffect() || AttachEnergyEffect() => const {.attachEnergy},
  GrantKeywordEffect(:final keyword) => {
    switch (keyword) {
      .silenced || .noOnPlay => .silence,
      .givenAbility => .giveAbility,
      .cheaperNextPlay => .changeCost,
      _ when keyword.hinders => .restrict,
      _ => .giveKeyword,
    },
  },
  ForbidEffect() => const {.restrict},
  ActivateEventEffect() => const {.useEvent},
  UseLifeTriggerEffect() => const {.useTrigger},
  UseAbilityEffect() => const {.repeatAbility},
  RedirectAttackEffect() => const {.redirectAttack},
  ChooseOneEffect() => const {.chooseOne},
  CardRuleEffect() => const {.deckRule},
  ExtraTurnEffect() => const {.extraTurn},
  WinMatchEffect() => const {.winMatch},
  ConditionalEffect() ||
  MayDoEffect() ||
  WithTargetEffect() ||
  PayOrMoreEffect() ||
  PutOffEffect() ||
  OpponentDoesEffect() => const {},
};

EffectKind _moveKind(TargetZone from, CardDestination to) => switch (to) {
  .hand => switch (from) {
    .trash => .takeFromTrash,
    .life => .takeLife,
    .deckTop => .draw,
    _ => .returnToHand,
  },
  .trash => switch (from) {
    .hand => .discard,
    .life => .trashLife,
    .deckTop => .trashFromDeck,
    _ => .trashFromPlay,
  },
  .lifeTop || .lifeBottom || .lifeTopOrBottom => .gainLife,
  .deckTop || .deckBottom || .deckTopOrBottom || .deckShuffled => .putInDeck,
};

/// What kind of cost [cost] is.
@visibleForTesting
CostKind costKindOf(AbilityCost cost) => switch (cost) {
  RestEnergyCost() => .restEnergy,
  ReturnEnergyCost() => .returnEnergy,
  AttachEnergyCost() => .attachEnergy,
  RestSelfCost() => .restSelf,
  TrashSelfCost() => .trashSelf,
  TrashFromHandCost() => .discard,
  TakeLifeCost() || TrashLifeCost() || TurnLifeCost() => .life,
  CardsCost(:final kind, :final target, :final to) => switch (kind) {
    .moveCards when target.zone == .hand && to == .trash => .discard,
    .moveCards => .moveCards,
    .restCards => .restCards,
    .koCards => .knockOut,
    .revealFromHand => .revealHand,
    .modifyPower => .lowerPower,
  },
};
