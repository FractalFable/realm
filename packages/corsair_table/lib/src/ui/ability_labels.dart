import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

/// The text of the button that uses an [Activate: Main] [ability] of [card].
///
/// If an upgrade gave the card one of several, each says where it is from: the
/// name of the upgrade, which is also above its text, or the card itself.
/// [isBrief] leaves out the cost where that is enough to tell them apart.
String activateMainLabel(
  CardAbility ability, {
  required CardDefinition card,
  required GameWords words,
  required bool alreadyUsed,
  bool isBrief = false,
}) {
  final all = card.abilitiesFor(.activateMain);
  final upgrade = card.upgradeOf(ability);
  final source = all.length < 2 || all.every((a) => card.upgradeOf(a) == null)
      ? null
      : upgrade ?? '${words.cardType(card.type)} Effect';
  if (source != null &&
      isBrief &&
      all.where((a) => card.upgradeOf(a) == upgrade).length == 1) {
    return alreadyUsed ? '$source · Used' : source;
  }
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
      ? source ?? 'Activate Main'
      : '${source ?? 'Activate'} (${parts.join(', ')})';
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
  final words = catalog.words;
  // Other costs can change what there is, and who can get it.
  final onlyRests = ability.costs.every((cost) => cost is RestSelfCost);
  final keepsPiles = ability.costs.every(
    (cost) => cost is RestSelfCost || cost is RestEnergyCost,
  );
  List<String> fitting(TargetFilter target) => view.findTargets(
    seat,
    target,
    catalog,
    sourceInstanceId: card.instanceId,
  );
  String? problemOf(EffectStep step) => switch (step) {
    AttachRestedEnergyEffect(:final target) when onlyRests =>
      view.boardOf(seat).restedEnergy <= 0
          ? 'you have no rested ${words.energy}'
          : fitting(target).isEmpty
          ? 'no card in play can get the ${words.energy}'
          : null,
    PlayFromTrashEffect() => problemOf(step.asPlayCard),
    PlayCardEffect(:final target) when keepsPiles => _whyNothingToPlay(
      target,
      fitting(target),
      view,
      seat,
      catalog,
    ),
    _ => null,
  };
  String? first;
  for (final step in ability.effects) {
    final problem = problemOf(step);
    if (problem == null) return null;
    first ??= problem;
  }
  return first == null ? null : 'Would do nothing now: $first.';
}

/// Why none of [ids], which fit [target], can be played by an effect of [seat],
/// or `null` if one can or the player cannot know.
String? _whyNothingToPlay(
  TargetFilter target,
  List<String> ids,
  MatchView view,
  PlayerSeat seat,
  CardCatalog catalog,
) {
  const seen = {TargetZone.hand, TargetZone.trash};
  if (target.owner != .self || !seen.containsAll(target.zones)) return null;
  final words = catalog.words;
  final board = view.boardOf(seat);
  final cards = [
    for (final card in [...board.knownHand, ...board.trash])
      if (ids.contains(card.instanceId)) card,
  ];
  if (cards.isEmpty) {
    final places = [
      if (target.zones.contains(TargetZone.hand)) 'hand',
      if (target.zones.contains(TargetZone.trash)) words.trash,
    ];
    return 'no card in your ${places.join(' or ')} fits';
  }
  final allowed = cards.where(
    (card) => view.mayPlay(
      seat,
      card,
      catalog,
      fromHand: board.knownHand.contains(card),
    ),
  );
  if (allowed.isEmpty) return 'you cannot play what fits';
  final hasRoom =
      catalog.rules.fullBoard == .replace ||
      board.characters.length < catalog.rules.maxCharacters;
  return hasRoom || allowed.any((card) => catalog.of(card).type == .stage)
      ? null
      : 'all places are taken';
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

/// How many cards the player can choose at most, of those that there are.
int mostTargets(SelectTargetsPrompt prompt) =>
    min(prompt.maxTargets, prompt.candidateInstanceIds.length);

/// The title above the choice that [prompt] asks for: how many cards, and what
/// happens to them.
String targetTitle(SelectTargetsPrompt prompt, {required GameWords words}) {
  final effect = switch (prompt.pendingEffect) {
    PayOrMoreEffect(:final cost) => cost.step,
    final effect => effect,
  };
  switch (effect) {
    // These ask for one after the other, and not only for cards.
    case ReturnEnergyEffect(:final amount, detaches: true):
      return 'Take back ${words.energy} ($amount to go)';
    case ReturnEnergyEffect(:final amount):
      return 'Return ${words.energy} ($amount to go)';
    case PlayCardEffect(chosenId: _?):
      return 'Choose who makes room';
    case _:
      final what = _chosenLabel(
        _typeOf(effect),
        least: prompt.minTargets,
        most: mostTargets(prompt),
        words: words,
      );
      final use = _useOf(effect, words);
      return use == null ? 'Choose $what' : 'Choose $what to $use';
  }
}

/// How many cards of [type] to choose, such as "up to 2 cards".
String _chosenLabel(
  CardType? type, {
  required int least,
  required int most,
  required GameWords words,
}) {
  if (most <= 1) {
    final word = type == null ? 'card' : words.cardType(type);
    return '${RegExp('^[aeiou]', caseSensitive: false).hasMatch(word) ? 'an' : 'a'} $word';
  }
  final cards = type == null ? '$most cards' : words.countOf(most, type);
  return switch (least) {
    0 => 'up to $cards',
    _ when least < most => '$least to $cards',
    _ => cards,
  };
}

/// The type that all cards have that [effect] can take, if it is only one.
CardType? _typeOf(EffectStep effect) {
  final target = switch (effect) {
    KoTargetEffect() || BounceToHandEffect() || BottomDeckEffect() => null,
    // Energy counts as a card for them.
    RestTargetEffect(orEnergy: true) ||
    GrantKeywordEffect(orEnergy: true) => null,
    // The first card gives, whatever the other one is.
    AttachEnergyEffect(targetId: _?) => null,
    TargetedEffect(:final target) ||
    AttachEnergyEffect(:final target) ||
    AttachRestedEnergyEffect(:final target) => target,
    _ => null,
  };
  return switch (effect) {
    KoTargetEffect() ||
    BounceToHandEffect() ||
    BottomDeckEffect() => .character,
    ActivateEventEffect() => .event,
    _ when target == null => null,
    _ when target.cardTypes.length == 1 => target.cardTypes.single,
    _ when target.orZone != null => null,
    _ => switch (target.zone) {
      .leader => .leader,
      .character => .character,
      _ => null,
    },
  };
}

/// What [effect] does with the cards that are chosen, as in "a card to ...", or
/// `null` if there are no words for it.
String? _useOf(EffectStep effect, GameWords words) => switch (effect) {
  TargetedEffect() => _useOfTargeted(effect, words),
  DrawThenTrashEffect() => _toTrash(words),
  AttachEnergyEffect(targetId: _?) => 'take ${words.energy} from',
  AttachEnergyEffect(:final count, :final upTo) ||
  AttachRestedEnergyEffect(
    :final count,
    :final upTo,
  ) => 'get ${upTo && count > 1 ? 'up to ' : ''}$count ${words.energy}',
  _ => null,
};

String _toTrash(GameWords words) => words.trash.toLowerCase() == 'trash'
    ? 'trash'
    : 'put into the ${words.trash}';

/// Without a default, so that a new effect cannot be left out.
String? _useOfTargeted(TargetedEffect effect, GameWords words) {
  return switch (effect) {
    MoveCardsEffect(to: .trash) => _toTrash(words),
    BounceToHandEffect() ||
    ReturnFromTrashEffect() ||
    MoveCardsEffect(to: .hand) => 'return to the hand',
    BottomDeckEffect() ||
    MoveCardsEffect(to: .deckBottom) => 'put under the deck',
    MoveCardsEffect(:final to) => switch (to) {
      .deckTop => 'put on top of the deck',
      .deckShuffled => 'shuffle into the deck',
      .lifeTop => 'put on top of the ${words.life}',
      .lifeBottom => 'put under the ${words.life}',
      .lifeTopOrBottom => 'add to the ${words.life}',
      _ => 'put into the deck',
    },
    // Only a short form, such as "K.O.", is also what one does.
    KoTargetEffect() =>
      words.knockedOut == words.knockedOut.toUpperCase()
          ? words.knockedOut
          : 'get ${words.knockedOut}',
    RestTargetEffect() => 'rest',
    SetActiveEffect() => 'make active',
    PlayCardEffect() => 'play',
    ActivateEventEffect() => 'use',
    RevealFromHandEffect() => 'show',
    UseLifeTriggerEffect() => 'use its [${words.trigger}]',
    RedirectAttackEffect() => 'be attacked instead',
    ModifyPowerEffect(:final value?) => 'set to $value power',
    ModifyPowerEffect(:final delta, isPerTarget: true) =>
      'get ${_signed(delta)} power per ${words.energy}',
    ModifyPowerEffect(:final delta) => 'get ${_signed(delta)} power',
    ModifyCostEffect(:final value?) => 'set to cost $value',
    ModifyCostEffect(:final delta) => 'get ${_signed(delta)} cost',
    SetBasePowerEffect(sameAs: _?) => 'get another base power',
    SetBasePowerEffect(:final power) => 'get $power base power',
    SwapBasePowerEffect(firstId: null) => 'swap its base power',
    SwapBasePowerEffect() => 'swap base power with',
    GrantKeywordEffect(:final keyword) => _useOfKeyword(keyword, words),
    PayOrMoreEffect(:final cost) => _useOfTargeted(cost.step, words),
    WithTargetEffect(:final effects) => _useOfAll(effects, words),
  };
}

/// What those of [effects] do that are about the cards chosen for all of them.
String? _useOfAll(List<EffectStep> effects, GameWords words) {
  final uses = {
    for (final effect in effects)
      ?switch (effect) {
        SetBasePowerEffect(sameAs: TargetFilter(chosen: true)) =>
          'copy the power of',
        TargetedEffect(:final target) ||
        AttachEnergyEffect(:final target) ||
        AttachRestedEnergyEffect(
          :final target,
        ) when target.chosen => _useOf(effect, words),
        _ => null,
      },
  };
  return uses.isEmpty ? null : uses.join(' and ');
}

String _useOfKeyword(CardKeyword keyword, GameWords words) => switch (keyword) {
  // A pack that has a name for it means that name.
  _ when words.keywordNames.containsKey(keyword) =>
    'gain [${words.keyword(keyword)}]',
  .cannotAttack => 'stop from attacking',
  .cannotBlock => 'stop from blocking',
  .cannotBeRested => 'stop from being rested',
  .staysRested => 'keep rested',
  .silenced => 'silence',
  _ => 'gain [${words.keyword(keyword)}]',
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
          .lifeLost => '${words.life} Lost',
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
