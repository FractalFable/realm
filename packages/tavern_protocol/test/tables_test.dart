import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _code = TableCode(value: 'AbCdEfGhIjKlMnOpQrStUv');
const _spot = TableSpot(x: 1, y: 2, width: 4, shape: .round);
final _table = TableDto(
  id: 't1',
  name: '12',
  zone: 'Terrace',
  code: _code,
  spot: _spot,
);

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) => endpoint.decodeRequest(
  jsonDecode(jsonEncode(endpoint.encodeRequest(body))) as Map<String, Object?>,
);

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('the list survives the trip', () {
    final list = TableListDto([
      TableDto(id: 't0', name: '1', zone: null, code: .random()),
      _table,
    ]);
    final json = jsonDecode(jsonEncode(list.toJson())) as Map<String, Object?>;
    expect(TableListDto.fromJson(json), list);
    expect(TableListDto.fromJson(json).hashCode, list.hashCode);
    expect(TableListDto(list.tables.reversed.toList()), isNot(list));
    expect(_table.copyWith(name: '13'), isNot(_table));
  });

  test('printing a table does not show its code', () {
    expect('$_table', isNot(contains(_code.value)));
  });

  test('a damaged table names the field', () {
    for (final (field, value, name) in [
      ('id', null, 'id'),
      ('name', 12, 'name'),
      ('zone', 3, 'zone'),
      ('code', '12', 'value'),
      ('code', null, 'tableCode'),
      ('spot', 1, 'spot'),
      ('spot', const {'x': 1.5}, 'x'),
    ]) {
      expect(
        () => TableDto.fromJson({..._table.toJson(), field: value}),
        _refuses(name),
      );
    }
  });

  test('a damaged spot names the field', () {
    final spot = _table.toJson()['spot']! as Map<String, Object?>;
    for (final (field, value) in [
      ('x', null),
      ('y', '2'),
      ('width', 1.5),
      ('height', null),
      ('shape', 'star'),
    ]) {
      expect(
        () => SavePlanRequest.fromJson({
          'tables': [
            {
              'id': 't1',
              'spot': {...spot, field: value},
            },
          ],
        }),
        _refuses(field),
      );
    }
  });

  test('requests survive the trip', () {
    for (final (id, zone) in [(null, null), ('t1', 'Terrace')]) {
      final sent = _send(
        saveTable,
        SaveTableRequest(id: id, name: '12', zone: zone),
      );
      expect((sent.id, sent.name, sent.zone), (id, '12', zone));
    }
    const spots = {'t1': _spot, 't2': null};
    expect(_send(saveFloorPlan, SavePlanRequest(spots)).spots, spots);
    expect(_send(renewTableCode, const TableIdRequest('t1')).id, 't1');
    expect(_send(deleteTable, const TableIdRequest('t1')).id, 't1');
    expect(_send(findTable, FindTableRequest(_code)).code, _code);
    const guest = GuestTableDto(name: '12', zone: 'Terrace');
    expect(GuestTableDto.fromJson(guest.toJson()), guest);
    const takeaway = GuestTableDto(name: '12', zone: null, isTakeaway: true);
    expect(GuestTableDto.fromJson(takeaway.toJson()), takeaway);
    expect(takeaway, isNot(const GuestTableDto(name: '12', zone: null)));
  });
}
