import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  CardDefinition card(
    String id, {
    List<String> traits = const [],
    List<CardAbility> abilities = const [],
  }) => CardDefinition(
    id: id,
    name: 'Card $id',
    type: .character,
    colors: const {.red},
    cost: 1,
    power: 1000,
    traits: traits,
    abilities: abilities,
  );

  CardAbility helps(String trait, {TargetOwner owner = .self}) => CardAbility(
    id: 'help',
    trigger: .onPlay,
    effects: [
      ModifyPowerEffect(
        target: TargetFilter(
          owner: owner,
          zone: .character,
          requiredTrait: trait,
        ),
        delta: 1000,
        duration: .thisTurn,
      ),
    ],
  );

  final captain = card('T-1', traits: ['Pirate'], abilities: [helps('Cook')]);

  test('links go both ways, and more of them count more', () {
    final fit = CardFit([captain]);
    final helped = fit.of(card('T-2', traits: ['Cook']));
    final helper = fit.of(card('T-3', abilities: [helps('Pirate')]));
    final both = fit.of(
      card('T-4', traits: ['Cook'], abilities: [helps('Pirate')]),
    );
    expect(helped, 0.5);
    expect(helper, 0.5);
    expect(both, greaterThan(helped));
    expect(both, lessThan(1));
  });

  test('a condition about a trait is a link, too', () {
    final needs = card(
      'T-7',
      abilities: [
        const CardAbility(
          id: 'if',
          trigger: .onPlay,
          conditions: [ControlsTraitCondition(trait: 'Pirate')],
          effects: [DrawCardsEffect(1)],
        ),
      ],
    );
    expect(CardFit([captain]).of(needs), 0.5);
  });

  test(
    'the same trait alone, or an effect against the opponent, is no link',
    () {
      final fit = CardFit([captain]);
      expect(fit.of(card('T-5', traits: ['Pirate'])), 0);
      expect(
        fit.of(card('T-6', abilities: [helps('Pirate', owner: .opponent)])),
        0,
      );
    },
  );
}
