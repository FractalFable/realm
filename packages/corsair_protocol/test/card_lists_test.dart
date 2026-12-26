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

    final request = ChangeCardListsRequest(
      id: 'a' * 32,
      steps: const [CardStep('EX01-001', owned: 1, toBuy: -1)],
    );
    expect(
      changeCardLists.decodeRequest(changeCardLists.encodeRequest(request)),
      request,
    );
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
