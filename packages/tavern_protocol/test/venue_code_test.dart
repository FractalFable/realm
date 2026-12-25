import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

void main() {
  final dto = VenueCodeDto(
    code: VenueCode('7KQ4'),
    changedAt: DateTime.utc(2026, 6, 17, 18),
  );
  Map<String, Object?> json() =>
      jsonDecode(jsonEncode(dto.toJson())) as Map<String, Object?>;

  test('survives the wire', () {
    expect(VenueCodeDto.fromJson(json()), dto);
    final next = VenueCodeDto(code: .random(), changedAt: DateTime.utc(2027));
    expect(dto, isNot(next));
  });

  test('names the bad field', () {
    for (final (field, value) in [
      ('code', null),
      ('code', '0000'),
      ('changedAt', 'today'),
    ]) {
      expect(
        () => VenueCodeDto.fromJson({...json(), field: value}),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.name,
            'name',
            field == 'code' ? 'venueCode' : field,
          ),
        ),
      );
    }
  });
}
