import 'package:corsair_core/src/lethal_math.dart';
import 'package:test/test.dart';

LethalPlan? _plan(
  List<LethalAttacker> attackers, {
  int energy = 0,
  int life = 0,
  int blockers = 0,
  int cards = 2,
  List<int> counters = const [0, 0, 0, 0, 0, 1000, 1000, 1000, 1000, 1000],
}) => LethalMath(
  leaderPower: 5000,
  life: life,
  blockers: blockers,
  cards: cards,
  counters: counters,
  attachedPower: 1000,
  tieHits: true,
).planOf(attackers, energy);

const _a = LethalAttacker('a', power: 5000);
const _b = LethalAttacker('b', power: 5000);

void main() {
  test('a single attack wins unless a Counter is in the hand', () {
    // Two cards of ten, of which five have no Counter.
    expect(_plan([_a])!.chance, closeTo(5 / 10 * 4 / 9, 1e-9));
    // One Energy more, and both have to have one.
    final plan = _plan([_a], energy: 1)!;
    expect(plan.chance, closeTo(1 - 5 / 10 * 4 / 9, 1e-9));
    expect(plan.energy, {'a': 1});
    expect(_plan([_a], energy: 2)!.chance, closeTo(1, 1e-9));
    expect(_plan([_a], cards: 0)!.chance, 1);
  });

  test('Counters of different sizes add up exactly', () {
    // Stopping it takes more than 1500, so 1500 and 1000 together, but neither alone.
    double chanceWith(List<int> counters) => _plan([
      const LethalAttacker('a', power: 6500),
    ], counters: counters)!.chance;
    expect(chanceWith([1500, 1000]), closeTo(0, 1e-9));
    expect(chanceWith([1500, 0]), closeTo(1, 1e-9));
    expect(chanceWith([1500, 1000, 0]), closeTo(2 / 3, 1e-9));
  });

  test('each Life takes one attack more', () {
    expect(_plan([_a], life: 1), isNull);
    expect(_plan([_a, _b], life: 1), isNotNull);
    expect(_plan([_a, _b], life: 2), isNull);
  });

  test('a double attack takes two Life, but does not win with the last', () {
    const double = LethalAttacker('d', power: 5000, damage: 2);
    expect(_plan([double], life: 1), isNull);
    expect(_plan([double, _a], life: 2), isNotNull);
    expect(_plan([double, _a], life: 3), isNull);
  });

  test('a Blocker stops one attack, but not every one', () {
    const sure = LethalAttacker('s', power: 5000, isBlockable: false);
    expect(_plan([_a], blockers: 1), isNull);
    expect(_plan([_a, _b], blockers: 1), isNotNull);
    expect(_plan([sure], blockers: 1), isNotNull);
  });

  test('Energy goes where the opponent would save most', () {
    // Both must hit. The cheaper one to stop decides.
    const strong = LethalAttacker('b', power: 7000);
    final plan = _plan([_a, strong], life: 1, energy: 2)!;
    expect(plan.energy, {'a': 2, 'b': 0});
    // Too weak to hit without its share.
    const weak = LethalAttacker('w', power: 3000);
    expect(_plan([weak], energy: 1), isNull);
    expect(_plan([weak], energy: 2)!.energy, {'w': 2});
  });
}
