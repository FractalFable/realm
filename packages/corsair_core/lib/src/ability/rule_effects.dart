part of '../ability.dart';

/// Turns [count] rested Energy active.
@immutable
final class const SetEnergyActiveEffect(
  @override final int count, {
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  SetEnergyActiveEffect exactly(int count) => SetEnergyActiveEffect(count);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'setEnergyActive',
    'count': count,
    if (upTo) 'upTo': true,
  };
}

/// Does [effects] if all [conditions] hold at that point, and [otherwise] if
/// not.
@immutable
final class const ConditionalEffect({
  required final List<AbilityCondition> conditions,
  required final List<EffectStep> effects,
  final List<EffectStep> otherwise = const [],
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'conditional',
    'conditions': [for (final c in conditions) c.toJson()],
    'effects': [for (final e in effects) e.toJson()],
    if (otherwise.isNotEmpty)
      'otherwise': [for (final e in otherwise) e.toJson()],
  };
}

/// Uses the abilities with [trigger] of the same card once this one is done,
/// such as the main effect of an Event whose life trigger says so.
@immutable
final class const UseAbilityEffect(final AbilityTrigger trigger)
    extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'useAbility',
    'trigger': trigger.name,
  };
}

/// Draws [count] cards from the controller's deck.
@immutable
final class const DrawCardsEffect(
  @override final int count, {

  /// Draws that many for each card that the ability reacts to.
  final bool perTriggerCard = false,

  /// Draws until there are that many cards in hand, whatever [count] says.
  final int? upToHand,

  /// Who draws.
  final TargetOwner owner = .self,

  /// How often [count] counts, if not once.
  final Per? per,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  DrawCardsEffect exactly(int count) => DrawCardsEffect(count, owner: owner);

  /// This effect with [times] times [count].
  DrawCardsEffect counted(int times) =>
      DrawCardsEffect(count * times, owner: owner);

  /// How many cards that are for someone with [hand] cards.
  int countWith(int hand) => switch (upToHand) {
    final wanted? => max(0, wanted - hand),
    null => count,
  };

  @override
  Map<String, Object?> toJson() => {
    'kind': 'draw',
    if (upToHand == null) 'count': count,
    if (perTriggerCard) 'perTriggerCard': true,
    if (upToHand != null) 'upToHand': upToHand,
    if (owner != .self) 'owner': owner.name,
    'per': ?per?.toJson(),
    if (upTo) 'upTo': true,
  };
}

/// How often an amount counts: once for every [every] of something.
@immutable
class const Per({
  /// What is counted, unless there is a [filter].
  final Countable? of,

  /// Whose, for [of].
  final TargetOwner owner = .self,

  /// Counts the cards that match.
  final TargetFilter? filter,
  final int every = 1,

  /// What is counted if only the engine knows it, while the ability goes on.
  final Known? known,

  /// How often, once that is known.
  final int? times,
}) {
  /// Decodes a [Per] from JSON.
  factory Per.fromJson(Map<String, Object?> json) {
    if (_optInt(json, 'times') case final times?) {
      return Per(times: times);
    }
    if (Known.values.asNameMap()[json['of']] case final known?) {
      if (json['filter'] != null || json['owner'] != null) {
        throw ArgumentError.value(json, 'per', 'Only takes "every" as well.');
      }
      return Per(known: known, every: _optInt(json, 'every') ?? 1);
    }
    final of = switch (_optString(json, 'of')) {
      final of? => Countable.fromName(of),
      null => null,
    };
    final filter = switch (json['filter']) {
      null => null,
      final filter => TargetFilter.fromJson(_asMap(filter, 'filter')),
    };
    if ((of == null) == (filter == null) ||
        filter != null && json['owner'] != null) {
      throw ArgumentError.value(
        json,
        'per',
        'Needs "of", with an "owner"?, or a "filter".',
      );
    }
    return Per(
      of: of,
      owner: _optOwner(json),
      filter: filter,
      every: _optInt(json, 'every') ?? 1,
    );
  }

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    if (of != null) 'of': of!.name,
    'of': ?known?.name,
    if (times != null) 'times': times,
    if (owner != .self) 'owner': owner.name,
    if (filter != null) 'filter': filter!.toJson(),
    if (every != 1) 'every': every,
  };
}

/// Numbers that come up while an ability goes on.
enum Known {
  /// With how many cards its cost with `orMore` was paid.
  paid,

  /// What the cards cost that [TargetFilter.chosen] is about.
  chosenCost,

  /// How many cards the step before has moved, K.O.'d, or drawn.
  moved,

  /// How much Energy is attached to the card that an effect changes. Each card
  /// has its own number.
  attachedToTarget,
}

/// Gives up to [maxTargets] cards matching [target] another printed power.
/// If several do that to a card, the highest one counts.
@immutable
final class const SetBasePowerEffect({
  @override required final TargetFilter target,
  required final int power,
  required final ModifierDuration duration,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// If there is one, [power] is what the card that fits has at that moment,
  /// or the strongest of those that fit.
  final TargetFilter? sameAs,

  /// Whether that is its base power, before anything adds to it.
  final bool ofBase = false,
}) extends TargetedEffect {
  /// This effect with that [power].
  SetBasePowerEffect at(int power) => SetBasePowerEffect(
    target: target,
    power: power,
    duration: duration,
    maxTargets: maxTargets,
    minTargets: minTargets,
    allTargets: allTargets,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'setBasePower',
    'target': target.toJson(),
    if (sameAs == null) 'power': power,
    'duration': duration.name,
    ..._reach,
    if (sameAs != null) ofBase ? 'sameBaseAs' : 'sameAs': sameAs!.toJson(),
  };
}

/// What an empty deck means for its player.
enum EmptyDeck {
  /// They lose as soon as the last card is gone.
  losesAtOnce,

  /// They lose when they have to draw and cannot.
  losesOnDraw,

  /// They lose if it is empty at the end of any turn.
  losesAtEndOfTurn,

  /// They win as soon as the last card is gone.
  wins,

  /// Nothing.
  nothing;

  /// Parses an [EmptyDeck] from its wire [name].
  static EmptyDeck fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'rule', 'Unknown EmptyDeck.'));
}

/// What a [ForbidEffect] is about.
enum Forbidden {
  play,
  block,

  /// What the player cannot do with their own effects.
  draw,
  lifeToHand,
  setEnergyActive;

  /// Whether it is about effects, and not about cards.
  bool get isOfEffects => this != .play && this != .block;
}

/// Keeps a player from doing something with the cards that match [filter],
/// also with those that come later.
@immutable
final class const ForbidEffect(
  final Forbidden what, {
  required final ModifierDuration duration,

  /// Which cards it is about, or `null` if [what] is about effects. Those are
  /// the effects of the player with this one.
  final TargetFilter? filter,

  /// Only effects of cards of these types, if there are any.
  final Set<CardType> cardTypes = const {},

  /// Whether cards from other places than the hand can still be played.
  final bool fromHand = false,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': switch (what) {
      .play => 'forbidPlay',
      .block => 'forbidBlock',
      _ => 'forbidEffect',
    },
    if (what.isOfEffects) 'what': what.name,
    'filter': ?filter?.toJson(),
    'duration': duration.name,
    if (cardTypes.isNotEmpty) 'cardTypes': [for (final t in cardTypes) t.name],
    if (fromHand) 'fromHand': true,
  };
}

/// The controller names a cost, and [owner] shows the top card of their deck. If
/// it has that cost, [effects] follow. The card stays there.
@immutable
final class const GuessTopDeckEffect({
  required final TargetOwner owner,
  required final List<EffectStep> effects,

  /// Set by the engine once the player has named it.
  final int? cost,
}) extends EffectStep {
  /// This effect once [cost] is named.
  GuessTopDeckEffect guessing(int cost) =>
      GuessTopDeckEffect(owner: owner, effects: effects, cost: cost);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'guessTopDeck',
    'owner': owner.name,
    'effects': [for (final e in effects) e.toJson()],
    'cost': ?cost,
  };
}

/// Adds [delta] to the Counter of the cards that match [target], in the hand of
/// their player. For an ability that is always on.
@immutable
final class const ModifyCounterEffect({
  required final TargetFilter target,
  final int delta = 0,

  /// What the Counter is instead of the printed one, before any [delta].
  final int? value,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'modifyCounter',
    'target': target.toJson(),
    if (delta != 0) 'delta': delta,
    'value': ?value,
  };
}

/// Gives the card more [names], everywhere and always. For an ability that is
/// always on.
@immutable
final class const AlsoNamedEffect(final List<String> names)
    extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'alsoNamed', 'names': names};
}

/// Lets a deck have as many copies of the card as fit. For an ability that is
/// always on.
@immutable
final class const AnyNumberInDeckEffect() extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'anyNumberInDeck'};
}

/// Something that is true of a card, or of the deck of a Leader, at all times.
/// For an ability that is always on, without conditions.
sealed class const CardRuleEffect() extends EffectStep;

/// Lets the deck of a Leader have only cards that match [filter] as they are
/// printed, or only others if [without].
@immutable
final class const DeckLimitEffect(
  final TargetFilter filter, {
  final bool without = false,
}) extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'deckLimit',
    'filter': filter.toJson(),
    if (without) 'without': true,
  };
}

/// Gives the player of a Leader [size] Energy cards for the whole match.
@immutable
final class const EnergyDeckEffect(final int size) extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'energyDeck', 'size': size};
}

/// What an empty deck means for the player of a Leader.
@immutable
final class const EmptyDeckEffect(final EmptyDeck rule) extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'emptyDeck', 'rule': rule.name};
}

/// Puts face-up Life cards that would go to the player's hand [to] another
/// place.
@immutable
final class const FaceUpLifeEffect(final CardDestination to)
    extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'faceUpLife', 'to': to.name};
}

/// Deals [count] damage to [owner], as an attack on their Leader would. They
/// lose without Life, and can use the life triggers of what they lose.
@immutable
final class const DealDamageEffect({
  required final TargetOwner owner,
  final int count = 1,

  /// Set by the engine once nothing can replace it any more.
  final bool isCertain = false,
}) extends EffectStep {
  /// This damage, or what is left of it, once nothing replaces it.
  DealDamageEffect certain([int? count]) => DealDamageEffect(
    owner: owner,
    count: count ?? this.count,
    isCertain: true,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'dealDamage',
    'owner': owner.name,
    'count': count,
    if (isCertain) 'isCertain': true,
  };
}

/// Shows the hand of [owner] to both players, or [count] cards of it at random.
/// If one of those fits [filter], [effects] follow.
@immutable
final class const RevealHandEffect({
  required final TargetOwner owner,
  final int? count,
  final TargetFilter? filter,
  final List<EffectStep> effects = const [],
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'revealHand',
    'owner': owner.name,
    'count': ?count,
    'filter': ?filter?.toJson(),
    if (effects.isNotEmpty) 'effects': [for (final e in effects) e.toJson()],
  };
}

/// Gives a card that fits [first] and another one that fits [second] the base
/// power of each other. The player can decline. As always, the highest base
/// power that something gives a card is the one that counts.
@immutable
final class const SwapBasePowerEffect({
  required final TargetFilter first,
  required final TargetFilter second,
  required final ModifierDuration duration,

  /// Set by the engine once the first card is chosen.
  final String? firstId,
}) extends TargetedEffect {
  /// This effect once the first card is chosen.
  SwapBasePowerEffect from(String id) => SwapBasePowerEffect(
    first: first,
    second: second,
    duration: duration,
    firstId: id,
  );

  @override
  TargetFilter get target => firstId == null ? first : second;
  @override
  int get maxTargets => 1;
  @override
  int get minTargets => firstId == null ? 0 : 1;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'swapBasePower',
    'targets': [first.toJson(), second.toJson()],
    'duration': duration.name,
    'firstId': ?firstId,
  };
}

/// When a [PutOffEffect] happens.
enum LaterMoment {
  /// After the abilities for the end of this turn.
  atEndOfTurn,

  /// After the abilities for the end of this battle. Never without one.
  atEndOfBattle,

  /// When the opponent of the controller can act in a turn of theirs again.
  atOpponentsMain;

  /// The effect that has [name] as its kind.
  static LaterMoment fromName(String name) => values.byName(name);
}

/// Does [effects] later, at the moment [at].
@immutable
final class const PutOffEffect(
  final List<EffectStep> effects, {
  final LaterMoment at = .atEndOfTurn,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': at.name,
    'effects': [for (final e in effects) e.toJson()],
  };
}

/// The opponent does [effects], and is meant by "self" in them. They choose, and
/// what they do is not an effect that the controller could be asked about.
@immutable
final class const OpponentDoesEffect(final List<EffectStep> effects)
    extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'opponentDoes',
    'effects': [for (final e in effects) e.toJson()],
  };
}

/// Shows a card from the controller's hand and uses its life trigger. It stays
/// in the hand, unless the trigger says something else.
@immutable
final class const UseLifeTriggerEffect({
  @override required final TargetFilter target,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  int get maxTargets => 1;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'useLifeTrigger',
    'target': target.toJson(),
    if (minTargets != 0) 'minTargets': minTargets,
  };
}

/// [steps] of a life trigger whose card is in the hand and not in the trash.
List<EffectStep> asFromHand(List<EffectStep> steps) => [
  for (final step in steps)
    _rewritten(
      step,
      (json) => json['onlySelf'] == true && json['zone'] == 'trash'
          ? {...json, 'zone': 'hand'}
          : json,
    ),
];

/// The controller wins the match at once.
@immutable
final class const WinMatchEffect() extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'winMatch'};
}

/// The controller takes the turn after this one, too. In a turn of the opponent
/// that is so anyway, and nothing changes.
@immutable
final class const ExtraTurnEffect() extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'extraTurn'};
}
