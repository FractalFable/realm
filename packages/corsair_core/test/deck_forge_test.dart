import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final forge = DeckForge(catalog);
  final leaders = catalog.search(type: .leader);

  DeckList build(String leaderId, {double strength = 0.5, int seed = 1}) =>
      forge.build(
        name: 'Forged',
        leader: catalog.require(leaderId),
        seed: seed,
        strength: strength,
      );

  double worthOf(DeckList deck) {
    final leader = catalog.require(deck.leaderId);
    return deck.mainDeck.fold<double>(
          0,
          (sum, entry) =>
              sum +
              entry.count *
                  DeckForge.worth(catalog.require(entry.cardId), leader),
        ) /
        deck.mainDeckCount;
  }

  test('makes a legal deck for every Leader, the same for the same seed', () {
    for (final leader in leaders) {
      for (var seed = 1; seed <= 5; seed++) {
        final deck = build(leader.id, seed: seed);
        expect(validateDeck(deck, catalog), isEmpty, reason: leader.id);
        expect(deck.toJson(), build(leader.id, seed: seed).toJson());
      }
    }
  });

  test('strength decides how good the cards are', () {
    // Two colors, so that there is something to choose from.
    for (var seed = 1; seed <= 5; seed++) {
      final weak = build('EX02-001', strength: 0, seed: seed);
      final strong = build('EX02-001', strength: 1, seed: seed);
      expect(worthOf(strong), greaterThan(worthOf(weak)));
    }
  });

  test('a small pool gives more copies instead of a small deck', () {
    final deck = DeckForge(catalog, cards: [catalog.require('EX01-003')]).build(
      name: 'Few',
      leader: catalog.require('EX01-001'),
      seed: 1,
      size: 30,
      copies: 3,
    );
    expect(deck.mainDeck, const [DeckEntry(cardId: 'EX01-003', count: 30)]);
  });

  test('refuses a Leader for whom there is no card', () {
    final red = DeckForge(catalog, cards: [catalog.require('EX01-003')]);
    expect(
      () => red.build(name: 'x', leader: catalog.require('EX01-029'), seed: 1),
      throwsArgumentError,
    );
  });

  test('completes a deck around a few cards, for every Leader', () {
    for (final leader in leaders) {
      final few = [
        for (final card in forge.cardsFor(leader).take(3))
          DeckEntry(cardId: card.id, count: 2),
      ];
      final start = DeckList(name: 'Idea', leaderId: leader.id, mainDeck: few);
      final whole = forge.complete(start);
      expect(validateDeck(whole, catalog), isEmpty, reason: leader.id);
      expect(whole.name, 'Idea');
      final difference = deckDifference(start, whole);
      expect(difference.values.every((copies) => copies > 0), isTrue);
      expect(forge.complete(start).toJson(), whole.toJson());
      expect(forge.complete(whole), same(whole));
    }
  });

  test('completes a deck only with cards that are wanted and allowed', () {
    final leader = leaders.first;
    final start = DeckList(name: 'Idea', leaderId: leader.id, mainDeck: []);
    final free = forge.complete(start);
    final [unwanted, banned, limited, ...] = [
      for (final entry in free.mainDeck) entry.cardId,
    ];
    final format = GameFormat(
      id: 'test',
      name: 'Test',
      bannedBaseIds: {banned},
      restrictedBaseIds: {limited: 1},
    );
    final deck = forge.complete(start, format: format, avoid: {unwanted});
    expect(validateDeck(deck, catalog, format: format), isEmpty);
    final counts = {for (final e in deck.mainDeck) e.cardId: e.count};
    expect(counts[unwanted], isNull);
    expect(counts[banned], isNull);
    expect(counts[limited], 1);
    expect(
      () => forge.complete(
        start,
        avoid: {for (final card in forge.pool) card.baseCardId},
      ),
      throwsArgumentError,
    );
  });

  test('takes only owned cards, and no more copies than there are', () {
    final models = [for (final starter in catalog.starterDecks) starter.deck];
    final leader = leaders.first;
    final cards = forge.cardsFor(leader);
    final start = DeckList(
      name: 'Idea',
      leaderId: leader.id,
      // One copy more than the player owns stays.
      mainDeck: [DeckEntry(cardId: cards.first.id, count: 3)],
    );
    final owned = {
      for (final (i, card) in cards.indexed) card.baseCardId: i % 3 + 2,
      cards.first.baseCardId: 2,
      cards[1].baseCardId: 0,
      cards[2].baseCardId: 99,
    }..remove(cards[3].baseCardId);
    final room = forge.roomFor(start, owned: owned);
    expect(room, greaterThanOrEqualTo(47));
    final drafts = forge.drafts(start, models: models, owned: owned);
    expect(drafts.length, greaterThan(1));
    for (final draft in drafts) {
      expect(validateDeck(draft, catalog), isEmpty);
      for (final entry in draft.mainDeck) {
        expect(
          entry.count,
          entry.cardId == cards.first.id
              ? 3
              : lessThanOrEqualTo(owned[entry.cardId] ?? 0),
          reason: entry.cardId,
        );
      }
    }
  });

  test('says how much room the owned cards leave', () {
    final leader = leaders.first;
    final [a, b, c, ...] = forge.cardsFor(leader);
    final start = DeckList(
      name: 'Idea',
      leaderId: leader.id,
      mainDeck: [DeckEntry(cardId: a.id, count: 1)],
    );
    final owned = {a.baseCardId: 3, b.baseCardId: 9, c.baseCardId: 2};
    expect(
      forge.roomFor(start, owned: owned),
      2 + catalog.maxCopiesFor(b.baseCardId) + 2,
    );
    expect(forge.roomFor(start, owned: owned, avoid: {b.baseCardId}), 4);
    expect(() => forge.complete(start, owned: owned), throwsArgumentError);
  });

  test('knows the Leaders for whom the bot can play in a format', () {
    expect(forge.leadersFor(null).toSet(), leaders.toSet());
    final banned = leaders.first.baseCardId;
    final format = GameFormat(
      id: 'test',
      name: 'Test',
      bannedBaseIds: {banned},
    );
    expect([
      for (final leader in forge.leadersFor(format)) leader.baseCardId,
    ], isNot(contains(banned)));
    final other = GameFormat(
      id: 'other',
      name: 'Other',
      packIds: const {'nothing'},
    );
    expect(forge.leadersFor(other), isEmpty);
  });

  test('drafts take cards from decks that people play', () {
    final models = [for (final starter in catalog.starterDecks) starter.deck];
    for (final leader in leaders) {
      final kept = forge.cardsFor(leader).first.id;
      final start = DeckList(
        name: 'Idea',
        leaderId: leader.id,
        mainDeck: [DeckEntry(cardId: kept, count: 2)],
      );
      final unwanted = forge.cardsFor(leader)[1].id;
      final drafts = forge.drafts(start, models: models, avoid: {unwanted});
      final lists = {
        for (final draft in drafts) (draft.expandMainDeck()..sort()).join(' '),
      };
      expect(lists.length, drafts.length, reason: 'No draft comes twice.');
      expect(
        drafts.first.toJson(),
        forge.complete(start, avoid: {unwanted}).toJson(),
      );
      for (final draft in drafts) {
        expect(validateDeck(draft, catalog), isEmpty, reason: leader.id);
        final counts = {for (final e in draft.mainDeck) e.cardId: e.count};
        expect(counts.length, draft.mainDeck.length);
        expect(counts[kept], greaterThanOrEqualTo(2));
        expect(counts[unwanted], isNull);
      }
    }

    // One for the same Leader comes in whole.
    final own = models.first;
    final empty = DeckList(
      name: 'Idea',
      leaderId: own.leaderId,
      mainDeck: const [],
    );
    final drafts = forge.drafts(empty, models: models, most: 1);
    expect(drafts.length, lessThanOrEqualTo(3));
    expect(deckDifference(drafts.last, own), isEmpty);
    expect(forge.drafts(own, models: models), [same(own)]);
  });

  test('drafts keep to the lists of a format', () {
    final model = catalog.starterDecks.first.deck;
    final [banned, limited, ...] = [
      for (final entry in model.mainDeck) entry.cardId,
    ];
    final format = GameFormat(
      id: 'test',
      name: 'Test',
      bannedBaseIds: {banned},
      restrictedBaseIds: {limited: 1},
    );
    final drafts = forge.drafts(
      DeckList(name: 'Idea', leaderId: model.leaderId, mainDeck: const []),
      models: [model],
      format: format,
    );
    expect(drafts.length, greaterThan(1));
    for (final draft in drafts) {
      expect(validateDeck(draft, catalog, format: format), isEmpty);
    }
  });

  test('completes a deck with reprints if a format has only those', () {
    final manifest = buildStarterCatalog().manifest;
    final reprints = CardCatalog.merge([
      manifest,
      CardPackManifest.fromJson({
        ...manifest.toJson(),
        'packId': 'reprints',
        'cards': [
          for (final card in manifest.cards)
            {...card.toJson(), 'id': '${card.id}_p1'},
        ],
      }),
    ]);
    final format = GameFormat(
      id: 'new',
      name: 'New',
      packIds: const {'reprints'},
    );
    final leader = reprints.search(type: .leader).last;
    final deck = DeckForge(reprints).complete(
      DeckList(
        name: 'Idea',
        leaderId: '${leader.baseCardId}_p1',
        mainDeck: const [],
      ),
      format: format,
    );
    expect(validateDeck(deck, reprints, format: format), isEmpty);
  });

  test('offers different cards in the colors of the Leader', () {
    final seen = <String>{};
    for (var seed = 1; seed <= 40; seed++) {
      final offers = forge.offers(
        leader: catalog.require('EX01-001'),
        seed: simulationSeed(9, seed),
        except: const {'EX01-002'},
      );
      expect({for (final card in offers) card.id}, hasLength(3));
      for (final card in offers) {
        expect(card.colors, {CardColor.red});
        expect(card.type, isNot(CardType.leader));
        expect(card.id, isNot('EX01-002'));
        seen.add(card.id);
      }
    }
    expect(seen.length, greaterThan(15));
  });

  test('offers fewer cards if there are no more', () {
    final few = DeckForge(catalog, cards: [catalog.require('EX01-003')]);
    expect(
      few.offers(leader: catalog.require('EX01-001'), seed: 1),
      hasLength(1),
    );
    expect(few.offers(leader: catalog.require('EX01-029'), seed: 1), isEmpty);
  });

  test('leaves out cards whose text the engine cannot play', () {
    final odd = CardDefinition(
      id: 'X-1',
      name: 'Odd',
      type: .event,
      colors: const {.red},
      cost: 1,
      effectText: 'Do something unheard of.',
    );
    expect(DeckForge(catalog, cards: [odd]).pool, isEmpty);
  });

  test('keeps to the rules and lists of the game', () {
    CardDefinition unit(String id, CardColor color) => CardDefinition(
      id: id,
      name: id,
      type: .character,
      colors: {color},
      cost: 1,
      power: 1000,
    );
    final leader = CardDefinition(
      id: 'L-1',
      name: 'Leader',
      type: .leader,
      colors: const {.red},
      power: 5000,
      life: 4,
    );
    final rules = (jsonDecode(builtInRulesJson) as Map<String, Object?>)
      ..['deck'] = {
        'minSize': 30,
        'maxSize': 30,
        'copies': 2,
        'empty': 'losesAtOnce',
      };
    final other = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'p',
        name: 'p',
        version: '1',
        bannedBaseIds: const {'C-1'},
        restrictedBaseIds: const {'C-2': 1},
        cards: [
          leader,
          for (var i = 1; i <= 18; i++)
            unit('C-$i', CardColor.values[i % CardColor.values.length]),
          unit('C-3_p1', .red),
        ],
      ),
      rules: GameRules.fromJson(rules),
    );
    final forge = DeckForge(other);
    expect(forge.pool, hasLength(17));
    expect(forge.pool.map((card) => card.id), isNot(contains('C-3_p1')));
    expect(forge.offers(leader: leader, seed: 1, count: 99), hasLength(17));
    for (var seed = 1; seed <= 20; seed++) {
      final deck = forge.build(name: 'd', leader: leader, seed: seed);
      expect(validateDeck(deck, other), isEmpty);
    }
  });
}
