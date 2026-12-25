import 'dart:io';

import 'package:realm_server_kit/testing.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('goes by the clock of the venue, and by what staff say', () async {
    final venue = await openVenue(postgres);
    late DateTime now;
    final takeaway = await venue.database.takeaway(
      'Europe/London',
      clock: () => now,
    );
    now = DateTime.utc(2026, 6, 17, 3);
    // A venue that has entered no hours takes orders at any time.
    const open = TakeawayDto(isVenueOpen: true, isPaused: false);
    expect(await takeaway.load(), open);
    await venue.database.venue.replace(
      readVenueFile(File('example/example_venue.json')), // Open 10 to 22.
    );
    for (final (time, isOpen) in [
      (DateTime.utc(2026, 6, 17, 3), false),
      (DateTime.utc(2026, 6, 17, 20, 59), true),
      (DateTime.utc(2026, 6, 17, 21), false), // Summer time.
      (DateTime.utc(2026, 12, 16, 21, 59), true),
      (DateTime.utc(2026, 12, 16, 22), false),
    ]) {
      now = time;
      expect((await takeaway.load()).isVenueOpen, isOpen, reason: '$time');
      final refusal = await takeaway.refusal();
      expect(
        refusal?.fieldErrors,
        isOpen ? isNull : {'takeaway': 'closed'},
        reason: '$time',
      );
    }

    now = DateTime.utc(2026, 6, 17, 12);
    for (var i = 0; i < 2; i++) {
      final paused = await takeaway.setPaused(isPaused: true);
      expect(paused, const TakeawayDto(isVenueOpen: true, isPaused: true));
    }
    expect((await takeaway.refusal())?.fieldErrors, {'takeaway': 'paused'});
    for (var i = 0; i < 2; i++) {
      expect(await takeaway.setPaused(isPaused: false), open);
    }
    expect(await takeaway.refusal(), isNull);
  });

  test('needs a time zone that exists', () async {
    final venue = await openVenue(postgres);
    for (final name in ['Nowhere', 'Nowhere/Else', 'XYZ-3', 'CET', '']) {
      await expectLater(
        venue.database.takeaway(name),
        throwsA(isA<StateError>()),
      );
    }
    await venue.database.takeaway('UTC');
  });
}
