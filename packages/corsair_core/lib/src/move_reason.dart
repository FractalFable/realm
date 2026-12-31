import 'card_catalog.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'match_rules.dart';

/// What speaks for [action] of [seat] in [state], in a sentence or two for
/// somebody who still learns the game. `null` if there is nothing plain to say.
///
/// It is worked out from the rules and the numbers on the table, so it is true
/// whoever proposes the move. It tells nothing that [seat] does not see, and
/// names no card: the move beside it already does.
String? reasonFor(
  CardCatalog catalog,
  GameState state,
  GameAction action,
  PlayerSeat seat,
) => _Reasons(catalog, state, seat).of(action);

class _Reasons {
  _Reasons(this.catalog, this.state, this.seat);

  final CardCatalog catalog;
  final GameState state;
  final PlayerSeat seat;

  late final _words = catalog.words;

  /// A card that costs no more can be played in the first turns.
  static const _cheap = 3;

  /// So many of them make a hand worth keeping.
  static const _enoughCheap = 2;

  PlayerBoardState get _own => state.boardOf(seat);
  PlayerBoardState get _theirs => state.boardOf(seat.opponent);

  String? of(GameAction action) => switch (action) {
    MulliganAction(:final keepHand) => _hand(keeps: keepHand),
    AttachEnergyAction() => _attach(action),
    PlayCardAction() => _play(action),
    ActivateAbilityAction() => _activate(action),
    DeclareAttackAction() => _attack(action),
    DeclareBlockerAction(:final blockerInstanceId?) => _block(
      blockerInstanceId,
    ),
    DeclareBlockerAction() || PassCounterStepAction() => _letThrough(),
    PlayCounterCardAction(:final handInstanceId) => _counter(handInstanceId),
    EndMainPhaseAction() => _end(),
    _ => null,
  };

  int _power(PlayerSeat owner, CardInstance card) =>
      state.effectivePower(owner, card, catalog);

  CardInstance? _inHand(String id) =>
      _own.hand.where((card) => card.instanceId == id).firstOrNull;

  /// The Counter that stops an attack which is ahead by [lead]. Counters come in
  /// thousands, and an attack with as much power still hits.
  static int _needed(int lead) => (lead ~/ 1000 + 1) * 1000;

  /// `null` if the hand speaks against it.
  String? _hand({required bool keeps}) {
    final cheap = _own.hand.where((card) {
      final def = catalog.of(card);
      return def.type == .character && (def.cost ?? 0) <= _cheap;
    }).length;
    if (keeps != cheap >= _enoughCheap) return null;
    final cards = switch (cheap) {
      0 => 'no ${_words.character}',
      1 => 'only 1 ${_words.character}',
      _ => '$cheap ${_words.characters}',
    };
    return 'It has $cards for the first turns, with a cost of $_cheap or less.';
  }

  String? _attach(AttachEnergyAction action) {
    final found = state.findInPlay(action.targetInstanceId);
    if (found == null) return null;
    final (owner, card) = found;
    final had = card.attachedEnergy;
    final has = had + action.amount;
    if (catalog
        .of(card)
        .abilities
        .any(
          (ability) =>
              ability.energyRequired > had && ability.energyRequired <= has,
        )) {
      return 'That switches on an ability that needs $has ${_words.energy}.';
    }
    final before = _power(owner, card);
    final after = before + action.amount * catalog.rules.attachedPower;
    final leader = _power(seat.opponent, _theirs.leader);
    if (after == before) return null;
    if (!state.canAttack(card, catalog) ||
        !state.canBeAttacked(_theirs.leader, catalog, attacker: card) ||
        after < leader) {
      return 'That makes $after power for this turn.';
    }
    return before < leader
        ? 'With $after power, it reaches the $leader of their ${_words.leader}.'
        : 'With $after power, they need +${_needed(after - leader)} to stop it '
              'at their ${_words.leader}.';
  }

  String? _play(PlayCardAction action) {
    final card = _inHand(action.handInstanceId);
    if (card == null) return null;
    final def = catalog.of(card);
    final price =
        'It costs ${state.playCost(seat, card, catalog)} of your '
        '${_own.activeEnergy} ${_words.energy}';
    bool has(CardKeyword keyword) =>
        state.hasKeywordWhereItIs(card, keyword, catalog);
    final use = switch (def.type) {
      .event => 'works at once, and then goes to the ${_words.trash}',
      .stage => 'stays to help you',
      _ when has(.rush) => 'can attack at once',
      _ when has(.blocker) => 'can block attacks for you',
      _
          when def.abilitiesFor(.onPlay).isNotEmpty &&
              !state.losesOnPlay(seat, def, catalog) =>
        'does something right when you play it',
      _ when catalog.rules.attacksWhenPlayed => 'can attack at once',
      _ => 'can attack from your next turn on',
    };
    return action.trashCharacterInstanceId == null
        ? '$price and $use.'
        : '$price and $use. Your row is full, so another one makes room.';
  }

  String? _activate(ActivateAbilityAction action) {
    final ability = [
      for (final (_, card) in [
        state.findInPlay(action.sourceInstanceId),
      ].nonNulls)
        ...catalog.of(card).abilities,
    ].where((ability) => ability.id == action.abilityId).firstOrNull;
    return ability != null && ability.oncePerTurn
        ? 'You can use it once in each of your turns.'
        : null;
  }

  String? _attack(DeclareAttackAction action) {
    final attacker = state.findInPlay(action.attackerInstanceId)?.$2;
    final target = state.findInPlay(action.targetInstanceId)?.$2;
    if (attacker == null || target == null) return null;
    final power = _power(seat, attacker);
    final against = _power(seat.opponent, target);
    if (power < against) {
      return catalog.of(attacker).abilitiesFor(.whenAttacking).isEmpty
          ? null
          : '$power does not reach $against, but attacking starts its ability.';
    }
    final stop = 'They need +${_needed(power - against)} to stop it.';
    if (catalog.of(target).type != .leader) {
      return state.isBattleProofAgainst(target, seat, attacker, catalog)
          ? null
          : '$power beats $against, so it goes to the ${_words.trash}. $stop';
    }
    final life = _theirs.life.length;
    if (life == 0) {
      return '$power beats $against, and they have no ${_words.life} left: a '
          'hit wins. $stop';
    }
    final hits = state.hasKeyword(attacker, .doubleAttack, catalog) ? 2 : 1;
    return '$power beats $against, so it takes ${hits.clamp(1, life)} of their '
        '$life ${_words.life}. $stop';
  }

  /// The two sides of the battle that is going on, with their power.
  ({CardInstance attacker, int attack, CardInstance target, int defense})?
  get _battle {
    final battle = state.battle;
    if (battle == null || battle.defenderSeat != seat) return null;
    final attacker = state.findInPlay(battle.attackerInstanceId);
    final target = state.findInPlay(battle.targetInstanceId);
    if (attacker == null || target == null) return null;
    return (
      attacker: attacker.$2,
      attack: _power(attacker.$1, attacker.$2),
      target: target.$2,
      defense: _power(target.$1, target.$2),
    );
  }

  String? _block(String blockerId) {
    final battle = _battle;
    final blocker = state.findInPlay(blockerId)?.$2;
    if (battle == null || blocker == null) return null;
    final power = _power(seat, blocker);
    return power > battle.attack
        ? 'It has $power against ${battle.attack}, so it stops the attack.'
        : state.isBattleProofAgainst(
            blocker,
            seat.opponent,
            battle.attacker,
            catalog,
          )
        ? 'It takes the hit instead, and this battle can not beat it.'
        : 'It takes the hit instead. With $power against ${battle.attack}, it '
              'is lost unless you counter.';
  }

  String? _counter(String cardId) {
    final battle = _battle;
    final card = _inHand(cardId);
    if (battle == null || card == null) return null;
    final counter = state.counterOf(card, catalog);
    if (counter == 0) return null;
    final total = battle.defense + counter;
    return total > battle.attack
        ? '+$counter makes $total against ${battle.attack}, so the attack '
              'fails.'
        : '+$counter makes $total against ${battle.attack}. You still need '
              '+${_needed(battle.attack - total)}.';
  }

  /// Why not to defend any more.
  String? _letThrough() {
    final battle = _battle;
    if (battle == null) return null;
    if (battle.defense > battle.attack) {
      return 'You have ${battle.defense} against ${battle.attack}, so the '
          'attack already fails.';
    }
    if (catalog.of(battle.target).type != .leader) {
      if (state.isBattleProof(battle.target, catalog)) {
        return 'This battle can not beat it, so you need no cards for it.';
      }
      return 'You lose this one, but you keep the cards in your hand.';
    }
    final life = _own.life.length;
    final hits = state.hasKeyword(battle.attacker, .doubleAttack, catalog)
        ? 2
        : 1;
    if (life < hits) return null;
    final left = 'You still have ${life - hits} ${_words.life} after this hit';
    return state.hasKeyword(battle.attacker, .banish, catalog)
        ? '$left.'
        : '$left, and what you lose goes to your hand.';
  }

  String? _end() {
    final hasEvent = _own.hand.any((card) {
      final def = catalog.of(card);
      return def.type == .event &&
          def.abilitiesFor(.counter).isNotEmpty &&
          state.playCost(seat, card, catalog) <= _own.activeEnergy;
    });
    if (hasEvent) {
      return 'Your unused ${_words.energy} can pay for an ${_words.event} that '
          'defends you in their turn.';
    }
    return _own.characters.any((card) => state.canBlock(card, catalog))
        ? 'Your ${_words.keyword(.blocker)} stays ready for their turn.'
        : null;
  }
}
