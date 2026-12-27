import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

typedef _Json = Map<String, Object?>;

/// The built-in rules, after [change].
GameRules _rules([void Function(_Json json)? change]) {
  final json = jsonDecode(builtInRulesJson) as _Json;
  change?.call(json);
  return GameRules.fromJson(json);
}

_Json _in(_Json json, List<String> path) =>
    path.fold(json, (at, name) => at[name]! as _Json);

void main() {
  test('the built-in game is a rules file like any other', () {
    final rules = GameRules.builtIn;
    expect((rules.minDeckSize, rules.maxDeckSize, rules.copies), (50, 50, 4));
    expect(rules.turn.phases.keys, [
      'refresh',
      'draw',
      'energy',
      'main',
      'end',
    ]);
    expect(rules.turn.phases['main']!.actions, {
      RulesAction.play,
      RulesAction.attach,
      RulesAction.activate,
      RulesAction.attack,
    });
    expect(rules.attack.start, 'declare');
  });

  test('nothing gets lost when rules are written and read again', () {
    expect(_rules().toJson(), jsonDecode(builtInRulesJson));

    void change(_Json json) {
      _in(json, ['deck'])['maxSize'] = 60;
      _in(json, ['setup'])['extraForSecond'] = 1;
      _in(json, ['energy'])['attachedPowerAlways'] = true;
      _in(json, ['life'])
        ..['amount'] = 3
        ..['lose'] = 'atZero';
      _in(json, ['combat'])
        ..['whenPlayed'] = true
        ..['weakerAttackerFalls'] = true;
      _in(json, ['turn', 'phases', 'main'])['next'] = [
        {
          'to': 'end',
          'when': [
            {'kind': 'turn', 'min': 3},
          ],
        },
        {'to': 'finish'},
      ];
      _in(json, ['turn', 'phases', 'end'])['auto'] = [
        {'do': 'discardDownTo', 'count': 7},
      ];
    }

    final changed = jsonDecode(builtInRulesJson) as _Json;
    change(changed);
    expect(_rules(change).toJson(), changed);
  });

  group('refuses', () {
    void refused(
      String what,
      String message,
      void Function(_Json json) change,
    ) => test(what, () {
      expect(
        () => _rules(change),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message.toString(),
            'message',
            contains(message),
          ),
        ),
      );
    });

    refused('a newer format', 'must be 1', (json) => json['format'] = 2);
    refused(
      'a field that it does not know',
      '"handLimit" of "setup" of the rules is not something',
      (json) => _in(json, ['setup'])['handLimit'] = 7,
    );
    refused(
      'a missing number',
      '"hand" of "setup" of the rules is missing',
      (json) => _in(json, ['setup']).remove('hand'),
    );
    refused(
      'a text in place of a number',
      'must be a whole number',
      (json) => _in(json, ['setup'])['hand'] = '5',
    );
    refused(
      'an unknown choice',
      'must be one of losesAtOnce, losesOnDraw, losesAtEndOfTurn, wins, nothing',
      (json) => _in(json, ['deck'])['empty'] = 'explodes',
    );
    refused(
      'a deck that ends before it starts',
      'must be at least 50',
      (json) => _in(json, ['deck'])['maxSize'] = 40,
    );
    refused(
      'an attack that can aim at nothing',
      '"targets" of "combat" of the rules is missing',
      (json) => _in(json, ['combat'])['targets'] = <Object?>[],
    );
    refused(
      'an unknown action',
      'has "dance"',
      (json) => _in(json, ['turn', 'phases', 'main'])['actions'] = ['dance'],
    );
    refused(
      'a block outside an attack',
      'outside an attack',
      (json) => _in(json, ['turn', 'phases', 'main'])['actions'] = ['block'],
    );
    refused(
      'damage outside an attack',
      'does not belong in a turn',
      (json) => _in(json, ['turn', 'phases', 'end'])['auto'] = [
        {'do': 'dealDamage'},
      ],
    );
    refused(
      'a trigger that no phase sets off',
      'cannot be set off by a phase',
      (json) => _in(json, ['turn', 'phases', 'end'])['auto'] = [
        {'do': 'trigger', 'trigger': 'onPlay'},
      ],
    );
    refused(
      'a start that is not there',
      'no phase "dawn"',
      (json) => _in(json, ['turn'])['start'] = 'dawn',
    );
    refused(
      'a way to a phase that is not there',
      'leads to "dusk"',
      (json) => _in(json, ['turn', 'phases', 'end'])['next'] = 'dusk',
    );
    refused(
      'a last exit that may not be open',
      'needs a last exit without "when"',
      (json) => _in(json, ['turn', 'phases', 'end'])['next'] = [
        {
          'to': 'finish',
          'when': [
            {'kind': 'yourTurn'},
          ],
        },
      ],
    );
    refused(
      'phases without a way to the end',
      'never leads to "finish"',
      (json) => _in(json, ['turn', 'phases', 'end'])['next'] = 'main',
    );
    refused(
      'a circle in which nobody acts',
      'leads back to itself',
      (json) => _in(json, ['turn', 'phases', 'draw'])['next'] = [
        {
          'to': 'refresh',
          'when': [
            {'kind': 'yourTurn'},
          ],
        },
        {'to': 'energy'},
      ],
    );
    refused(
      'a turn in which nobody acts',
      'without its player doing anything',
      (json) => _in(json, ['turn', 'phases', 'draw'])['next'] = 'end',
    );
    refused(
      'a deck that is too small for the first cards',
      'a player gets 63 cards',
      (json) {
        _in(json, ['setup'])['hand'] = 60;
        _in(json, ['life'])['amount'] = 3;
      },
    );
    refused(
      'a phase that a player can only leave to come back to it',
      'never leads to "finish" if no "when"',
      (json) => _in(json, ['turn', 'phases', 'main'])['next'] = [
        {
          'to': 'end',
          'when': [
            {'kind': 'opponentTurn'},
          ],
        },
        {'to': 'main'},
      ],
    );
    refused(
      'a block that follows itself, since it may be skipped',
      'leads back to itself',
      (json) => _in(json, ['attack', 'phases', 'block'])['next'] = [
        {
          'to': 'block',
          'when': [
            {'kind': 'yourTurn'},
          ],
        },
        {'to': 'damage'},
      ],
    );
    void condition(_Json json, Object? condition) =>
        _in(json, ['turn', 'phases', 'draw'])['auto'] = [
          {
            'do': 'draw',
            'count': 1,
            'when': [condition],
          },
        ];
    refused(
      'a misspelled field of a condition',
      '"mn" of a condition of a step of "draw"',
      (json) => condition(json, {'kind': 'turn', 'max': 5, 'mn': 2}),
    );
    refused(
      'a misspelled field deep in a condition',
      '"conditions.filter.nmes" of a condition',
      (json) => condition(json, {
        'kind': 'anyOf',
        'conditions': [
          {
            'kind': 'matching',
            'filter': {'owner': 'self', 'zone': 'leader', 'nmes': <Object?>[]},
          },
        ],
      }),
    );
    refused(
      'a condition with a wrong value, and says where',
      'in a condition of a step of "draw"',
      (json) => condition(json, {'kind': 'turn', 'min': '2'}),
    );
    refused(
      'an unknown condition, and says where',
      'in a condition of a step of "draw"',
      (json) => condition(json, {'kind': 'moonlight'}),
    );
  });
}
