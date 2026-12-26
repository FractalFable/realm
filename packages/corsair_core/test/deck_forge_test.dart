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
