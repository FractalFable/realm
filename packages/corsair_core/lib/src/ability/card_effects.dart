part of '../ability.dart';

/// Modifies power of up to [maxTargets] cards matching [target].
@immutable
final class const ModifyPowerEffect({
  @override required final TargetFilter target,
  required final int delta,
  required final ModifierDuration duration,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// How often [delta] counts, if not once.
  final Per? per,

  /// What the power becomes at that moment. Whatever changes it later still
  /// does. [delta] is how far away that is, once a card is chosen.
  final int? value,
}) extends TargetedEffect {
  /// Whether each card has its own [per].
  bool get isPerTarget => per?.known == .attachedToTarget;

  /// This effect with [times] times [delta].
  ModifyPowerEffect counted(int times) => ModifyPowerEffect(
    target: target,
    delta: delta * times,
    duration: duration,
    maxTargets: maxTargets,
    minTargets: minTargets,
    allTargets: allTargets,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': value == null ? 'modifyPower' : 'setPower',
    'target': target.toJson(),
    if (value == null) 'delta': delta else 'power': value,
    'duration': duration.name,
    ..._reach,
    if (per != null) 'per': per!.toJson(),
  };
}

/// Modifies effective cost of up to [maxTargets] cards matching [target].
@immutable
final class const ModifyCostEffect({
  @override required final TargetFilter target,
  required final int delta,
  required final ModifierDuration duration,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// How often [delta] counts, if not once.
  final Per? per,

  /// What the cost becomes at that moment, as for [ModifyPowerEffect.value].
  final int? value,
}) extends TargetedEffect {
  /// This effect with [times] times [delta].
  ModifyCostEffect counted(int times) => ModifyCostEffect(
    target: target,
    delta: delta * times,
    duration: duration,
    maxTargets: maxTargets,
    minTargets: minTargets,
    allTargets: allTargets,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': value == null ? 'modifyCost' : 'setCost',
    'target': target.toJson(),
    if (value == null) 'delta': delta else 'cost': value,
    'duration': duration.name,
    ..._reach,
    if (per != null) 'per': per!.toJson(),
  };
}

/// K.O.s up to [maxTargets] Characters matching [target].
@immutable
final class const KoTargetEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'koTarget',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Returns up to [maxTargets] Characters matching [target] to owner's hand.
@immutable
final class const BounceToHandEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'bounceToHand',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Places up to [maxTargets] Characters matching [target] at bottom of deck.
@immutable
final class const BottomDeckEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'bottomDeck',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Rests up to [maxTargets] active cards matching [target].
@immutable
final class const RestTargetEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// Whether active Energy of the same player counts as a card, too. What
  /// [target] asks of a card does not matter for it.
  final bool orEnergy = false,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'restTarget',
    'target': target.toJson(),
    ..._reach,
    if (orEnergy) 'orEnergy': true,
  };
}

/// Rests [count] active Energy of [owner], or as many as there are. They are
/// all the same, so nobody chooses.
@immutable
final class const RestEnergyCardsEffect({
  @override required final int count,
  required final TargetOwner owner,

  /// Whether the player may rest more. Only the engine sets this, to pay a
  /// cost.
  final bool orMore = false,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  RestEnergyCardsEffect exactly(int count) =>
      RestEnergyCardsEffect(count: count, owner: owner);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'restEnergyCards',
    'owner': owner.name,
    'count': count,
    if (orMore) 'orMore': true,
    if (upTo) 'upTo': true,
  };
}

/// Sets up to [maxTargets] rested cards matching [target] to Active.
@immutable
final class const SetActiveEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'setActive',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Adds [count] Energy from the Energy Deck to the Cost Area.
@immutable
final class const AddEnergyEffect({
  @override required final int count,
  required final bool active,

  /// Who gets it, from their own Energy Deck.
  final TargetOwner owner = .self,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  AddEnergyEffect exactly(int count) =>
      AddEnergyEffect(count: count, active: active, owner: owner);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'addEnergy',
    'count': count,
    'active': active,
    if (owner != .self) 'owner': owner.name,
    if (upTo) 'upTo': true,
  };
}

/// Moves [count] rested Energy from Cost Area onto a matching target. With
/// [upTo], each target gets as much of it as the player wants.
@immutable
final class const AttachRestedEnergyEffect({
  required final TargetFilter target,

  /// How much each card gets, as long as there is some.
  @override required final int count,
  final int maxTargets = 1,

  /// Whether all of them get it. If there is too little, the player chooses.
  final bool allTargets = false,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  AttachRestedEnergyEffect exactly(int count) => AttachRestedEnergyEffect(
    target: target,
    count: count,
    maxTargets: maxTargets,
    allTargets: allTargets,
  );

  /// This effect for the card [targetId], which is chosen.
  AttachEnergyEffect to(String targetId) => AttachEnergyEffect(
    target: target,
    count: count,
    from: .restedEnergy,
    targetId: targetId,
    upTo: upTo,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'attachRestedEnergy',
    'target': target.toJson(),
    'count': count,
    if (maxTargets != 1) 'maxTargets': maxTargets,
    if (allTargets) 'allTargets': true,
    if (upTo) 'upTo': true,
  };
}

/// Attaches [count] Energy of [owner], or what there is of it, to one card that
/// matches [target]. The Energy is that of the card's player.
@immutable
final class const AttachEnergyEffect({
  required final TargetFilter target,
  @override required final int count,

  /// Which Energy: active, rested, or attached to other cards. If `null`,
  /// what is not attached: first rested Energy of the controller, or active
  /// Energy of the opponent.
  final Countable? from,
  final TargetOwner owner = .self,

  /// 1 if the player has to choose a card.
  final int minTargets = 0,

  /// The card that gets it, once that is chosen.
  final String? targetId,

  /// The card that gives one, once that is chosen.
  final String? sourceId,

  /// Whether the card got some of it before.
  final bool isRest = false,
  @override final bool upTo = false,
}) extends CountedEffect {
  factory AttachEnergyEffect._read(
    Map<String, Object?> json, {
    required int minTargets,
    bool upTo = false,
  }) => AttachEnergyEffect(
    target: TargetFilter.fromJson(_reqMap(json, 'target')),
    count: _reqInt(json, 'count'),
    from: switch (_optString(json, 'from')) {
      final String from => Countable.fromName(from),
      null => null,
    },
    owner: _optOwner(json),
    minTargets: minTargets,
    targetId: _optString(json, 'targetId'),
    sourceId: _optString(json, 'sourceId'),
    isRest: _optBool(json, 'isRest'),
    upTo: upTo,
  );

  /// All of it, so the player does not stop before that.
  @override
  AttachEnergyEffect exactly(int count) => AttachEnergyEffect(
    target: target,
    count: count,
    from: from,
    owner: owner,
    minTargets: 1,
    targetId: targetId,
    sourceId: sourceId,
    isRest: isRest,
  );

  /// This effect with [count] Energy for the card [targetId].
  AttachEnergyEffect to(
    String targetId, {
    int? count,
    String? sourceId,
    bool isRest = false,
  }) => AttachEnergyEffect(
    target: target,
    count: count ?? this.count,
    from: from,
    owner: owner,
    minTargets: minTargets,
    targetId: targetId,
    sourceId: sourceId,
    isRest: isRest || this.isRest,
    upTo: upTo,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'attachEnergy',
    'target': target.toJson(),
    'count': count,
    if (from != null) 'from': from!.name,
    if (owner != .self) 'owner': owner.name,
    if (minTargets > 0) 'minTargets': minTargets,
    if (targetId != null) 'targetId': targetId,
    if (sourceId != null) 'sourceId': sourceId,
    if (isRest) 'isRest': true,
    if (upTo) 'upTo': true,
  };
}

/// Turns the attack on the controller that is going on to a card that matches
/// [target], whatever can be attacked otherwise.
@immutable
final class const RedirectAttackEffect({
  @override required final TargetFilter target,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  int get maxTargets => 1;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'redirectAttack',
    'target': target.toJson(),
    if (minTargets > 0) 'minTargets': minTargets,
  };
}

/// Uses an Event that matches [target] without its cost, as if it was played.
@immutable
final class const ActivateEventEffect({
  @override required final TargetFilter target,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  int get maxTargets => 1;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'activateEvent',
    'target': target.toJson(),
    if (minTargets > 0) 'minTargets': minTargets,
  };
}

/// Looks at the top [lookCount] cards, lets the controller take up to
/// [maxPicks] that match [filter], and puts the others where [rest] says.
///
/// Without [lookCount] it is the whole deck, which is shuffled afterwards.
@immutable
final class const SearchTopDeckEffect({
  required final int? lookCount,
  required final TargetFilter filter,
  final int maxPicks = 1,

  /// Whether they come into play. If not, they go [to] another place.
  final bool play = false,

  /// The hand, the trash, or the top of Life.
  final CardDestination to = .hand,

  /// Whether both players see the cards that go to Life.
  final bool faceUp = false,

  /// The bottom or the top of the deck, either as the player wants, or the
  /// trash.
  final CardDestination rest = .deckBottom,

  /// Whether cards that come into play are rested.
  final bool rested = false,

  /// Whether the opponent sees all the cards, too.
  final bool reveal = false,

  /// Whether the cards in the trash that fit can be taken, too. Only to play
  /// them, and only with the whole deck.
  final bool orTrash = false,

  /// What follows if the player takes none of them.
  final List<EffectStep> ifNone = const [],
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': lookCount == null ? 'searchDeck' : 'searchTopDeck',
    'lookCount': ?lookCount,
    'filter': filter.toJson(),
    if (maxPicks != 1) 'maxPicks': maxPicks,
    if (play) 'to': 'play' else if (to != .hand) 'to': to.name,
    if (faceUp) 'faceUp': true,
    if (rest != .deckBottom) 'rest': rest.name,
    if (rested) 'rested': true,
    if (reveal) 'reveal': true,
    if (orTrash) 'orTrash': true,
    if (ifNone.isNotEmpty) 'ifNone': [for (final e in ifNone) e.toJson()],
  };
}

/// Shows the top card of the controller's deck to both players. If it matches
/// [filter], [effects] follow, and then it goes [to] another place.
///
/// With [life], it is the top Life card instead, and [effects] can say
/// [TargetFilter.chosen] about it. It stays there if they do nothing with it.
@immutable
final class const RevealTopDeckEffect({
  required final TargetFilter filter,
  final List<EffectStep> effects = const [],

  /// Where the card goes, or `null` if it stays on top.
  final CardDestination? to,

  /// Set by the engine once [effects] are done: the card to move.
  final String? revealedId,
  final bool life = false,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': life ? 'revealTopLife' : 'revealTopDeck',
    'filter': filter.toJson(),
    if (effects.isNotEmpty) 'effects': [for (final e in effects) e.toJson()],
    if (to != null) 'to': to!.name,
  };
}

/// The controller looks at the next cards of a pile and puts them back in the
/// order they want.
@immutable
final class const ArrangeCardsEffect({
  /// How many cards from the top. All of them if `null`; then they have only
  /// an order, and none goes to the bottom.
  final int? count,

  /// Whether it is about Life cards, not about the deck.
  final bool life = false,

  /// Whose pile it is. With [TargetOwner.any], the player says.
  final TargetOwner owner = .self,

  /// Whether no card can go to the bottom.
  final bool staysOnTop = false,

  /// Set by the engine after an effect has put [count] cards at the bottom of
  /// the deck: only their order is left, and [owner] says it.
  final bool atBottom = false,

  /// Whether the first card goes on top of the deck, and only the others stay
  /// Life cards.
  final bool firstToDeck = false,

  /// Set by the engine after an effect has put these cards on top of the deck,
  /// though they may also go to the bottom. Instead of [count], and not in the
  /// JSON.
  final List<String>? among,

  /// Whether the opponent of the controller arranges [among]. Not in the JSON.
  final bool byOpponent = false,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': !life
        ? 'arrangeTopDeck'
        : count == null
        ? 'arrangeLife'
        : 'arrangeTopLife',
    if (count != null) 'count': count,
    if (staysOnTop) 'to': 'deckTop',
    if (atBottom) 'atBottom': true,
    if (firstToDeck) 'firstToDeck': true,
    if (owner != .self) 'owner': owner.name,
  };
}

/// Trashes all Life cards of the controller that both players see.
@immutable
final class const TrashFaceUpLifeEffect() extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'trashFaceUpLife'};
}

/// Shows cards from the controller's hand to the opponent.
@immutable
final class const RevealFromHandEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'revealFromHand',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Returns [amount] Energy cards of [owner] to the Energy Deck. That player
/// chooses each: [active], [rested], or the ID of a card that has some.
@immutable
final class const ReturnEnergyEffect(
  final int amount, {

  final TargetOwner owner = .self,

  /// Whether only active ones count that are not attached.
  final bool activeOnly = false,

  /// Whether the player may return more.
  final bool orMore = false,

  /// How many the same effect has returned already. Counted by the engine.
  final int returned = 0,

  /// Whether it is so many that [owner] has no more than their opponent then,
  /// whatever [amount] says.
  final bool downToOpponent = false,

  /// See [ReturnEnergyCost.detaches].
  final bool detaches = false,
}) extends EffectStep {
  static const active = 'energy_active';
  static const rested = 'energy_rested';

  @override
  Map<String, Object?> toJson() => {
    'kind': detaches ? 'detachEnergy' : 'returnEnergy',
    if (downToOpponent) 'downTo': 'opponent' else 'amount': amount,
    if (owner != .self) 'owner': owner.name,
    if (activeOnly) 'activeOnly': true,
    if (orMore) 'orMore': true,
  };
}

/// Trashes [count] cards from the top of [targetOwner]'s Life Area.
@immutable
final class const TrashTopLifeEffect({
  required final TargetOwner targetOwner,
  @override required final int count,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  TrashTopLifeEffect exactly(int count) =>
      TrashTopLifeEffect(targetOwner: targetOwner, count: count);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'trashTopLife',
    'targetOwner': targetOwner.name,
    'count': count,
    if (upTo) 'upTo': true,
  };
}

/// Trashes cards until [owner] has only [count] left: Life from the top, or
/// cards from the hand, which that player chooses.
@immutable
final class const TrashDownToEffect(
  final int count, {
  required final bool life,
  final TargetOwner owner = .self,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': life ? 'trashLifeDownTo' : 'discardDownTo',
    'count': count,
    if (owner != .self) 'owner': owner.name,
  };
}

/// Adds [count] cards from the top of the controller's deck to their Life Area.
@immutable
final class const RecoverLifeFromDeckEffect(
  @override final int count, {
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  RecoverLifeFromDeckEffect exactly(int count) =>
      RecoverLifeFromDeckEffect(count);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'recoverLife',
    'count': count,
    if (upTo) 'upTo': true,
  };
}

/// K.O.s every Character matching [target] simultaneously (respects steadfast).
@immutable
final class const KoAllEffect({required final TargetFilter target})
    extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'koAll', 'target': target.toJson()};
}

/// Grants [keyword] to up to [maxTargets] cards matching [target] for [duration].
@immutable
final class const GrantKeywordEffect({
  @override required final TargetFilter target,
  required final CardKeyword keyword,
  required final ModifierDuration duration,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// Against which cards `battleProof` helps, against effects of which cards
  /// `koProof` does, or which ones `cannotAttack` is about, if not all.
  final TargetFilter? against,

  /// What `moreAttributes` adds.
  final CardAttribute? attribute,

  /// How much, for a keyword that is [CardKeyword.isCounted].
  final int? count,

  /// What `givenAbility` gives.
  final CardAbility? ability,

  /// Whether rested Energy of the same player counts as a card, too.
  final bool orEnergy = false,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'grantKeyword',
    'target': target.toJson(),
    'keyword': keyword.name,
    'duration': duration.name,
    ..._reach,
    if (against != null) 'against': against!.toJson(),
    'attribute': ?attribute?.name,
    'count': ?count,
    'ability': ?ability?.toJson(),
    if (orEnergy) 'orEnergy': true,
  };
}

/// Returns up to [maxTargets] cards matching [target] from Trash to hand.
@immutable
final class const ReturnFromTrashEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'returnFromTrash',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Plays a Character from Trash with effective cost at most [maxCost].
@immutable
final class const PlayFromTrashEffect({
  required final int maxCost,
  final String? requiredTrait,
  final CardColor? requiredColor,
}) extends EffectStep {
  /// The same as the more general effect, which the engine carries out.
  PlayCardEffect get asPlayCard => PlayCardEffect(
    target: TargetFilter(
      owner: .self,
      zone: .trash,
      cardTypes: const {.character},
      maxCost: maxCost,
      requiredTrait: requiredTrait,
      requiredColor: requiredColor,
    ),
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'playFromTrash',
    'maxCost': maxCost,
    if (requiredTrait != null) 'requiredTrait': requiredTrait,
    if (requiredColor != null) 'requiredColor': requiredColor!.name,
  };
}

/// Draws [drawCount] cards, then prompts to trash [trashCount] cards from hand.
@immutable
final class const DrawThenTrashEffect({
  required final int drawCount,
  required final int trashCount,

  /// How often [drawCount] and [trashCount] count, if not once.
  final Per? per,
}) extends EffectStep {
  /// This effect with [times] times the cards.
  DrawThenTrashEffect counted(int times) => DrawThenTrashEffect(
    drawCount: drawCount * times,
    trashCount: trashCount * times,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'drawThenTrash',
    'drawCount': drawCount,
    'trashCount': trashCount,
    'per': ?per?.toJson(),
  };
}
