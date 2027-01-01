import '../ability.dart';
import '../card_catalog.dart';

/// What a step of a learning path is about, in the order of teaching.
enum LearningTopic {
  basics,
  defense,
  onPlay,
  attack,
  events,
  removal,
  energy,
  abilities,
  life,
  tricks,
}

/// One thing that a new player has to understand to use a card.
enum LearningIdea {
  turn(.basics),
  attackLeader(.basics),
  attachEnergy(.basics),
  counterFromHand(.defense),
  blocker(.defense),
  leaderAbility(.onPlay),
  onPlay(.onPlay),
  searchDeck(.onPlay),
  rush(.attack),
  doubleAttack(.attack),
  banish(.attack),
  whenAttacking(.attack),
  mainEvent(.events),
  counterEvent(.events),
  knockOut(.removal),
  rest(.removal),
  sendAway(.removal),
  weaken(.removal),
  gainEnergy(.energy),
  returnEnergy(.energy),
  playForFree(.energy),
  activate(.abilities),
  needsEnergy(.abilities),
  alwaysOn(.abilities),
  stage(.abilities),
  lifeTrigger(.life),
  changeLife(.life),
  evasive(.tricks),
  steadfast(.tricks),
  fromTrash(.tricks),
  drawAndTrash(.tricks),
  onKo(.tricks),
  condition(.tricks);

  const LearningIdea(this.topic);

  /// The topic that this idea belongs to.
  final LearningTopic topic;
}

/// What a player has to understand to use [card], in the order of teaching.
/// Empty for a plain card, which has only numbers or says all there is to
/// know.
///
/// Follows the abilities that the engine runs, not the printed text.
Set<LearningIdea> learningIdeasOf(CardDefinition card) {
  final ideas = <LearningIdea>{
    for (final keyword in card.keywords) ?_ideaOfKeyword(keyword),
    if (card.type == .stage) .stage,
  };
  for (final ability in card.abilities) {
    ideas.addAll([
      for (final trigger in [ability.trigger, ?ability.orTrigger])
        ?switch (trigger) {
          .onPlay when card.type == .event => .mainEvent,
          .onPlay => .onPlay,
          .counter => .counterEvent,
          .whenAttacking => .whenAttacking,
          .activateMain => .activate,
          .lifeTrigger => .lifeTrigger,
          .onKO => .onKo,
          .continuous => .alwaysOn,
          _ => null,
        },
      if (ability.energyRequired > 0) .needsEnergy,
      if (ability.conditions.isNotEmpty) .condition,
      for (final cost in ability.costs)
        ?switch (cost) {
          ReturnEnergyCost() => .returnEnergy,
          TakeLifeCost() || TrashLifeCost() || TurnLifeCost() => .changeLife,
          _ => null,
        },
      ...ability.effects.expand(_ideasOfEffect),
    ]);
  }
  return {
    for (final idea in LearningIdea.values)
      if (ideas.contains(idea)) idea,
  };
}

/// The topic after which a player understands all of [card].
LearningTopic learningTopicOf(CardDefinition card) =>
    LearningTopic.values[[
      0,
      for (final idea in learningIdeasOf(card)) idea.topic.index,
    ].reduce((a, b) => a > b ? a : b)];

/// `null` for keywords that explain themselves, such as one that forbids to
/// attack.
LearningIdea? _ideaOfKeyword(CardKeyword keyword) => switch (keyword) {
  .rush || .rushCharacters => .rush,
  .blocker => .blocker,
  .doubleAttack => .doubleAttack,
  .banish => .banish,
  .evasive => .evasive,
  .steadfast || .battleProof || .effectProof || .koProof => .steadfast,
  .restProof ||
  .attacksActive ||
  .drawsAttacks ||
  .cannotAttack ||
  .cannotBlock ||
  .cannotBeRested ||
  .staysRested ||
  .silenced ||
  .moreAttributes ||
  .cheaperNextPlay ||
  .playsRested ||
  .noOnPlay ||
  .takesNewEnergy ||
  .notPlayedByEffects ||
  .paysToAttack ||
  .energyStaysRested ||
  .givenAbility => null,
};

/// The ideas of [effect] and of what it can lead to.
Iterable<LearningIdea> _ideasOfEffect(EffectStep effect) => switch (effect) {
  ConditionalEffect(:final effects, :final otherwise) => [
    .condition,
    ...effects.expand(_ideasOfEffect),
    ...otherwise.expand(_ideasOfEffect),
  ],
  ChooseOneEffect(:final options) => [
    for (final option in options) ...option.effects.expand(_ideasOfEffect),
  ],
  MayDoEffect(:final effects, :final ifDone) => [
    ...effects.expand(_ideasOfEffect),
    ...ifDone.expand(_ideasOfEffect),
  ],
  WithTargetEffect(unfolded: final effects) ||
  RevealTopDeckEffect(:final effects) ||
  GuessTopDeckEffect(:final effects) ||
  RevealHandEffect(:final effects) ||
  PutOffEffect(:final effects) => effects.expand(_ideasOfEffect),
  PlayCardEffect(then: final more) || SearchTopDeckEffect(ifNone: final more) =>
    [?_ideaOfEffect(effect), ...more.expand(_ideasOfEffect)],
  _ => [?_ideaOfEffect(effect)],
};

/// `null` for effects that explain themselves, such as drawing a card.
LearningIdea? _ideaOfEffect(EffectStep effect) => switch (effect) {
  SearchTopDeckEffect() || ArrangeCardsEffect(life: false) => .searchDeck,
  KoTargetEffect() || KoAllEffect() => .knockOut,
  RestTargetEffect() || RestEnergyCardsEffect() => .rest,
  BounceToHandEffect() || BottomDeckEffect() => .sendAway,
  ModifyCostEffect() => .weaken,
  ModifyPowerEffect(:final delta) when delta < 0 => .weaken,
  SetBasePowerEffect(target: TargetFilter(owner: .opponent)) => .weaken,
  AddEnergyEffect() ||
  AttachRestedEnergyEffect() ||
  AttachEnergyEffect(owner: .self || .any) ||
  SetEnergyActiveEffect() => .gainEnergy,
  PlayCardEffect(target: TargetFilter(zone: .trash)) => .fromTrash,
  PlayCardEffect() || ActivateEventEffect() => .playForFree,
  MoveCardsEffect(to: CardDestination(isLife: true)) ||
  MoveCardsEffect(target: TargetFilter(zone: .life)) ||
  TurnLifeEffect() ||
  ArrangeCardsEffect() => .changeLife,
  MoveCardsEffect(target: TargetFilter(zone: .trash), to: .hand) => .fromTrash,
  MoveCardsEffect(
    target: TargetFilter(owner: .opponent || .any, zone: .character || .field),
    to: .hand || .deckTop || .deckBottom || .deckTopOrBottom,
  ) =>
    .sendAway,
  TrashTopLifeEffect() ||
  TrashDownToEffect(life: true) ||
  RecoverLifeFromDeckEffect() => .changeLife,
  GrantKeywordEffect(:final keyword) => _ideaOfKeyword(keyword),
  ReturnFromTrashEffect() || PlayFromTrashEffect() => .fromTrash,
  DrawThenTrashEffect() => .drawAndTrash,
  _ => null,
};
