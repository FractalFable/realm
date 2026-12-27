import 'dart:math';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'game_state.dart';
import 'match_rules.dart';

/// A card that can attack the opponent's Leader.
@immutable
class const LethalAttacker(
  final String instanceId, {
  required final int power,

  /// Life that a hit takes.
  final int damage = 1,

  /// Whether a Blocker can stop it.
  final bool isBlockable = true,
});

/// How likely a player is to win with the attacks of one turn, and how.
@immutable
class const LethalPlan(
  final double chance,

  /// Energy that each attacker needs, by its instance ID. Those that are not
  /// in it do not attack the Leader.
  final Map<String, int> energy,
);

/// Works out whether attacks can win now, for the strongest attackers together. The player under attack stops as many
/// as they must, with Blockers and with Counters from the hand.
///
/// It is a bit pessimistic for the attacker: no Counter is wasted, and what
/// Life triggers do is left out.
class LethalMath({
  required final int leaderPower,
  required final int life,
  required final int blockers,

  /// Cards that can give a Counter: the hand, and what comes from Life.
  required final int cards,

  /// The Counter of each card that may be among [cards], also 0.
  required final List<int> counters,

  /// Power for each Energy on a card.
  required final int attachedPower,
  required final bool tieHits,
}) {
  /// The Counter that a card must at least give to stop [power], in whole
  /// [_unit]s, or 0 if the attack fails without one.
  int _costOf(int power) {
    final lead = power - leaderPower + (tieHits ? 1 : 0);
    return lead <= 0 ? 0 : (lead / _unit).ceil() * _unit;
  }

  /// What all Counters are a multiple of, so that there is little to add up.
  late final int _unit = max(
    1,
    counters.fold(0, (unit, counter) => unit.gcd(counter)),
  );

  /// The best way to share [energy] out between [attackers], or `null` if even
  /// an opponent without any Counter would survive.
  LethalPlan? planOf(List<LethalAttacker> attackers, int energy) {
    // More would change nothing on a table of normal size.
    final strongest =
        ([...attackers]..sort((a, b) {
              final byPower = b.power.compareTo(a.power);
              return byPower != 0
                  ? byPower
                  : a.instanceId.compareTo(b.instanceId);
            }))
            .take(8)
            .toList();
    LethalPlan? best;
    for (var count = 1; count <= strongest.length; count++) {
      final some = strongest.sublist(0, count);
      if (!_wins([for (final attacker in some) attacker.damage]) ||
          count <= blockers && some.every((attacker) => attacker.isBlockable)) {
        continue;
      }
      final given = List<int>.filled(count, 0);
      int costOf(int i) => _costOf(some[i].power + given[i] * attachedPower);
      if (attachedPower > 0) {
        for (var left = energy; left > 0; left--) {
          // The one that is cheapest to stop decides.
          var weakest = 0;
          for (var i = 1; i < count; i++) {
            if (costOf(i) < costOf(weakest) ||
                costOf(i) == costOf(weakest) &&
                    some[i].power + given[i] * attachedPower <
                        some[weakest].power + given[weakest] * attachedPower) {
              weakest = i;
            }
          }
          given[weakest]++;
        }
      }
      final need = _cheapestDefense(some, [
        for (var i = 0; i < count; i++) costOf(i),
      ]);
      if (need == null || need == 0) {
        continue;
      }
      final chance = _chanceOfLess(need);
      if (best == null || chance > best.chance) {
        best = LethalPlan(chance, {
          for (final (i, attacker) in some.indexed)
            attacker.instanceId: given[i],
        });
      }
    }
    return best;
  }

  /// Whether hits with [damage] are the end: one more has to hit than takes the
  /// last Life.
  bool _wins(List<int> damage) =>
      damage.isNotEmpty &&
      damage.fold(0, (sum, d) => sum + d) - damage.reduce(min) >= life;

  /// The least Counter with which the opponent survives [attackers], or `null`
  /// if nothing they have is needed.
  int? _cheapestDefense(List<LethalAttacker> attackers, List<int> costs) {
    int? least;
    for (var stopped = 0; stopped < 1 << attackers.length; stopped++) {
      final hits = <int>[];
      final blockable = <int>[];
      var need = 0;
      for (final (i, attacker) in attackers.indexed) {
        if (costs[i] == 0) {
          continue;
        }
        if (stopped & 1 << i == 0) {
          hits.add(attacker.damage);
        } else {
          need += costs[i];
          if (attacker.isBlockable) {
            blockable.add(costs[i]);
          }
        }
      }
      if (_wins(hits)) {
        continue;
      }
      blockable.sort((a, b) => b - a);
      need -= blockable.take(blockers).fold(0, (sum, cost) => sum + cost);
      if (least == null || need < least) {
        least = need;
      }
    }
    return least;
  }

  /// How likely [cards] random ones of [counters] give less than [need].
  double _chanceOfLess(int need) {
    final drawn = min(cards, counters.length);
    // How likely it is that so many cards are drawn and give so much, for each
    // sum below [need]. What gives nothing changes the first only.
    final sums = need ~/ _unit + 1;
    var chances = Float64List((drawn + 1) * sums)..[0] = 1;
    for (final (seen, counter) in counters.indexed) {
      final left = counters.length - seen;
      final steps = counter ~/ _unit;
      final next = Float64List(chances.length);
      for (var taken = 0; taken <= min(seen, drawn); taken++) {
        final take = min(1, (drawn - taken) / left);
        for (var sum = 0; sum * _unit < need; sum++) {
          final chance = chances[taken * sums + sum];
          if (chance == 0) {
            continue;
          }
          next[taken * sums + sum] += chance * (1 - take);
          if (take > 0 && (sum + steps) * _unit < need) {
            next[(taken + 1) * sums + sum + steps] += chance * take;
          }
        }
      }
      chances = next;
    }
    return chances.sublist(drawn * sums).fold(0, (sum, chance) => sum + chance);
  }
}

/// The cards of [seat] that can attack the opponent's Leader in this turn.
List<LethalAttacker> lethalAttackersOf(
  GameState state,
  PlayerSeat seat,
  CardCatalog catalog,
) {
  final board = state.boardOf(seat);
  final target = state.boardOf(seat.opponent).leader;
  return [
    for (final card in [board.leader, ...board.characters])
      if (state.canAttack(card, catalog) &&
          state.canBeAttacked(target, catalog, attacker: card))
        LethalAttacker(
          card.instanceId,
          power: state.effectivePower(seat, card, catalog),
          damage: state.hasKeyword(card, .doubleAttack, catalog) ? 2 : 1,
          isBlockable: !state.hasKeyword(card, .evasive, catalog),
        ),
  ];
}
