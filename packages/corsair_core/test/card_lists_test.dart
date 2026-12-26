import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final deck = DeckList(
    name: 'Test',
    leaderId: 'EX01-001',
    mainDeck: const [
      DeckEntry(cardId: 'EX01-002', count: 3),
      DeckEntry(cardId: 'EX01-002_P1', count: 1),
      DeckEntry(cardId: 'EX01-003', count: 2),
    ],
  );

  test('counts stay in range and drop out when they are all zero', () {
    const counts = CardCounts(owned: 2, wanted: 1);
    expect(counts.copyWith(owned: -5).owned, 0);
    expect(counts.copyWith(toBuy: 5000).toBuy, maxListedCopies);
    expect(const CardCounts(owned: -1).isValid, isFalse);
    expect(const CardCounts(wanted: maxListedCopies + 1).isValid, isFalse);
    expect(CardCounts.fromJson(counts.toJson()), counts);

    final lists = CardLists({'A': counts, 'B': const CardCounts()});
    expect(lists.counts.keys, ['A']);
    expect(lists.withCounts({'A': const CardCounts()}), CardLists());
    expect(lists['MISSING'], const CardCounts());
  });

  test('a step is repeated on counts that have changed meanwhile', () {
    expect(
      const CardCounts(owned: 4, wanted: 1, toBuy: 1).withStep(
        const CardCounts(owned: 1, toBuy: 3),
        const CardCounts(owned: 4),
      ),
      const CardCounts(owned: 7, wanted: 1),
    );
  });

  test('card numbers are checked without a catalog', () {
    expect(checkListedCardId('SET99-123_P1'), isNull);
    for (final bad in ['', ' A', 'a', 'A\u0000', 'A' * 65]) {
      expect(checkListedCardId(bad), isNotNull, reason: '"$bad"');
    }
  });

  test('a deck misses what is not owned in any printing', () {
    expect(missingFromDeck(deck, CardLists()), const [
      MissingCard(cardId: 'EX01-001', needed: 1, owned: 0),
      MissingCard(cardId: 'EX01-002', needed: 4, owned: 0),
      MissingCard(cardId: 'EX01-003', needed: 2, owned: 0),
    ]);
    final lists = CardLists({
      'EX01-001_P2': const CardCounts(owned: 1),
      'EX01-002': const CardCounts(owned: 1),
      'EX01-002_P1': const CardCounts(owned: 2),
      'EX01-003': const CardCounts(owned: 9),
    });
    expect(missingFromDeck(deck, lists), const [
      MissingCard(cardId: 'EX01-002', needed: 4, owned: 3),
    ]);
  });

  test('adding a deck twice adds its missing cards once', () {
    var lists = CardLists({
      'EX01-002_P1': const CardCounts(toBuy: 1),
      'EX01-003': const CardCounts(owned: 1, wanted: 1),
    });
    final missing = missingFromDeck(deck, lists);
    lists = lists.withCounts(addMissingToList(missing, lists));
    expect(lists['EX01-001'].toBuy, 1);
    expect(lists['EX01-002'].toBuy, 3, reason: 'one is on the list already');
    expect(lists['EX01-003'], const CardCounts(owned: 1, wanted: 1, toBuy: 1));
    expect(addMissingToList(missing, lists), isEmpty);

    final wanted = addMissingToList(missing, lists, onWantList: true);
    expect(wanted.keys, ['EX01-001', 'EX01-002']);
    expect(wanted['EX01-002'], const CardCounts(wanted: 4, toBuy: 3));
  });
}
