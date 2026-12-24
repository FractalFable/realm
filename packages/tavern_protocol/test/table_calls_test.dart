import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _code = TableCode(value: 'AbCdEfGhIjKlMnOpQrStUv');
final _call = TableCallDto(
  id: 'c1',
  kind: .bill,
  table: const GuestTableDto(name: '12', zone: 'Terrace'),
  calledAt: DateTime.utc(2030, 1, 2, 3, 4),
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('open calls survive the trip', () {
    final list = TableCallListDto([_call]);
    final sent = getOpenTableCalls.decodeResponse(_wire(list.toJson()));
    expect(sent, list);
    expect(sent.hashCode, list.hashCode);
    expect(sent, isNot(TableCallListDto(const [])));
  });

  test("a table's own calls survive the trip, in any order", () {
    final mine = MyTableCallsDto(TableCallKind.values);
    final sent = getMyTableCalls.decodeResponse(_wire(mine.toJson()));
    expect(sent, mine);
    final reversed = MyTableCallsDto(TableCallKind.values.reversed);
    expect((reversed, reversed.hashCode), (mine, mine.hashCode));
    expect(MyTableCallsDto(const []), isNot(mine));
  });

  test('requests survive the trip', () {
    for (final kind in TableCallKind.values) {
      final sent = callStaff.decodeRequest(
        _wire(CallStaffRequest(tableCode: _code, kind: kind).toJson()),
      );
      expect((sent.tableCode, sent.kind), (_code, kind));
    }
    final mine = getMyTableCalls.decodeRequest(
      _wire(MyTableCallsRequest(_code).toJson()),
    );
    expect(mine.tableCode, _code);
    final done = finishTableCall.decodeRequest(
      _wire(const FinishTableCallRequest('c1').toJson()),
    );
    expect(done.id, 'c1');
  });

  test('bad data names the field', () {
    for (final (field, value) in [
      ('id', 1),
      ('kind', 'taxi'),
      ('kind', null),
      ('table', '12'),
      ('calledAt', 'soon'),
    ]) {
      expect(
        () => TableCallDto.fromJson({..._call.toJson(), field: value}),
        _refuses(field),
      );
    }
    final request = CallStaffRequest(tableCode: _code, kind: .waiter).toJson();
    for (final (field, value) in [('tableCode', null), ('kind', 'taxi')]) {
      expect(
        () => CallStaffRequest.fromJson({...request, field: value}),
        _refuses(field),
      );
    }
    expect(
      () => MyTableCallsDto.fromJson(const {
        'kinds': ['taxi'],
      }),
      _refuses('kind'),
    );
    expect(() => FinishTableCallRequest.fromJson(const {}), _refuses('id'));
  });
}
