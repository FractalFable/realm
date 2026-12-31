import 'ability.dart';
import 'card_catalog.dart';

/// Whether nothing that [card] says can ever happen in a deck of [leader],
/// because all of it asks for a Leader with another type, name, color, or
/// attribute.
///
/// A card with a part that works, such as a keyword, a Counter effect, or a
/// life trigger, is not dead, and neither is one that says nothing at all. Its
/// power and its printed Counter are no effects: a Character of which only
/// those are left is dead, too.
///
/// Whatever often changes in a match, such as the power of the Leader, counts as
/// possible. Attributes count as printed, though an effect could add one.
bool isDeadWith(CardDefinition card, CardDefinition leader) {
  if (card.keywords.isNotEmpty || card.isUnfinished) {
    return false;
  }
  final needs = _LeaderNeeds(card, leader);
  // Another name does nothing by itself. A replacement may only have a cost.
  final abilities = card.abilities.where(
    (a) =>
        a.effects.isEmpty ||
        a.effects.any((effect) => effect is! AlsoNamedEffect),
  );
  return abilities.isNotEmpty && abilities.every(needs.isDead);
}

class const _LeaderNeeds(
  final CardDefinition card,
  final CardDefinition leader,
) {
  bool isDead(CardAbility ability) =>
      _neverStarts(ability) ||
      ability.conditions.any(_neverHolds) ||
      ability.costs.any(_isNeverPaid) ||
      ability.effects.isNotEmpty && _doNothing(ability.effects);

  bool _neverStarts(CardAbility ability) =>
      _reachesNothing(ability.watch) &&
      (ability.orTrigger == null || _reachesNothing(ability.orWatch));

  /// Whether [filter] is only about the player's own Leader, and [leader] is
  /// not such a one.
  bool _reachesNothing(TargetFilter? filter) =>
      filter != null &&
      filter.owner == .self &&
      filter.zones.every((zone) => zone == .leader) &&
      !_couldFit(filter);

  bool _couldFit(TargetFilter filter) =>
      leader.fits(filter) &&
      (filter.anyOf.isEmpty || filter.anyOf.any(_couldFit));

  bool _neverHolds(AbilityCondition condition) => switch (condition) {
    MatchingCardsCondition(:final filter, :final min) =>
      (min ?? 0) > 0 && _reachesNothing(filter),
    OnlyMatchingCondition(:final filter) => _reachesNothing(filter),
    AnyOfCondition(:final conditions) => conditions.every(_neverHolds),
    _ => false,
  };

  bool _isNeverPaid(AbilityCost cost) => switch (cost) {
    CardsCost(:final target, :final orEnergy) =>
      !orEnergy && _reachesNothing(target),
    AttachEnergyCost(:final step) => _reachesNothing(step.target),
    _ => false,
  };

  bool _doNothing(List<EffectStep> steps) => steps.every(_doesNothing);

  bool _doesNothing(EffectStep step) => switch (step) {
    ConditionalEffect(:final conditions, :final effects, :final otherwise) =>
      (conditions.any(_neverHolds) || _doNothing(effects)) &&
          _doNothing(otherwise),
    ChooseOneEffect(:final options) => options.every(
      (option) => _doNothing(option.effects),
    ),
    MayDoEffect(:final effects, :final otherwise) =>
      _doNothing(effects) && _doNothing(otherwise),
    PutOffEffect(:final effects) => _doNothing(effects),
    WithTargetEffect(:final target, :final effects) =>
      _reachesNothing(target) || _doNothing(effects),
    UseAbilityEffect(:final trigger) =>
      card
          .abilitiesFor(trigger)
          .every(
            // Two that use each other would go on forever.
            (a) => !a.effects.any((e) => e is UseAbilityEffect) && isDead(a),
          ),
    AttachEnergyEffect(:final target) ||
    AttachRestedEnergyEffect(:final target) ||
    TargetedEffect(:final target) => _reachesNothing(target),
    _ => false,
  };
}
