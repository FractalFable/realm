import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

/// The text of the button that uses an [Activate: Main] [ability].
String activateMainLabel(
  CardAbility ability, {
  required GameWords words,
  required bool alreadyUsed,
}) {
  final parts = [
    if (ability.energyRequired > 0)
      '${words.energy} x${ability.energyRequired}',
    for (final cost in ability.costs)
      switch (cost) {
        RestEnergyCost(:final amount, :final orMore) =>
          'Rest $amount${orMore ? '+' : ''} ${words.energy}',
        RestSelfCost() => 'Rest Self',
        TrashFromHandCost(:final count, :final orMore) =>
          '$count${orMore ? '+' : ''} Hand to ${words.trash}',
        ReturnEnergyCost(:final amount, detaches: true) =>
          'Take Back $amount ${words.energy}',
        ReturnEnergyCost(:final amount, :final orMore) =>
          'Return $amount${orMore ? '+' : ''} ${words.energy}',
        AttachEnergyCost(:final step) => 'Attach ${step.count} ${words.energy}',
        CardsCost(:final kind, :final count, :final delta) => switch (kind) {
          .moveCards => 'Move $count',
          .restCards => 'Rest $count',
          .koCards => '${words.knockedOut} $count',
          .revealFromHand => 'Show $count Hand',
          .modifyPower => '${delta < 0 ? '' : '+'}$delta Power',
        },
        TrashSelfCost() => 'Self to ${words.trash}',
        TakeLifeCost(:final all, :final count) =>
          'Take ${all ? 'all' : count} ${words.life}',
        TrashLifeCost(:final all, :final count) =>
          '${all ? 'All' : count} ${words.life} to ${words.trash}',
        TurnLifeCost(:final count) => 'Turn $count ${words.life}',
      },
  ];
  if (parts.isEmpty) {
    parts.addAll([
      for (final condition in ability.conditions)
        conditionLabel(condition, words: words),
    ]);
  }
  final base = parts.isEmpty
      ? 'Activate Main'
      : 'Activate (${parts.join(', ')})';
  return alreadyUsed ? '$base · Used' : base;
}

/// Why using [ability] of [card] now would pay its cost for nothing, or `null`
/// if it does something or that is not certain.
String? wastedReason(
  CardAbility ability,
  MatchView view,
  PlayerSeat seat,
  CardInstance card,
  CardCatalog catalog,
) {
  // Other costs can change what there is to give and who can get it.
  if (ability.costs.any((cost) => cost is! RestSelfCost)) return null;
  final gifts = ability.effects.whereType<AttachRestedEnergyEffect>();
  if (gifts.isEmpty || gifts.length != ability.effects.length) return null;
  if (view.boardOf(seat).restedEnergy <= 0) {
    return 'Would do nothing now: you have no rested ${catalog.words.energy}.';
  }
  final hasTarget = gifts.any(
    (gift) => view
        .findTargets(
          seat,
          gift.target,
          catalog,
          sourceInstanceId: card.instanceId,
        )
        .isNotEmpty,
  );
  return hasTarget
      ? null
      : 'Would do nothing now: no card in play can get the '
            '${catalog.words.energy}.';
}

/// What the cards that [effect] takes have to be together, or nothing.
String togetherLabel(EffectStep effect) => switch (effect) {
  TargetedEffect(:final target) => [
    if (target.differentNames) ' All with different names.',
    if (target.maxTotalCost case final most?) ' Together at most cost $most.',
    if (target.maxTotalPower case final most?) ' Together at most $most power.',
  ].join(),
  _ => '',
};

/// The title above the choice of targets for [effect].
String targetTitle(EffectStep effect, {required GameWords words}) =>
    switch (effect) {
      PayOrMoreEffect(:final cost) => targetTitle(cost.step, words: words),
      ReturnEnergyEffect(:final amount, detaches: true) =>
        'Take back ${words.energy} ($amount to go)',
      UseLifeTriggerEffect() => 'Use a [${words.trigger}]',
      ReturnEnergyEffect(:final amount) =>
        'Return ${words.energy} ($amount to go)',
      AttachEnergyEffect(targetId: _?) => 'Take ${words.energy} from',
      AttachEnergyEffect() => 'Attach ${words.energy}',
      ActivateEventEffect() => 'Use a card',
      RedirectAttackEffect() => 'Turn the attack',
      PlayCardEffect(chosenId: _?) => 'Choose who makes room',
      PlayCardEffect() => 'Play a card',
      RevealFromHandEffect() => 'Show a card',
      MoveCardsEffect(:final target, to: .trash)
          when target.zone == .hand && target.owner == .self =>
        'Hand to ${words.trash}',
      KoTargetEffect() => words.knockedOut,
      ModifyPowerEffect(:final delta) => '${_signed(delta)} power',
      ModifyCostEffect(:final delta) => '${_signed(delta)} cost',
      GrantKeywordEffect(:final keyword) => words.keyword(keyword),
      RestTargetEffect() => 'Rest a card',
      SetActiveEffect() => 'Make a card ready',
      BounceToHandEffect() || MoveCardsEffect(to: .hand) => 'Back to the hand',
      BottomDeckEffect() ||
      MoveCardsEffect(to: .deckBottom) => 'To the bottom of the deck',
      AttachRestedEnergyEffect() => 'Attach ${words.energy}',
      _ => 'Choose a card',
    };

/// A few words for [condition].
String conditionLabel(
  AbilityCondition condition, {
  required GameWords words,
}) => switch (condition) {
  LifeAtMostCondition(:final count) => '${words.life} <=$count',
  HandAtMostCondition(:final count) => 'Hand <=$count',
  ControlsTraitCondition(:final trait, :final minCount) =>
    minCount > 1 ? '${minCount}x $trait' : trait,
  OpponentCharactersAtLeastCondition(:final count) =>
    'Opp ${words.characters} >=$count',
  YourTurnCondition() => 'Your Turn',
  OpponentTurnCondition() => "Opponent's Turn",
  PlayedThisTurnCondition() => 'Played This Turn',
  HandTrashedThisTurnCondition() => 'Hand to ${words.trash} This Turn',
  HappenedThisTurnCondition(:final what, :final owner, :final minBaseCost) =>
    '${owner == .opponent ? 'Opp ' : ''}${switch (what) {
          .characterKo => words.knockedOut,
          .eventPlayed => words.event,
          .battledCharacter => 'Battled a ${words.character}',
        }}${minBaseCost == 0 ? '' : ' of Cost${_range(minBaseCost, null)}'}'
        ' This Turn',
  TurnCondition(:final min, :final max) => 'Turn${_range(min, max)}',
  CountCondition(:final of, :final owner, :final min, :final max) =>
    '${switch (owner) {
      .self => '',
      .opponent => 'Opp ',
      .any => 'Both ',
    }}${_countableLabel(of, words)}${_range(min, max)}',
  CompareCountCondition(
    :final of,
    :final minDifference,
    :final maxDifference,
  ) =>
    '${_countableLabel(of, words)} vs Opp'
        '${_range(minDifference, maxDifference, signed: true)}',
  MatchingCardsCondition(:final filter, :final min, :final max) =>
    '${_filterLabel(filter, words)}${min == 1 && max == null ? '' : _range(min, max)}',
  OnlyMatchingCondition(:final filter) => 'Only ${_filterLabel(filter, words)}',
  AnyOfCondition(:final conditions) =>
    conditions.map((c) => conditionLabel(c, words: words)).join(' or '),
};

String _signed(int value) => value < 0 ? '−${-value}' : '+$value';

String _range(int? min, int? max, {bool signed = false}) {
  String number(int value) => signed && value > 0 ? '+$value' : '$value';
  return switch ((min, max)) {
    (final int a, final int b) when a == b => ' =${number(a)}',
    (final int a, final int b) => ' ${number(a)} to ${number(b)}',
    (final int a, null) => ' >=${number(a)}',
    (null, final int b) => ' <=${number(b)}',
    (null, null) => '',
  };
}

String _countableLabel(Countable of, GameWords words) => switch (of) {
  .life => words.life,
  .faceUpLife => 'Face-up ${words.life}',
  .restedCards => 'Rested Cards',
  .hand => 'Hand',
  .deck => 'Deck',
  .trash => words.trash,
  .characters => words.characters,
  .lifeAndHand => '${words.life} and Hand',
  .characterCost => '${words.characters} Cost',
  .energy => words.energy,
  .activeEnergy => 'Active ${words.energy}',
  .restedEnergy => 'Rested ${words.energy}',
  .attachedEnergy => 'Attached ${words.energy}',
};

String _filterLabel(TargetFilter filter, GameWords words) {
  final names = filter.names.isNotEmpty
      ? filter.names
      : {?filter.requiredTrait, ...filter.anyTraits, ?filter.traitContains};
  return [
    if (filter.owner == .opponent) 'Opp',
    if (filter.mustBeRested) 'Rested',
    if (filter.mustBeActive) 'Active',
    if (names.isNotEmpty) names.join(' or '),
    switch (filter.zone) {
      .leader => words.leader,
      .trash => 'in ${words.trash}',
      _ => 'in Play',
    },
  ].join(' ');
}

/// The three letters on a hand card that has a trigger.
String triggerBadgeLabel(GameWords words) {
  final word = words.trigger;
  return word == const GameWords().trigger
      ? 'TRG'
      : word.characters.take(3).toString().toUpperCase();
}

/// What [card] does as a Life card. Most packs name the trigger in the text.
String triggerTextOf(CardDefinition card, GameWords words) =>
    card.triggerText.isEmpty || card.triggerText.startsWith('[')
    ? card.triggerText
    : '[${words.trigger}] ${card.triggerText}';
