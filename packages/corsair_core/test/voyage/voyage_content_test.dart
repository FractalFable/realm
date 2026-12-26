import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final starter = buildStarterPackManifest();

  /// A pack of the starter cards with [voyage], as from a file.
  CardPackManifest parse(Map<String, Object?> voyage) => CardPackManifest.parse(
    jsonEncode({...starter.toJson(), 'voyage': voyage}),
  );

  Map<String, Object?> valid() => {
    'pool': ['EX01-001', 'ex01-002', 'EX01-003'],
    'leaders': ['EX01-001'],
    'cards': [
      {
        'id': 'ZZ-1',
        'name': 'Too Much',
        'type': 'character',
        'colors': ['red'],
        'cost': 1,
        'power': 9000,
      },
    ],
    'upgrades': {
      'EX01-002': [
        {'id': 'eyes', 'name': 'Eyes', 'text': '+3000 power.', 'power': 3000},
      ],
    },
    'treasures': [
      {
        'id': 'gem',
        'name': 'Gem',
        'text': '+1 Life and 1 Energy.',
        'isRare': true,
        'extraEnergy': 1,
        'leader': {'life': 1},
        'cards': {'power': 1000},
        'matcher': {'type': 'character', 'maxCost': 2},
      },
    ],
    'opponents': [
      {
        'id': 'one',
        'name': 'One',
        'leaderId': 'ex01-015',
        'kind': 'boss',
        'sea': 2,
        'treasures': ['gem'],
        'deck': [
          {'cardId': 'EX01-016', 'count': 40},
          {'cardId': 'ZZ-1', 'count': 4},
        ],
      },
    ],
    'encounters': [
      {
        'id': 'door',
        'title': 'Door',
        'text': 'Open it?',
        'choices': [
          {'label': 'Yes', 'lives': -1, 'treasures': 1},
          {'label': 'No'},
        ],
      },
    ],
  };

  test('reads everything, and passes it on unchanged', () {
    final pack = parse(valid());
    final voyage = pack.voyage!;
    expect(voyage.pool, {'EX01-001', 'EX01-002', 'EX01-003'});
    expect(voyage.cards.single.power, 9000);
    expect(voyage.upgrades['EX01-002']!.single.power, 3000);
    final gem = voyage.treasures.single;
    expect(gem.leader!.life, 1);
    expect(gem.leader!.id, 'gem');
    expect(gem.leader!.text, '+1 Life and 1 Energy.');
    expect(gem.matcher.maxCost, 2);
    final boss = voyage.opponents.single;
    expect((boss.kind, boss.sea), (FightKind.boss, 2));
    expect(boss.deck!.last.count, 4);
    expect(voyage.encounters.single.choices.first.lives, -1);

    // As the server hands it to the app.
    final again = CardPackManifest.parse(jsonEncode(pack.toJson()));
    expect(again.voyage!.toJson(), valid());
    expect(again.voyage!.treasures.single.name, 'Gem');
  });

  test('a pack without voyages stays as it was', () {
    expect(starter.voyage, isNull);
    expect(starter.toJson(), isNot(contains('voyage')));
  });

  test('says where a mistake is', () {
    /// [valid] with [value] at [path]; an index at the end of a list adds it.
    void refuses(List<Object> path, Object? value, String message) {
      final json = jsonDecode(jsonEncode(valid()));
      Object? at = json;
      for (final step in path.take(path.length - 1)) {
        at = step is int ? (at! as List)[step] : (at! as Map)[step];
      }
      switch (at) {
        case final List<Object?> list when path.last == list.length:
          list.add(value);
        case final List<Object?> list:
          list[path.last as int] = value;
        case final Map<String, Object?> map:
          map[path.last as String] = value;
      }
      expect(
        () => parse(json as Map<String, Object?>),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains(message),
          ),
        ),
        reason: message,
      );
    }

    refuses(['trasures'], <Object>[], 'unknown key "trasures"');
    refuses(
      ['treasures', 0, 'powr'],
      1,
      'voyage.treasures[0]: unknown key "powr"',
    );
    refuses(
      ['treasures', 0, 'leader', 'power'],
      'a lot',
      'voyage.treasures[0].leader: "power"',
    );
    refuses(['treasures', 0, 'extraCards'], 9, 'from 0 to 3');
    refuses(['treasures', 0, 'id'], 'Gem!', 'an ID of small');
    refuses(
      ['treasures', 1],
      {'id': 'gem', 'name': 'Gem', 'text': 'Again.'},
      'twice',
    );
    refuses(['cards', 0, 'type'], 'boat', 'voyage.cards[0]');
    refuses(['cards', 0, 'id'], 'EX01-002', 'also a normal');
    refuses(['pool', 0], 'NO-1', 'no card NO-1');
    refuses(['leaders', 0], 'EX01-002', 'no Leader EX01-002');
    refuses(['upgrades', 'EX01-002', 0, 'id'], 'power', 'taken already');
    refuses(['upgrades', 'EX01-002', 0, 'id'], 'gem', 'taken already');
    refuses(
      ['upgrades', 'EX01-002', 0, 'keywords'],
      ['fast'],
      'voyage.upgrades.EX01-002[0]: "keywords"',
    );
    refuses(['opponents', 0, 'kind'], 'king', 'one of fight');
    refuses(['opponents', 0, 'sea'], 4, 'from 1 to 3');
    refuses(['opponents', 0, 'treasures'], ['ring'], 'no treasure ring');
    refuses(['opponents', 0, 'deck', 0, 'count'], 4, '40 cards');
    refuses(
      ['opponents', 0, 'deck', 1, 'cardId'],
      'EX01-001',
      'cannot be in a deck',
    );
    refuses(['encounters', 0, 'choices', 1, 'gold'], -5, 'has to be free');
  });
}
