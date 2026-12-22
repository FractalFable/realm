import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

final _authMigrations = Directory('../../packages/realm_auth/migrations');

OpeningPeriod _period(String opens, String closes) =>
    OpeningPeriod.parse(opens: opens, closes: closes);

Venue _venue(String name, {OpeningHoursDto? hours}) => Venue(
  branding: VenueBranding(name: name, primaryColorArgb: 0xFF1B5E20),
  openingHours: hours,
);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  Future<(TavernDatabase, Pool<void>)> open([String? name]) async {
    final url = postgres.url(name ?? await postgres.createDatabase());
    final database = await TavernDatabase.open(
      {'DATABASE_URL': url},
      defaultMigrations: Directory('migrations'),
      defaultAuthMigrations: _authMigrations,
    );
    final pool = openDatabase(url);
    addTearDown(() async {
      await database!.close();
      await pool.close();
    });
    return (database!, pool);
  }

  test('details come back exactly as they were stored', () async {
    final (database, _) = await open();
    expect(await database.venue.load(), InMemoryVenueRepository.placeholder);

    final example = readVenueFile(File('example/example_venue.json'));
    await database.venue.replace(example);
    expect(await database.venue.load(), example);

    final edge = Venue(
      branding: VenueBranding(
        name: r"Gostilna “Č'” $1 @name",
        primaryColorArgb: 0x01000000,
        tagline: 'Dober dan',
        logoUrl: Uri.parse('https://example.com:65535/logo.png?a=1&b=%20'),
      ),
      openingHours: OpeningHoursDto(
        weekly: {
          for (final day in Weekday.values) day: [_period('00:00', '00:00')],
        },
        specialDays: [
          SpecialDayDto(
            date: DateTime.utc(9999, 12, 31),
            periods: [_period('12:00', '14:00'), _period('08:00', '12:00')],
          ),
          SpecialDayDto(
            date: DateTime.utc(2000),
            note: LocalizedText(const {'en': 'New year', 'sl': 'Novo leto'}),
          ),
        ],
      ),
    );
    await database.venue.replace(edge);
    expect(await database.venue.load(), edge);
    await database.venue.replace(_venue('Second Venue'));
    expect(await database.venue.load(), _venue('Second Venue'));
  });

  test('a failed import keeps the old details', () async {
    final (database, _) = await open();
    final before = readVenueFile(File('example/example_venue.json'));
    await database.venue.replace(before);
    // Postgres text cannot hold a NUL character. The note is stored last.
    final broken = _venue(
      'Second Venue',
      hours: OpeningHoursDto(
        specialDays: [
          SpecialDayDto(
            date: DateTime.utc(2027),
            note: LocalizedText(const {'en': 'nul\u0000'}),
          ),
        ],
      ),
    );
    await expectLater(database.venue.replace(broken), throwsA(anything));
    expect(await database.venue.load(), before);
  });

  test('two imports at once leave one of them whole', () async {
    final (database, _) = await open();
    final venues = [
      for (final (name, closes) in [('One', '20:00'), ('Two', '22:00')])
        _venue(
          name,
          hours: OpeningHoursDto(
            weekly: {
              Weekday.monday: [_period('10:00', closes)],
            },
          ),
        ),
    ];
    await Future.wait(venues.map(database.venue.replace));
    expect(venues, contains(await database.venue.load()));
  });

  test('the database refuses rows that the app could not show', () async {
    final (database, pool) = await open();
    await database.venue.replace(
      _venue(
        'Example Venue',
        hours: OpeningHoursDto(
          weekly: {
            Weekday.monday: [_period('02:00', '05:00')],
            Weekday.friday: [_period('17:00', '02:00')],
          },
          specialDays: [
            SpecialDayDto(
              date: DateTime.utc(2026, 12, 31),
              periods: [_period('18:00', '04:00')],
            ),
            SpecialDayDto(date: DateTime.utc(2027)),
          ],
        ),
      ),
    );
    final before = await database.venue.load();
    const period = 'INSERT INTO opening_periods VALUES';
    const special = 'INSERT INTO special_periods VALUES';
    for (final sql in [
      "INSERT INTO venue (name, primary_color_argb) VALUES ('B', 4278190080)",
      "UPDATE venue SET name = ' '",
      "UPDATE venue SET tagline = '\u00a0'",
      'UPDATE venue SET primary_color_argb = 16777215',
      'UPDATE venue SET primary_color_argb = 4294967296',
      for (final url in [
        ...['', 'logo.png', 'ftp://example.com', 'https://', 'https:///a'],
        ...['https://a@example.com', 'https://example.com/a b'],
        ...['https://example.com:0', 'https://example.com:65536'],
        'https://ex%20ample.com',
      ])
        "UPDATE venue SET logo_url = '$url'",
      '$period (0, 0, 60)',
      '$period (8, 0, 60)',
      '$period (2, 1440, 60)',
      '$period (2, -1, 60)',
      '$period (2, 0, 1440)',
      // Overlaps: the same day, Saturday morning, and Sunday night to Monday.
      '$period (1, 240, 600)',
      '$period (6, 60, 600)',
      '$period (7, 1200, 180)',
      "$special ('2027-01-01', 180, 600)",
      "$special ('2026-12-30', 600, 600), ('2026-12-31', 0, 60)",
      "$special ('2027-01-02', 600, 660)",
      "INSERT INTO special_days VALUES ('1999-12-31')",
      "INSERT INTO special_days VALUES ('infinity')",
      "UPDATE special_days SET note = '{}'",
    ]) {
      await expectLater(
        pool.execute(sql),
        throwsA(isA<ServerException>()),
        reason: sql,
      );
    }
    expect(await database.venue.load(), before);

    // Right after one another is fine.
    await pool.execute('$period (6, 120, 600)');
    await pool.execute('$period (7, 1200, 120)');
    await pool.execute("$special ('2027-01-01', 240, 600)");
    final hours = (await database.venue.load()).openingHours;
    expect(hours.weekly[Weekday.sunday]!.single.closes, '02:00');
    expect(hours.specialDays.last.periods, hasLength(1));
  });

  test('adding the sign-in tables keeps the menu and venue', () async {
    final name = await postgres.createDatabase();
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in ['0001_menu.sql', '0002_venue.sql']) {
      File('migrations/$file').copySync('${old.path}/$file');
    }
    final pool = openDatabase(postgres.url(name));
    await migrate(pool, [MigrationSource.fromDirectory('tavern', old)]);
    final menu = readMenuFile(File('example/menu.json'));
    final venue = readVenueFile(File('example/example_venue.json'));
    await PostgresMenuRepository(pool).replace(menu);
    await PostgresVenueRepository(pool).replace(venue);
    await pool.close();

    final (database, upgraded) = await open(name);
    expect(await database.menu.load(), menu);
    expect(await database.venue.load(), venue);
    final profiles = await upgraded.execute(
      'SELECT count(*) FROM accounts LEFT JOIN staff_profiles ON id = account_id',
    );
    expect(profiles.single.single, 0);
  });
}
