part of '../ability.dart';

/// Atomic effect step executed in sequence when an ability resolves.
@immutable
sealed class EffectStep {
  const EffectStep();

  /// Decodes an [EffectStep] from JSON.
  factory EffectStep.fromJson(Map<String, Object?> json) =>
      switch (_reqString(json, 'kind')) {
        'draw' => DrawCardsEffect(
          json['upToHand'] != null
              ? 1
              : _optIntWith(json, 'count', other: 'perTriggerCard') ?? 1,
          perTriggerCard: _optBool(json, 'perTriggerCard'),
          upToHand: _optInt(json, 'upToHand'),
          owner: _optOwner(json),
          per: _optPer(json),
          upTo: _optBool(json, 'upTo'),
        ),
        'setPower' => ModifyPowerEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: 0,
          value: _reqInt(json, 'power'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
        ),
        'setCost' => ModifyCostEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: 0,
          value: _reqInt(json, 'cost'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
        ),
        'modifyPower' => ModifyPowerEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: _reqInt(json, 'delta'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          per: switch (json['per']) {
            null => null,
            final per => Per.fromJson(_asMap(per, 'per')),
          },
        ),
        'setBasePower' => SetBasePowerEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          power: switch (_notBoth(json, 'sameAs', 'sameBaseAs')['sameAs'] ??
              json['sameBaseAs']) {
            null => _reqInt(json, 'power'),
            _ => 0,
          },
          sameAs: switch (json['sameAs'] ?? json['sameBaseAs']) {
            null => null,
            final filter => TargetFilter.fromJson(_asMap(filter, 'sameAs')),
          },
          ofBase: json['sameBaseAs'] != null,
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
        ),
        'forbidPlay' => ForbidEffect(
          .play,
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          duration: ModifierDuration.fromName(_reqString(json, 'duration')),
          fromHand: _optBool(json, 'fromHand'),
        ),
        'forbidBlock' => ForbidEffect(
          .block,
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          duration: ModifierDuration.fromName(_reqString(json, 'duration')),
        ),
        'forbidEffect' => switch (Forbidden.values.asNameMap()[_reqString(
          json,
          'what',
        )]) {
          final what? when what.isOfEffects => ForbidEffect(
            what,
            duration: ModifierDuration.fromName(_reqString(json, 'duration')),
            cardTypes: {
              for (final raw in _optStringList(json, 'cardTypes'))
                CardType.fromName(raw),
            },
          ),
          _ => throw ArgumentError.value(
            json['what'],
            'what',
            'Must be "draw", "lifeToHand", or "setEnergyActive".',
          ),
        },
        'guessTopDeck' => GuessTopDeckEffect(
          owner: TargetOwner.fromName(
            _optString(json, 'owner') ?? TargetOwner.opponent.name,
          ),
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
          cost: _optInt(json, 'cost'),
        ),
        'modifyCounter' => ModifyCounterEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: _optInt(json, 'delta') ?? 0,
          value: _optInt(json, 'value'),
        ),
        'alsoNamed' => AlsoNamedEffect(_optStringList(json, 'names')),
        'anyNumberInDeck' => const AnyNumberInDeckEffect(),
        'deckLimit' => DeckLimitEffect(
          TargetFilter.fromJson(_reqMap(json, 'filter')),
          without: _optBool(json, 'without'),
        ),
        'energyDeck' => EnergyDeckEffect(_reqInt(json, 'size')),
        'emptyDeck' => EmptyDeckEffect(
          EmptyDeck.fromName(_reqString(json, 'rule')),
        ),
        'faceUpLife' => FaceUpLifeEffect(
          CardDestination.fromName(_reqString(json, 'to')),
        ),
        'dealDamage' => DealDamageEffect(
          owner: _optOwner(json),
          count: _optInt(json, 'count') ?? 1,
          isCertain: _optBool(json, 'isCertain'),
        ),
        'revealHand' => RevealHandEffect(
          owner: _optOwner(json),
          count: _optInt(json, 'count'),
          filter: switch (json['filter']) {
            null => null,
            final filter => TargetFilter.fromJson(_asMap(filter, 'filter')),
          },
          effects: [
            for (final raw in _optList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
        ),
        'swapBasePower' => switch (_reqList(json, 'targets')) {
          [final first, final second] => SwapBasePowerEffect(
            first: TargetFilter.fromJson(_asMap(first, 'targets')),
            second: TargetFilter.fromJson(_asMap(second, 'targets')),
            duration: ModifierDuration._of(json),
            firstId: _optString(json, 'firstId'),
          ),
          final other => throw ArgumentError.value(
            other,
            'targets',
            'Needs one filter for each of the two cards.',
          ),
        },
        'extraTurn' => const ExtraTurnEffect(),
        'winMatch' => const WinMatchEffect(),
        'atEndOfTurn' || 'atEndOfBattle' || 'atOpponentsMain' => PutOffEffect(
          at: .fromName(_reqString(json, 'kind')),
          [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
        ),
        'opponentDoes' => OpponentDoesEffect([
          for (final raw in _reqList(json, 'effects'))
            EffectStep.fromJson(_asMap(raw, 'effects')),
        ]),
        'useLifeTrigger' => UseLifeTriggerEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'modifyCost' => ModifyCostEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: _reqInt(json, 'delta'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          per: switch (json['per']) {
            null => null,
            final per => Per.fromJson(_asMap(per, 'per')),
          },
        ),
        'koTarget' => KoTargetEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'bounceToHand' => BounceToHandEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'bottomDeck' => BottomDeckEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'restTarget' => RestTargetEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          orEnergy: _optBool(json, 'orEnergy'),
        ),
        'restEnergyCards' => RestEnergyCardsEffect(
          count: _reqInt(json, 'count'),
          owner: TargetOwner.fromName(_reqString(json, 'owner')),
          orMore: _optBool(json, 'orMore'),
          upTo: _optBool(json, 'upTo'),
        ),
        'setActive' => SetActiveEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
        ),
        'addEnergy' || 'addDon' => AddEnergyEffect(
          count: _reqInt(json, 'count'),
          owner: _optOwner(json),
          active: _optBool(json, 'active'),
          upTo: _optBool(json, 'upTo'),
        ),
        'attachRestedEnergy' || 'attachRestedDon' => AttachRestedEnergyEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          count: _reqInt(json, 'count'),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          allTargets: _optBool(json, 'allTargets'),
          upTo: _optBool(json, 'upTo'),
        ),
        'attachEnergy' => AttachEnergyEffect._read(
          json,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          upTo: _optBool(json, 'upTo'),
        ),
        'redirectAttack' => RedirectAttackEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'activateEvent' => ActivateEventEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'searchDeck' || 'searchTopDeck' => SearchTopDeckEffect(
          lookCount: json['kind'] == 'searchDeck'
              ? null
              : _reqInt(json, 'lookCount'),
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          maxPicks: _optInt(json, 'maxPicks') ?? 1,
          play: json['to'] == 'play',
          to: switch (_optString(json, 'to')) {
            null || 'play' => .hand,
            final to => CardDestination.fromName(to),
          },
          faceUp: _optBool(json, 'faceUp'),
          rest: CardDestination.fromName(
            _optString(json, 'rest') ?? CardDestination.deckBottom.name,
          ),
          rested: _optBool(json, 'rested'),
          reveal: _optBool(json, 'reveal'),
          orTrash: _optBool(json, 'orTrash'),
          ifNone: [
            for (final raw in _optList(json, 'ifNone'))
              EffectStep.fromJson(_asMap(raw, 'ifNone')),
          ],
        ),
        'revealTopLife' => RevealTopDeckEffect(
          life: true,
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
        ),
        'revealTopDeck' => RevealTopDeckEffect(
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          effects: [
            for (final raw in _optList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
          to: switch (_optString(json, 'to')) {
            final to? => CardDestination.fromName(to),
            null => null,
          },
        ),
        'arrangeTopDeck' => ArrangeCardsEffect(
          count: _reqInt(json, 'count'),
          atBottom: _optBool(json, 'atBottom'),
          owner: _optOwner(json),
          staysOnTop: switch (_optString(json, 'to')) {
            null => false,
            'deckTop' => true,
            final to => throw ArgumentError.value(
              to,
              'to',
              'Can only be "deckTop".',
            ),
          },
        ),
        'arrangeTopLife' => ArrangeCardsEffect(
          count: _reqInt(json, 'count'),
          life: true,
          owner: _optOwner(json),
        ),
        'arrangeLife' => ArrangeCardsEffect(
          life: true,
          owner: _optOwner(json),
          firstToDeck: _optBool(json, 'firstToDeck'),
        ),
        'trashFaceUpLife' => const TrashFaceUpLifeEffect(),
        'revealFromHand' => RevealFromHandEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'returnEnergy' => ReturnEnergyEffect(
          _optIntWith(json, 'amount', other: 'downTo') ?? 0,
          downToOpponent: switch (_optString(json, 'downTo')) {
            null => false,
            'opponent' => true,
            final other => throw ArgumentError.value(
              other,
              'downTo',
              'Can only be "opponent".',
            ),
          },
          owner: _optOwner(json),
          activeOnly: _optBool(json, 'activeOnly'),
          orMore: _optBool(json, 'orMore'),
        ),
        'detachEnergy' => ReturnEnergyEffect(
          _reqInt(json, 'amount'),
          detaches: true,
        ),
        'trashTopLife' => TrashTopLifeEffect(
          targetOwner: TargetOwner.fromName(_reqString(json, 'targetOwner')),
          count: _reqInt(json, 'count'),
          upTo: _optBool(json, 'upTo'),
        ),
        'trashLifeDownTo' || 'discardDownTo' => TrashDownToEffect(
          _reqInt(json, 'count'),
          life: json['kind'] == 'trashLifeDownTo',
          owner: _optOwner(json),
        ),
        'recoverLife' => RecoverLifeFromDeckEffect(
          _reqInt(json, 'count'),
          upTo: _optBool(json, 'upTo'),
        ),
        'koAll' => KoAllEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
        ),
        'grantKeyword' => GrantKeywordEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          keyword: CardKeyword.fromName(_reqString(json, 'keyword')),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          against: switch (json['against']) {
            null => null,
            final filter => TargetFilter.fromJson(_asMap(filter, 'against')),
          },
          attribute: switch (_optString(json, 'attribute')) {
            final String attribute => CardAttribute.fromName(attribute),
            null => null,
          },
          count: _optInt(json, 'count'),
          ability: switch (json['ability']) {
            null => null,
            final ability => CardAbility.fromJson(_asMap(ability, 'ability')),
          },
          orEnergy: _optBool(json, 'orEnergy'),
        ),
        'returnFromTrash' => ReturnFromTrashEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'playFromTrash' => PlayFromTrashEffect(
          maxCost: _reqInt(json, 'maxCost'),
          requiredTrait: _optString(json, 'requiredTrait'),
          requiredColor: switch (_optString(json, 'requiredColor')) {
            final String color => CardColor.fromName(color),
            null => null,
          },
        ),
        'drawThenTrash' => DrawThenTrashEffect(
          drawCount: _reqInt(json, 'drawCount'),
          trashCount: _reqInt(json, 'trashCount'),
          per: _optPer(json),
        ),
        'moveCards' => MoveCardsEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          to: CardDestination.fromName(_reqString(json, 'to')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          faceUp: _optBool(json, 'faceUp'),
          orBottom: _optBool(json, 'orBottom'),
          fromBottom: _optBool(json, 'fromBottom'),
          byChance: _byChance(json),
          byOpponent: !_byChance(json) && _optChooser(json),
          chosenId: _optString(json, 'chosenId'),
        ),
        'turnLife' => TurnLifeEffect(
          all: _optBool(json, 'all'),
          count: _optInt(json, 'count') ?? 1,
          faceUp: _reqBool(json, 'faceUp'),
          orBottom: _optBool(json, 'orBottom'),
          fromBottom: _optBool(json, 'fromBottom'),
        ),
        'chooseOne' => ChooseOneEffect(
          options: [
            for (final raw in _reqList(json, 'options'))
              EffectOption.fromJson(_asMap(raw, 'options')),
          ],
          byOpponent: _optChooser(json),
        ),
        'mayDo' => MayDoEffect(
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
          ifDone: [
            for (final raw in _optList(json, 'ifDone'))
              EffectStep.fromJson(_asMap(raw, 'ifDone')),
          ],
          otherwise: [
            for (final raw in _optList(json, 'otherwise'))
              EffectStep.fromJson(_asMap(raw, 'otherwise')),
          ],
          byOpponent: _optChooser(json),
        ),
        'playCard' => PlayCardEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          rested: _optBool(json, 'rested'),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          chosenId: _optString(json, 'chosenId'),
          then: [
            for (final raw in _optList(json, 'then'))
              EffectStep.fromJson(_asMap(raw, 'then')),
          ],
        ),
        'withTarget' => WithTargetEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
        ),
        'payOrMore' => PayOrMoreEffect(switch (AbilityCost.fromJson(
          _reqMap(json, 'cost'),
        )) {
          final CardsCost cost => cost,
          _ => throw ArgumentError.value(json, 'cost', 'Must be of cards.'),
        }, maxTargets: _reqInt(json, 'maxTargets')),
        'setEnergyActive' => SetEnergyActiveEffect(
          _reqInt(json, 'count'),
          upTo: _optBool(json, 'upTo'),
        ),
        'conditional' => ConditionalEffect(
          conditions: [
            for (final raw in _reqList(json, 'conditions'))
              AbilityCondition.fromJson(_asMap(raw, 'conditions')),
          ],
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
          otherwise: [
            for (final raw in _optList(json, 'otherwise'))
              EffectStep.fromJson(_asMap(raw, 'otherwise')),
          ],
        ),
        'useAbility' => UseAbilityEffect(
          AbilityTrigger.fromName(_reqString(json, 'trigger')),
        ),
        final other => throw ArgumentError.value(
          other,
          'kind',
          'Unknown EffectStep kind.',
        ),
      };

  /// Encodes this effect step to JSON.
  Map<String, Object?> toJson();
}

/// An effect on cards that match [target].
///
/// The player chooses from [minTargets] to [maxTargets] of them, or fewer if
/// there are not enough. With [allTargets], it reaches every one.
@immutable
sealed class TargetedEffect extends EffectStep {
  const TargetedEffect();

  TargetFilter get target;
  int get maxTargets;
  int get minTargets;
  bool get allTargets => false;

  Map<String, Object?> get _reach => {
    'maxTargets': maxTargets,
    if (minTargets > 0) 'minTargets': minTargets,
    if (allTargets) 'allTargets': true,
  };
}

/// An effect that does something [count] times or to [count] things.
///
/// With [upTo], the player says how many when it is reached, from none to
/// [count] or what there is. Without it, it does as much as it can.
@immutable
sealed class CountedEffect extends EffectStep {
  const CountedEffect();

  int get count;
  bool get upTo;

  /// This effect once the player has chosen [count].
  CountedEffect exactly(int count);
}
