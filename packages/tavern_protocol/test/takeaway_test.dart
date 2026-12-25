import 'dart:convert';

import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('survives the wire, and takes orders only if nothing is wrong', () {
    final all = {
      for (final isVenueOpen in [true, false])
        for (final isPaused in [true, false])
          TakeawayDto(isVenueOpen: isVenueOpen, isPaused: isPaused),
    };
    expect(all, hasLength(4));
    for (final dto in all) {
      expect(TakeawayDto.fromJson(_wire(dto.toJson())), dto);
    }
    expect(
      all.where((dto) => dto.canOrder).single,
      const TakeawayDto(isVenueOpen: true, isPaused: false),
    );
    for (final isPaused in [true, false]) {
      final request = PauseTakeawayRequest(isPaused: isPaused);
      expect(
        PauseTakeawayRequest.fromJson(_wire(request.toJson())).isPaused,
        isPaused,
      );
    }
  });

  test('names the bad field', () {
    Matcher names(String field) => throwsA(
      isA<ArgumentError>().having((error) => error.name, 'name', field),
    );
    const open = {'isVenueOpen': true, 'isPaused': false};
    for (final name in open.keys) {
      expect(() => TakeawayDto.fromJson({...open, name: 1}), names(name));
    }
    expect(() => PauseTakeawayRequest.fromJson(const {}), names('isPaused'));
  });
}
