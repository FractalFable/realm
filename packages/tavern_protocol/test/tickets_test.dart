import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _ticket = TicketDto(
  orderId: 'o1',
  number: 7,
  station: .kitchen,
  table: const GuestTableDto(name: '12', zone: 'Terrace'),
  placedAt: DateTime.utc(2030, 1, 2, 3, 4),
  lines: [
    TicketLineDto(
      itemId: 'soup',
      name: LocalizedText(const {'en': 'Soup', 'sl': 'Juha'}),
      quantity: 2,
      hasRecipe: true,
    ),
  ],
  note: 'No onion',
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('tickets survive the trip', () {
    final list = TicketListDto([_ticket]);
    final sent = TicketListDto.fromJson(_wire(list.toJson()));
    expect(sent, list);
    expect(sent.hashCode, list.hashCode);
    final request = FinishTicketRequest.fromJson(
      _wire(const FinishTicketRequest('o1', station: .bar).toJson()),
    );
    expect((request.orderId, request.station), ('o1', PrepStation.bar));
  });

  test('a damaged ticket names the field', () {
    for (final (field, value) in [
      ('orderId', null),
      ('number', '7'),
      ('station', 'cellar'),
      ('placedAt', 'soon'),
      ('lines', null),
    ]) {
      expect(
        () => TicketDto.fromJson({..._ticket.toJson(), field: value}),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field)),
      );
    }
  });

  test('a damaged line names the field', () {
    final line = _ticket.lines.single.toJson();
    for (final (field, value) in [('itemId', null), ('hasRecipe', 'yes')]) {
      expect(
        () => TicketLineDto.fromJson({...line, field: value}),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field)),
      );
    }
  });

  test('both endpoints need a session', () {
    expect(getOpenTickets.requiresAuth, isTrue);
    expect(finishTicket.requiresAuth, isTrue);
  });
}
