import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);
  final today = DateTime.utc(2027, 1, 2);

  GameFormat standard({
    Set<String> banned = const {},
    List<(String, String)> pairs = const [],
    List<FormatRotation> rotations = const [],
  }) => GameFormat(
    id: 'standard',
    name: 'Standard',
    bannedBaseIds: banned,
    bannedPairs: pairs,
    rotations: rotations,
  );

  List<String> problems(GameFormat format, [DeckList? deck]) => [
    for (final issue in validateDeck(deck ?? red, catalog, format: format))
      '${issue.code.name} ${issue.cardId}: ${issue.message}',
  ];

  String nameOf(String id) => catalog.require(id).nameWithId;

  test('a rotation begins by itself on its day, and takes the next away', () {
    final format = standard(
      rotations: [
        FormatRotation(
          from: DateTime.utc(2028, 4),
          baseIds: {'EX01-001', 'EX01-003'},
        ),
        FormatRotation(from: DateTime.utc(2027, 4), baseIds: {'EX01-002'}),
      ],
    );
    expect(problems(format.on(today)), isEmpty);
    expect(problems(format.on(DateTime.utc(2027, 3, 31, 23, 59))), isEmpty);
    final april = format.on(DateTime.utc(2027, 4));
    expect(
      problems(april).single,
      'rotatedCard EX01-002: ${nameOf('EX01-002')} is too old for Standard: '
      'its block has rotated out.',
    );
    expect(catalog.maxCopiesFor('EX01-002', format: april), 0);
    // The same moment, as a clock in another time zone says it.
    expect(format.on(DateTime.utc(2027, 4).toLocal()), same(april));
    expect(
      problems(format.on(DateTime.utc(2030))).map((text) => text.split(':')[0]),
      ['rotatedCard EX01-001', 'rotatedCard EX01-003'],
    );
    expect(april.on(DateTime.utc(2030)), same(april));
  });

  test('a card that is forbidden and old is called forbidden', () {
    final format = standard(
      banned: {'EX01-002'},
      rotations: [
        FormatRotation(from: DateTime.utc(2026, 4), baseIds: {'EX01-002'}),
      ],
    ).on(today);
    expect(problems(format), [
      'bannedCard EX01-002: ${nameOf('EX01-002')} is forbidden in Standard.',
    ]);
  });

  test('two cards of a forbidden pair may not be in one deck', () {
    final format = standard(
      pairs: [
        ('EX01-001', 'EX01-004'),
        ('EX01-002', 'EX01-003'),
        ('EX01-005', 'EX01-016'),
      ],
    );
    String pair(String goes, String stays) =>
        'bannedPair $goes: ${nameOf(goes)} may not be in one deck with '
        '${nameOf(stays)} in Standard.';
    expect(problems(format), [
      pair('EX01-004', 'EX01-001'),
      pair('EX01-003', 'EX01-002'),
    ]);
    expect(validateDeck(red, catalog), isEmpty);
    // The Leader stays, whichever of the two is named first.
    expect(
      problems(standard(pairs: [('EX01-004', 'EX01-001')])).single,
      startsWith('bannedPair EX01-004'),
    );
  });

  test('decks that are made for a format have no forbidden pair', () async {
    final forge = DeckForge(catalog);
    final leader = catalog.require(red.leaderId);
    final start = DeckList(name: 'Idea', leaderId: leader.id, mainDeck: []);
    final free = forge.complete(start).mainDeck;
    final format = standard(
      pairs: [
        (leader.id, free[0].cardId),
        (free[1].cardId, free[2].cardId),
        (free[3].cardId, free[4].cardId),
      ],
    );
    final drafts = forge.drafts(
      start,
      models: [for (final starter in catalog.starterDecks) starter.deck],
      format: format,
    );
    for (final draft in drafts) {
      expect(problems(format, draft), isEmpty);
    }
    expect(
      forge.roomFor(start) - forge.roomFor(start, format: format),
      4 + 4 + 4,
    );
    final improver = DeckImprover(
      catalog: catalog,
      meta: [MetaDeck(deck: buildStarterDeck(.blue))],
      format: format,
      difficulty: .standard,
      effort: const ImproverEffort(
        rounds: 6,
        swapsPerRound: 6,
        pairsPerSwap: 4,
        finalPairs: 1,
      ),
    );
    await for (final step in improver.run(drafts.first)) {
      expect(problems(format, step.deck), isEmpty);
    }
  });

  test('of a forbidden pair, the card comes in that leaves enough others', () {
    final forge = DeckForge(catalog);
    final start = DeckList(name: 'Idea', leaderId: red.leaderId, mainDeck: []);
    final pool = forge.cardsFor(catalog.require(red.leaderId));
    for (final (one, many) in [(0, 1), (1, 0)]) {
      // 50 cards, but only without the single copy of the one.
      final owned = {
        for (final (i, card) in pool.take(14).indexed)
          card.baseCardId: i == one
              ? 1
              : i == 13
              ? 2
              : 4,
      };
      final (a, b) = (pool[one].baseCardId, pool[many].baseCardId);
      final format = standard(pairs: [(a, b)]);
      expect(forge.roomFor(start, format: format, owned: owned), 50);
      final drafts = forge.drafts(
        start,
        models: [
          DeckList(
            name: 'Model',
            leaderId: red.leaderId,
            mainDeck: [
              DeckEntry(cardId: a, count: 4),
              for (final card in pool.skip(2).take(10))
                DeckEntry(cardId: card.id, count: 4),
            ],
          ),
        ],
        format: format,
        owned: owned,
      );
      for (final draft in drafts) {
        expect(problems(format, draft), isEmpty);
      }
    }
    // One card against two that go together.
    final [a, b, c, ...] = pool;
    expect(
      forge.roomFor(start) -
          forge.roomFor(
            start,
            format: standard(
              pairs: [
                (a.baseCardId, b.baseCardId),
                (a.baseCardId, c.baseCardId),
              ],
            ),
          ),
      4,
    );
  });

  test('a pair that is there twice, the other way round, counts once', () {
    final format = standard(
      pairs: [('EX01-002', 'EX01-003'), ('EX01-003', 'EX01-002')],
    );
    expect(problems(format), hasLength(1));
  });

  test('bots of a tournament play decks of its format', () {
    final run = BotTournamentRules.start(
      catalog,
      deck: red,
      playerName: 'Ann',
      players: 8,
      difficulty: .novice,
      seed: 1,
      format: standard(banned: {'EX01-001'}),
    );
    expect(
      run.entrants.skip(1).map((entrant) => entrant.deck.leaderId),
      isNot(contains('EX01-001')),
    );
  });

  CardPackManifest pack(
    String id,
    List<String> cards, {
    List<GameFormat> formats = const [],
  }) => CardPackManifest(
    packId: id,
    name: id,
    version: '1',
    cards: [for (final card in cards) catalog.require(card)],
    formats: formats,
  );

  test('a pack says all of it in JSON, and a wrong day is refused', () {
    final format = standard(
      banned: {'EX01-005'},
      pairs: [('EX01-002', 'EX01-003')],
      rotations: [
        FormatRotation(from: DateTime.utc(2027, 4), baseIds: {'EX01-002'}),
      ],
    );
    final json = pack('a', ['EX01-002'], formats: [format]).toJson();
    final read = CardPackManifest.parse(jsonEncode(json));
    expect(read.toJson(), json);
    final [found] = CardCatalog.fromManifest(read)
        .formatsOn(DateTime.utc(2027, 5));
    expect(found.rotatedBaseIds, {'EX01-002'});
    expect(found.bannedPairs, [('EX01-002', 'EX01-003')]);
    for (final day in ['2027-4-1', '2027-04-31', 'April', '2027-04-01T12:00']) {
      expect(
        () => FormatRotation.fromJson({'from': day, 'baseIds': const []}),
        throwsArgumentError,
        reason: day,
      );
    }
    expect(
      () => GameFormat.fromJson({
        'id': 'a',
        'name': 'A',
        'bannedPairs': [
          ['EX01-002'],
        ],
      }),
      throwsArgumentError,
    );
  });

  test('two packs add up, also if they rotate on different days', () {
    GameFormat rotating(int month, String card) => standard(
      pairs: [(card, 'EX01-001')],
      rotations: [
        FormatRotation(from: DateTime.utc(2027, month), baseIds: {card}),
      ],
    );
    final merged = CardCatalog.merge([
      pack('a', ['EX01-002'], formats: [rotating(4, 'EX01-002')]),
      pack('b', ['EX01-003'], formats: [rotating(6, 'EX01-003')]),
    ]);
    Set<String> out(int month) => merged
        .formatById('standard', now: DateTime.utc(2027, month))!
        .rotatedBaseIds;
    expect(out(3), isEmpty);
    expect(out(5), {'EX01-002'});
    expect(out(7), {'EX01-002', 'EX01-003'});
    expect(merged.formatsOn(today).single.bannedPairs, hasLength(2));
  });

  test('without a word, people play Standard, unless a pack is not in it', () {
    expect(catalog.defaultFormat(today)?.id, 'standard');
    expect(
      CardCatalog.merge([
        buildStarterPackManifest(),
        pack('own', ['EX02-001']),
      ]).defaultFormat(today),
      isNull,
    );
    expect(
      CardCatalog.fromManifest(pack('a', ['EX01-002'])).defaultFormat(today),
      isNull,
    );
  });
}
