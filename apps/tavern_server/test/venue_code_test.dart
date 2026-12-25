import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('all staff see the same code, and can change it', () async {
    final venue = await openVenue(postgres, venueCode: true);
    final results = await Future.wait([
      for (var i = 0; i < 4; i++) ...[
        venue.boss.call(getVenueCode, _none),
        venue.waiter.call(getVenueCode, _none),
      ],
    ]);
    final first = results.first.valueOrNull!;
    expect(results.map((r) => r.valueOrNull), everyElement(first));

    final renewed = await venue.waiter.call(renewVenueCode, _none);
    final second = renewed.valueOrNull!;
    expect(second.code, isNot(first.code));
    expect(second.changedAt.isBefore(first.changedAt), isFalse);
    final seen = await venue.boss.call(getVenueCode, _none);
    expect(seen.valueOrNull, second);
  });

  test('the other screens hear about a new code', () async {
    final venue = await openVenue(postgres, venueCode: true);
    final socket = await venue.boss.listen();
    final types = socket
        .map((text) => (jsonDecode(text as String) as Map)['type'])
        .where((type) => type != LiveEvent.heartbeat)
        .first;
    await venue.waiter.call(getVenueCode, _none); // Changes nothing.
    await venue.waiter.call(renewVenueCode, _none);
    expect(await types, venueCodeChangedEvent);
    await socket.close();
  });

  test('guests cannot ask for it', () async {
    final venue = await openVenue(postgres, venueCode: true);
    for (final endpoint in [getVenueCode, renewVenueCode]) {
      final result = await venue.guest.call(endpoint, _none);
      expect(result.errorOrNull?.code, ApiErrorCode.unauthorized);
    }
  });

  test('is only there if the venue wants it', () async {
    final venue = await openVenue(postgres);
    expect((await venue.boss.download(getVenueCode.path)).status, 404);
  });
}
