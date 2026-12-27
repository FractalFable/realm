import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/src/ui/card_sort.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  CardDefinition card(String id, CardType type, {int? cost, int counter = 0}) =>
      CardDefinition(
        id: id,
        name: 'Example $id',
        type: type,
        colors: const {.red},
        cost: cost,
        counter: counter,
      );
  final catalog = CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'sort',
      name: 'Example Pack',
      version: '1.0.0',
      cards: [
        card('A', .event, cost: 2),
        card('B', .character, cost: 5, counter: 1000),
        card('C', .stage, cost: 1),
        card('D', .character, cost: 2, counter: 2000),
        card('E', .character, cost: 1, counter: 1000),
      ],
    ),
  );
  List<CardInstance> cards(String ids) => [
    for (final (i, id) in ids.split('').indexed)
      CardInstance(instanceId: '$id$i', cardId: id),
  ];
  String order(List<CardInstance> cards) =>
      cards.map((card) => card.cardId).join();

  test('each way of sorting has its order', () {
    final hand = cards('ABCDE');
    expect(order(CardSort.none.apply(hand, catalog)), 'ABCDE');
    expect(order(CardSort.cost.apply(hand, catalog)), 'CEADB');
    expect(order(CardSort.counter.apply(hand, catalog)), 'DEBCA');
    expect(order(CardSort.type.apply(hand, catalog)), 'EDBAC');
    expect(order(hand), 'ABCDE');
  });

  test('copies are together, in the order of the match', () {
    final sorted = CardSort.cost.apply(cards('DAD'), catalog);
    expect(sorted.map((card) => card.instanceId), ['A1', 'D0', 'D2']);
  });

  test('what counts now counts, and not what is printed', () {
    final hand = cards('BD');
    expect(
      order(
        CardSort.cost.apply(
          hand,
          catalog,
          costOf: (card) => card.cardId == 'B' ? 0 : 2,
        ),
      ),
      'BD',
    );
    expect(
      order(CardSort.counter.apply(hand, catalog, counterOf: (_) => 0)),
      'DB',
    );
  });

  test('it is kept for the next match', () {
    final storage = MemoryAppStorage();
    expect(CardSort.recall(storage, 'hand'), CardSort.none);
    CardSort.cost.keep(storage, 'hand');
    expect(CardSort.recall(storage, 'hand'), CardSort.cost);
    expect(CardSort.recall(storage, 'trash'), CardSort.none);
    // From a version that had other ones, or without a place to keep it.
    storage.write('sort.hand', 'color');
    expect(CardSort.recall(storage, 'hand'), CardSort.none);
    expect(CardSort.recall(null, 'hand'), CardSort.none);
  });
}
