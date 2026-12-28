import 'package:corsair_catalog/src/statistics/card_statistics.dart';
import 'package:corsair_catalog/src/statistics/statistics_labels.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_test/flutter_test.dart';

CardDefinition card(
  String id, {
  Set<CardColor> colors = const {CardColor.red},
  Set<CardKeyword> keywords = const {},
  List<Map<String, Object?>> abilities = const [],
}) => CardDefinition(
  id: id,
  name: 'Deckhand',
  type: .character,
  colors: colors,
  cost: 1,
  power: 1000,
  keywords: keywords,
  abilities: [for (final json in abilities) CardAbility.fromJson(json)],
);

const Map<String, Object?> draw = {'kind': 'draw', 'count': 1};
const Map<String, Object?> theirCharacter = {
  'owner': 'opponent',
  'zone': 'character',
};

Map<String, Object?> onPlay(
  List<Map<String, Object?>> effects, [
  Map<String, Object?> more = const {},
]) => {'id': 'a', 'trigger': 'onPlay', 'effects': effects, ...more};

Map<K, int> counts<K>(List<Tally<K>> tallies) => {
  for (final (:what, :cards) in tallies) what: cards.length,
};

void main() {
  test('counts a card once, whatever it repeats and however often printed', () {
    final stats = CardStatistics([
      card(
        'T-001',
        abilities: [
          onPlay([draw, draw]),
        ],
      ),
      card(
        'T-001_p1',
        abilities: [
          onPlay([draw]),
        ],
      ),
      card('T-002'),
    ]);
    expect([for (final c in stats.cards) c.id], ['T-001', 'T-002']);
    expect(counts(stats.effects), {EffectKind.draw: 1});
    expect(stats.withoutEffect.single.id, 'T-002');
  });

  test('finds effects and conditions inside other effects', () {
    final stats = CardStatistics([
      card(
        'T-001',
        abilities: [
          onPlay([
            {
              'kind': 'conditional',
              'conditions': [
                {'kind': 'lifeAtMost', 'count': 2},
              ],
              'effects': [
                {
                  'kind': 'mayDo',
                  'effects': [draw],
                },
              ],
            },
          ]),
        ],
      ),
    ]);
    expect(counts(stats.effects), {EffectKind.draw: 1});
    expect(counts(stats.conditions), {ConditionKind.life: 1});
    // What only holds others together is no part.
    expect(CardStatistics.partsOf(stats.cards.single), 2);
  });

  test('tells more power from less, and a gift from a hindrance', () {
    Set<EffectKind> kinds(Map<String, Object?> json) =>
        effectKindsOf(EffectStep.fromJson(json));
    Map<String, Object?> power(int delta) => {
      'kind': 'modifyPower',
      'target': theirCharacter,
      'delta': delta,
      'duration': 'thisTurn',
    };
    Map<String, Object?> keyword(String keyword) => {
      'kind': 'grantKeyword',
      'target': theirCharacter,
      'keyword': keyword,
      'duration': 'thisTurn',
    };
    Map<String, Object?> move(String zone, String to) => {
      'kind': 'moveCards',
      'target': {'owner': 'self', 'zone': zone},
      'to': to,
    };
    expect(kinds(power(1000)), {EffectKind.raisePower});
    expect(kinds(power(-1000)), {EffectKind.lowerPower});
    expect(kinds(keyword('rush')), {EffectKind.giveKeyword});
    expect(kinds(keyword('cannotAttack')), {EffectKind.restrict});
    expect(kinds(keyword('silenced')), {EffectKind.silence});
    expect(kinds(move('hand', 'trash')), {EffectKind.discard});
    expect(kinds(move('trash', 'hand')), {EffectKind.takeFromTrash});
    expect(kinds(move('character', 'hand')), {EffectKind.returnToHand});
    expect(kinds(move('life', 'hand')), {EffectKind.takeLife});
    expect(kinds(move('hand', 'lifeTop')), {EffectKind.gainLife});
  });

  test('counts costs, both triggers, and keywords that are had or given', () {
    final stats = CardStatistics([
      card('T-001', keywords: {CardKeyword.rush}),
      card(
        'T-002',
        abilities: [
          onPlay(
            [
              {
                'kind': 'grantKeyword',
                'target': {'owner': 'self', 'zone': 'character'},
                'keyword': 'rush',
                'duration': 'thisTurn',
              },
            ],
            {
              'orTrigger': 'whenAttacking',
              'energyRequired': 1,
              'costs': [
                {'kind': 'restSelf'},
                {'kind': 'trashFromHand', 'count': 1},
              ],
            },
          ),
        ],
      ),
    ]);
    expect(counts(stats.keywords), {CardKeyword.rush: 2});
    expect(counts(stats.triggers), {
      AbilityTrigger.onPlay: 1,
      AbilityTrigger.whenAttacking: 1,
    });
    expect(counts(stats.costs), {CostKind.restSelf: 1, CostKind.discard: 1});
    expect(counts(stats.conditions), {ConditionKind.attachedEnergy: 1});
  });

  test('knows what a color has more often than others', () {
    final stats = CardStatistics([
      for (var i = 0; i < 6; i++)
        card(
          'R-00$i',
          abilities: [
            onPlay([draw]),
          ],
        ),
      for (var i = 0; i < 6; i++) card('B-00$i', colors: {CardColor.blue}),
    ]);
    final strengths = stats.strengths();
    expect(strengths[CardColor.red]!.single.effect, EffectKind.draw);
    expect(strengths[CardColor.red]!.single.times, 2);
    expect(strengths[CardColor.blue], isEmpty);
    expect(stats.strengths(minCards: 7)[CardColor.red], isEmpty);
  });

  test('has a different text for each thing that it counts', () {
    const labels = StatisticsLabels(GameWords());
    void differ<K>(List<K> values, String Function(K value) labelOf) =>
        expect({for (final v in values) labelOf(v)}, hasLength(values.length));
    differ(EffectKind.values, labels.effect);
    differ(AbilityTrigger.values, labels.trigger);
    differ(CostKind.values, labels.cost);
    differ(ConditionKind.values, labels.condition);
  });
}
