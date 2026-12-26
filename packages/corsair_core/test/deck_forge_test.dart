import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final forge = DeckForge(catalog);
  final leaders = catalog.search(type: .leader);

  DeckList build(String leaderId, {double strength = 0.5, int seed = 1}) =>
      forge.build(
        name: 'Forged',
        leaderId: leaderId,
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
    final deck = DeckForge(
      catalog,
      pool: [catalog.require('EX01-003')],
    ).build(name: 'Few', leaderId: 'EX01-001', seed: 1, size: 30, copies: 3);
    expect(deck.mainDeck, const [DeckEntry(cardId: 'EX01-003', count: 30)]);
  });

  test('refuses a Leader for whom there is no card', () {
    final red = DeckForge(catalog, pool: [catalog.require('EX01-003')]);
    expect(
      () => red.build(name: 'x', leaderId: 'EX01-029', seed: 1),
      throwsArgumentError,
    );
  });

  test('offers different cards in the colors of the Leader', () {
    final seen = <String>{};
    for (var seed = 1; seed <= 40; seed++) {
      final offers = forge.offers(
        leaderId: 'EX01-001',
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
    final few = DeckForge(catalog, pool: [catalog.require('EX01-003')]);
    expect(few.offers(leaderId: 'EX01-001', seed: 1), hasLength(1));
    expect(few.offers(leaderId: 'EX01-029', seed: 1), isEmpty);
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
    expect(DeckForge(catalog, pool: [odd]).pool, isEmpty);
  });
}
