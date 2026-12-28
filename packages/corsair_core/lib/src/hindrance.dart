import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'ability.dart';
import 'card_catalog.dart';
import 'game_state.dart';
import 'match_rules.dart';

/// What the player of a card loses when an effect of the opponent rests it, or
/// gives it a keyword that hinders it, on the scale of power.
///
/// That depends on what the card could still do, and on whether the effect
/// lasts until then. A Character whose only ability was used when it was
/// played loses nothing with its abilities, no matter how strong it is.
@immutable
class const Hindrance(
  final GameState state,
  final CardCatalog catalog,

  /// The player of the card.
  final PlayerSeat owner,
) {
  /// The loss of [card] by [effect], or `null` if this is not about such an
  /// effect. [staysRested] tells that the card also stays rested in the next
  /// refresh.
  int? lossOf(
    CardInstance card,
    EffectStep effect, {
    bool staysRested = false,
  }) => switch (effect) {
    RestTargetEffect() when card.rested => _nothing,
    RestTargetEffect() =>
      (_isTheirTurn && state.canBlock(card, catalog) ? _block : 0) +
          _blockOf(card) +
          _exposed(card) +
          (staysRested || _canAttackNow(card) ? _attackOf(card) : 0),
    GrantKeywordEffect(:final keyword, :final duration) => switch (keyword) {
      .silenced => _abilitiesOf(card, duration),
      .cannotAttack => _attackWithin(card, duration),
      .cannotBlock => _blockOf(card),
      .cannotBeRested => _blockOf(card) + _attackWithin(card, duration),
      _ => null,
    },
    _ => null,
  };

  static const _block = 6000;

  /// Below every loss, for an effect that does not even change the card.
  static const _nothing = -1000;

  bool get _isTheirTurn => state.activePlayer == owner;

  /// Whether an effect of [duration] is still there when the player of the card
  /// can attack.
  bool _reachesTheirTurn(ModifierDuration duration) =>
      _isTheirTurn || duration != .thisTurn && duration != .thisBattle;

  bool _canAttackNow(CardInstance card) =>
      _isTheirTurn && state.canAttack(card, catalog);

  /// Whether the opponent of [owner] is attacking or still can.
  bool get _isUnderAttack {
    if (_isTheirTurn) {
      return false;
    }
    final board = state.boardOf(owner.opponent);
    return state.battle != null ||
        [
          board.leader,
          ...board.characters,
        ].any((card) => state.canAttack(card, catalog));
  }

  /// What it is worth that [card] could block in this turn.
  int _blockOf(CardInstance card) =>
      _isUnderAttack && state.canBlock(card, catalog) ? _block : 0;

  /// What it is worth to attack [card] once it is rested. What is rested in
  /// the turn of its player is still so in the next one, when all of the
  /// opponent's cards are active again.
  int _exposed(CardInstance card) {
    if (catalog.require(card.cardId).type != .character) {
      return 0;
    }
    final power = state.effectivePower(owner, card, catalog);
    final board = state.boardOf(owner.opponent);
    final isBeatable = [board.leader, ...board.characters].any(
      (foe) =>
          (_isTheirTurn || state.canAttack(foe, catalog)) &&
          state.effectivePower(owner.opponent, foe, catalog) >=
              power + (catalog.rules.tieHits ? 0 : 1),
    );
    return isBeatable
        ? 1000 + power ~/ 4 + state.effectiveCost(card, catalog) * 600
        : 0;
  }

  int _attackWithin(CardInstance card, ModifierDuration duration) =>
      state.hasKeyword(card, .cannotAttack, catalog) ||
          !_reachesTheirTurn(duration) ||
          _isTheirTurn &&
              (duration == .thisTurn || duration == .thisBattle) &&
              !_canAttackNow(card)
      ? 0
      : _attackOf(card);

  /// What an attack of [card] is worth.
  int _attackOf(CardInstance card) {
    if (state.hasKeyword(card, .cannotAttack, catalog)) {
      return 0;
    }
    final power = state.effectivePower(owner, card, catalog);
    final foe = owner.opponent;
    final target = state.effectivePower(
      foe,
      state.boardOf(foe).leader,
      catalog,
    );
    return power ~/ (power < target ? 4 : 1) +
        _keywordsOf(state, card, lasts: true, isUnderAttack: false);
  }

  /// What [card] loses with its printed keywords and abilities.
  int _abilitiesOf(CardInstance card, ModifierDuration duration) {
    if (state.hasKeyword(card, .silenced, catalog)) {
      return 0;
    }
    final lasts = _reachesTheirTurn(duration);
    final isUnderAttack = _isUnderAttack;
    // What always holds shows best by how the table looks without it.
    final after = state.copyWith(
      keywordModifiers: [
        ...state.keywordModifiers,
        KeywordModifier(
          targetInstanceId: card.instanceId,
          keyword: .silenced,
          duration: duration,
          sourceSeat: owner.opponent,
        ),
      ],
    );
    int tableIn(GameState state) {
      var sum = 0;
      for (final seat in PlayerSeat.values) {
        final board = state.boardOf(seat);
        final sign = seat == owner ? 1 : -1;
        for (final one in [board.leader, ...board.characters]) {
          sum += sign * state.effectivePower(seat, one, catalog);
          if (seat == owner) {
            sum += _keywordsOf(
              state,
              one,
              lasts: lasts,
              isUnderAttack: isUnderAttack,
            );
          }
        }
      }
      return sum;
    }

    int worthOf(AbilityTrigger trigger) => switch (trigger) {
      .onKO => _isTheirTurn && !lasts ? 0 : 2500,
      .onOpponentAttack || .onAttacked => isUnderAttack ? 2500 : 0,
      .insteadOfKo || .insteadOfLeaving || .insteadOfDamage => 2500,
      .onBlock => isUnderAttack && state.canBlock(card, catalog) ? 1500 : 0,
      .activateMain => lasts ? 3000 : 0,
      .whenAttacking ||
      .onAttackDamage ||
      .onBattleKo ||
      .endOfTurn ||
      .yourTurnAura => lasts ? 2500 : 0,
      // It was used, never will be from there, or counts above.
      .onPlay || .counter || .lifeTrigger || .onGameStart || .continuous => 0,
      _ => 800,
    };

    var loss = tableIn(state) - tableIn(after);
    for (final ability in catalog.require(card.cardId).abilities) {
      loss += [
        ability.trigger,
        ?ability.orTrigger,
      ].map(worthOf).reduce(math.max);
    }
    return math.max(0, loss);
  }

  /// What the keywords of [card] are worth. Some help only in attacks of its
  /// player, for which the effect must [lasts] long enough.
  int _keywordsOf(
    GameState state,
    CardInstance card, {
    required bool lasts,
    required bool isUnderAttack,
  }) {
    var sum = isUnderAttack && state.canBlock(card, catalog) ? _block : 0;
    for (final MapEntry(key: keyword, :value) in _worth.entries) {
      if (catalog.keywordsInUse.contains(keyword) &&
          (lasts || !_attacking.contains(keyword)) &&
          state.hasKeyword(card, keyword, catalog)) {
        sum += value;
      }
    }
    return sum;
  }

  static const _attacking = <CardKeyword>{
    .doubleAttack,
    .banish,
    .evasive,
    .attacksActive,
    .cannotAttack,
  };

  static const _worth = <CardKeyword, int>{
    .doubleAttack: 4000,
    .banish: 3000,
    .evasive: 2800,
    .attacksActive: 1200,
    .steadfast: 1800,
    .battleProof: 2000,
    .effectProof: 1500,
    .koProof: 1000,
    .restProof: 500,
    .drawsAttacks: 2000,
    .cannotAttack: -5000,
  };
}
