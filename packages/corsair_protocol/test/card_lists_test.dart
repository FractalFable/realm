import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('card lists and changes round trip', () {
    final dto = CardListsDto(
      lists: CardLists({
        'EX01-001': const CardCounts(owned: 1),
        'EX01-002': const CardCounts(wanted: 2, toBuy: 3),
      }),
    );
    expect(getCardLists.decodeResponse(getCardLists.encodeResponse(dto)), dto);

    const change = CardCountsChange(
      cardId: 'EX01-001',
      before: CardCounts(),
      after: CardCounts(owned: 1),
    );
    final request = changeCardLists.decodeRequest(
      changeCardLists.encodeRequest(ChangeCardListsRequest(changes: [change])),
    );
    expect(request.changes, [change]);
  });

  test('bad input does not decode', () {
    for (final cards in [
      null,
      [null],
      [
        {'cardId': 'A', 'owned': 1, 'wanted': 0},
      ],
      [
        {'cardId': 'A', 'owned': 1.5, 'wanted': 0, 'toBuy': 0},
      ],
    ]) {
      expect(
        () => getCardLists.decodeResponse({'cards': cards}),
        throwsA(isA<TypeError>()),
      );
    }
  });
}
