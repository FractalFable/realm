import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

/// Abilities that cost nothing and may be used any number of times in a turn.
void main() {
  Map<String, Object?> free(String id, List<Map<String, Object?>> effects) =>
      card(id, effects: effects, ability: {'trigger': 'activateMain'});

  final match = SmallMatch([
    free('ONCE', [
      {'kind': 'setEnergyActive', 'count': 1},
      {
        'kind': 'forbidEffect',
        'what': 'setEnergyActive',
        'duration': 'thisTurn',
        'cardTypes': ['character'],
      },
    ]),
    free('TIDY', [
      {'kind': 'setEnergyActive', 'count': 2},
    ]),
    free('PICK', [
      {
        'kind': 'chooseOne',
        'options': [
          {
            'label': 'Energy',
            'effects': [
              {'kind': 'setEnergyActive', 'count': 1},
            ],
          },
          {
            'label': 'Card',
            'effects': [
              {'kind': 'draw', 'count': 1},
            ],
          },
        ],
      },
    ]),
    card(
      'LURE',
      ability: {
        'trigger': 'activateMain',
        'costs': [
          {'kind': 'restEnergy', 'amount': 1},
          {'kind': 'turnLife', 'count': 1, 'faceUp': true},
        ],
      },
      effects: [
        {
          'kind': 'playCard',
          'target': {'owner': 'self', 'zone': 'hand', 'requiredTrait': 'Rare'},
        },
      ],
    ),
    card(
      'SHOW',
      ability: {
        'trigger': 'activateMain',
        'costs': [
          {'kind': 'turnLife', 'count': 1, 'faceUp': true},
        ],
      },
      effects: [
        {
          'kind': 'conditional',
          'conditions': [
            {'kind': 'count', 'of': 'faceUpLife', 'min': 1},
          ],
          'effects': [
            {'kind': 'draw', 'count': 1},
          ],
        },
      ],
    ),
    card(
      'FISH',
      more: {
        'traits': ['Rare'],
      },
    ),
  ]);

  /// Whether a bot may use the ability now.
  bool tries(GameState state) =>
      SoloBot(match.catalog)
          .withoutVoid(match.engine.legalActions(state, .p1), state, .p1)
          .any((action) => action is ActivateAbilityAction);

  /// Whether a bot without rules of thumb may use the ability now.
  bool triesFreely(GameState state) =>
      SoloBot(match.catalog)
          .freeMoves(match.engine.legalActions(state, .p1), state, .p1)
          .any((action) => action is ActivateAbilityAction);

  test('no bot uses a free ability when it does nothing more', () {
    final ready = match.state(mine: ['ONCE']);
    expect(tries(ready), isTrue);
    final used = match.use(ready, 'once');
    expect(used.p1.restedEnergy, 1);
    expect(match.canUse(used, 'once'), isTrue);
    expect(tries(used), isFalse);
    expect(triesFreely(ready), isTrue);
    expect(triesFreely(used), isFalse);

    final tidy = match.state(mine: ['TIDY']);
    expect(tries(tidy), isTrue);
    final done = match.use(tidy, 'tidy');
    expect(done.p1.restedEnergy, 0);
    expect(tries(done), isFalse);
  });

  test('an ability is still used for its second option', () {
    final state = match.state(mine: ['PICK']);
    expect(
      tries(
        state.withBoard(
          .p1,
          state.p1.copyWith(
            restedEnergy: 0,
            activeEnergy: state.p1.activeEnergy + state.p1.restedEnergy,
          ),
        ),
      ),
      isTrue,
    );
  });

  test('no bot turns Life for a card that it does not have', () {
    final without = match.state(mine: ['LURE'], hand: ['PLAIN']);
    expect(match.canUse(without, 'lure'), isTrue);
    expect(tries(without), isFalse);
    // It has a cost, so it comes to an end, and the network learns the rest.
    expect(triesFreely(without), isTrue);
    expect(tries(match.state(mine: ['LURE'], hand: ['FISH'])), isTrue);
    // To turn it is what makes this one draw.
    expect(tries(match.state(mine: ['SHOW'])), isTrue);
  });
}
