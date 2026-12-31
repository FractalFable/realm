import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

final _migrations = Directory('migrations');
final _authMigrations = Directory('../../packages/realm_auth/migrations');

MenuItemDto _item(String id, {int cents = 100, String currency = 'EUR'}) =>
    MenuItemDto(
      id: id,
      name: LocalizedText({'en': id}),
      price: Money(minorUnits: cents, currencyCode: currency),
    );

MenuDto _menu(
  Map<String, List<MenuItemDto>> categories, {
  List<OptionGroupDto> optionGroups = const [],
}) => MenuDto(
  optionGroups: optionGroups,
  categories: [
    for (final MapEntry(:key, :value) in categories.entries)
      MenuCategoryDto(id: key, name: LocalizedText({'en': key}), items: value),
  ],
);

/// Two items that share a group, and one of them has another one too.
MenuDto _menuWithOptions() {
  MenuOptionDto option(String id, {int cents = 0}) => MenuOptionDto(
    id: id,
    name: LocalizedText({'en': id, 'sl': '$id č'}),
    price: Money(minorUnits: cents, currencyCode: 'EUR'),
    allergens: const {.milk, .nuts},
    isAvailable: cents > 0,
  );
  OptionGroupDto group(String id, List<MenuOptionDto> options, {int min = 0}) =>
      OptionGroupDto(
        id: id,
        name: LocalizedText({'en': id}),
        min: min,
        max: options.length,
        options: options,
      );
  return _menu(
    {
      'drinks': [
        _item('coffee').copyWith(optionGroupIds: const ['size', 'milk']),
        _item('tea').copyWith(optionGroupIds: const ['milk']),
        _item('water'),
      ],
    },
    optionGroups: [
      group('milk', [option('oat', cents: 40), option('cow')]),
      group('size', [option('big', cents: 90)], min: 1),
    ],
  );
}

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  /// A migrated database: the app's view of it, and a plain connection pool.
  Future<(TavernDatabase, Pool<void>, String)> open() async {
    final url = postgres.url(await postgres.createDatabase());
    final database = await TavernDatabase.open(
      {'DATABASE_URL': url},
      defaultMigrations: _migrations,
      defaultAuthMigrations: _authMigrations,
    );
    final pool = openDatabase(url);
    addTearDown(() async {
      await database!.close();
      await pool.close();
    });
    return (database!, pool, url);
  }

  test('all migrations together match schema.sql', () async {
    final migrated = await postgres.createDatabase();
    final written = await postgres.createDatabase();
    final pools = [
      openDatabase(postgres.url(migrated)),
      openDatabase(postgres.url(written)),
    ];
    await migrate(pools.first, [
      authMigrations(_authMigrations),
      MigrationSource.fromDirectory('tavern', _migrations),
    ]);
    await pools.last.executeAll(File('schema.sql').readAsStringSync());
    for (final pool in pools) {
      await pool.close();
    }
    expect(
      await postgres.dumpSchema(written),
      await postgres.dumpSchema(migrated),
      reason: 'Update schema.sql together with the migrations.',
    );
  });

  test('a menu comes back exactly as it was stored', () async {
    final (database, _, _) = await open();
    expect(await database.menu.load(), _menu({}));

    final example = readMenuFile(File('example/menu.json'));
    await database.menu.replace(example);
    expect(await database.menu.load(), example);

    final edge = MenuDto(
      categories: [
        ..._menu({
          'z': [_item('b', cents: 0), _item('a')],
          'empty': [],
          'a': [_item('c')],
        }).categories,
        MenuCategoryDto(
          id: "quote ' id",
          name: LocalizedText({'sl': 'Žganje “č”', 'pt-BR': r'$1 @name'}),
          items: [_item('all').copyWith(allergens: Allergen.values.toSet())],
        ),
      ],
    );
    await database.menu.replace(edge);
    expect(await database.menu.load(), edge);

    final withOptions = _menuWithOptions();
    await database.menu.replace(withOptions);
    expect(await database.menu.load(), withOptions);

    final inYen = _menu({
      'a': [_item('c', currency: 'JPY')],
    });
    await database.menu.replace(inYen);
    expect(await database.menu.load(), inYen);
    await database.menu.replace(_menu({}));
    expect(await database.menu.load(), _menu({}));
  });

  test('a failed import keeps the old menu', () async {
    final (database, _, _) = await open();
    final before = _menu({
      'drinks': [_item('lager')],
    });
    await database.menu.replace(before);
    // Postgres text cannot hold a NUL character.
    final broken = _menu({
      'drinks': [_item('stout'), _item('nul\u0000')],
    });
    await expectLater(database.menu.replace(broken), throwsA(anything));
    expect(await database.menu.load(), before);
  });

  test('two imports at once leave one of them whole', () async {
    final (database, _, _) = await open();
    final menus = [
      for (final name in ['one', 'two'])
        _menu({
          name: [_item('lager'), _item(name)],
        }),
    ];
    await Future.wait(menus.map(database.menu.replace));
    expect(menus, contains(await database.menu.load()));
  });

  test('the database refuses rows that the app could not show', () async {
    final (database, pool, _) = await open();
    await database.menu.replace(
      _menu({
        'drinks': [_item('lager')],
      }),
    );
    for (final change in [
      'price_minor_units = -1',
      "currency_code = 'USD'",
      "allergens = '{gluten,shellfish}'",
      "allergens = '{gluten,NULL}'",
      "name = '{}'",
      "name = '[]'",
      "name = '{\"en\": \" \"}'",
      "name = '{\"en\": 1}'",
      "name = '{\"en\": [\"Lager\"]}'",
      "name = '{\"en\": []}'",
      "name = '{\"en\": \"\"}'",
      "name = '{\"en\": \"\u00a0\u3000\"}'",
      "name = 'null'",
      "description = '{\"en\": {}}'",
      r"id = E'\t'",
      "id = '\u00a0'",
      "name = '{\"English\": \"Lager\"}'",
      "id = ' '",
    ]) {
      await expectLater(
        pool.execute('UPDATE menu_items SET $change'),
        throwsA(isA<ServerException>()),
        reason: change,
      );
    }
    await expectLater(
      pool.execute("INSERT INTO menu_currency (code) VALUES ('USD')"),
      throwsA(isA<ServerException>()),
    );
    await expectLater(
      pool.execute('DELETE FROM menu_categories'),
      throwsA(isA<ServerException>()),
    );
    await pool.execute(
      "UPDATE menu_items SET allergens = '{milk}', is_available = false, "
      "name = '{\"en\": \"Lager\", \"pt-BR\": \"Cerveja\"}'",
    );
    final item = (await database.menu.load()).categories.single.items.single;
    expect(item.isAvailable, isFalse);
  });

  test('options keep the currency, also while there are no items', () async {
    final (database, pool, _) = await open();
    final accounts = await pool.execute(
      "INSERT INTO accounts (email, role) VALUES ('ana@example.com', 'admin') "
      'RETURNING id::text',
    );
    final menu = _menuWithOptions();
    await database.menu.replace(
      MenuDto(
        categories: [menu.categories.single.copyWith(items: const [])],
        optionGroups: menu.optionGroups,
      ),
    );
    Future<bool> add(String currency) async =>
        (await database.menuEditing.saveItem(
          SaveMenuItemRequest(
            id: null,
            categoryId: 'drinks',
            name: LocalizedText({'en': 'Tea'}),
            description: null,
            price: Money(minorUnits: 200, currencyCode: currency),
            allergens: const {},
          ),
          by: accounts.single.single! as String,
        )).isOk;
    expect(await add('USD'), isFalse);
    expect(await add('EUR'), isTrue);
    final after = await database.menu.load();
    expect(after.categories.single.items, hasLength(1));
    expect(after.optionGroups, menu.optionGroups);
  });

  test('the database refuses options that the app could not show', () async {
    final (database, pool, _) = await open();
    await database.menu.replace(_menuWithOptions());
    for (final change in [
      'menu_options SET price_minor_units = -1',
      "menu_options SET currency_code = 'USD'",
      "menu_options SET allergens = '{shellfish}'",
      "menu_options SET name = '{}'",
      "menu_options SET group_id = 'gone'",
      'menu_option_groups SET min_choices = -1',
      'menu_option_groups SET min_choices = 3',
      'menu_option_groups SET min_choices = 0, max_choices = 0',
    ]) {
      await expectLater(
        pool.execute('UPDATE $change'),
        throwsA(isA<ServerException>()),
        reason: change,
      );
    }
    // A group takes its options along, and items only lose the choice.
    await pool.execute("DELETE FROM menu_option_groups WHERE id = 'size'");
    final menu = await database.menu.load();
    expect(menu.optionGroups.single.id, 'milk');
    expect(menu.categories.single.items.map((item) => item.optionGroupIds), [
      ['milk'],
      ['milk'],
      isEmpty,
    ]);
  });

  group('the server program', timeout: const Timeout.factor(4), () {
    late Directory install;
    late String program;

    // Compiled once and laid out as in a container: starting many copies from
    // source would compile each of them.
    setUpAll(() async {
      install = Directory.systemTemp.createTempSync('tavern_server_');
      Directory('${install.path}/bin').createSync();
      final migrations = Directory('${install.path}/migrations')..createSync();
      for (final file in _migrations.listSync().whereType<File>()) {
        file.copySync('${migrations.path}/${file.uri.pathSegments.last}');
      }
      program = '${install.path}/bin/tavern_server';
      final result = await Process.run('dart', [
        ...['compile', 'exe', 'bin/tavern_server.dart', '-o', program],
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    });
    tearDownAll(() => install.deleteSync(recursive: true));

    Future<Process> start(List<String> args, Map<String, String> env) =>
        Process.start(
          program,
          args,
          environment: {
            'PORT': '0',
            'AUTH_MIGRATIONS_DIR': _authMigrations.path,
            ...env,
          },
        );

    /// Where [server] listens. Reads on after that line, because a program
    /// that prints when nobody reads any more stops with an error.
    Future<int> portOf(Process server) {
      final lines =
          server.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .asBroadcastStream()
            ..listen((_) {});
      return lines
          .firstWhere((line) => line.contains('listening on'))
          .then((line) => int.parse(line.split(':').last));
    }

    Future<(int, String)> run(
      List<String> args,
      Map<String, String> env,
    ) async {
      final process = await start(args, env);
      final output = await Future.wait([
        utf8.decodeStream(process.stdout),
        utf8.decodeStream(process.stderr),
      ]);
      return (await process.exitCode, output.join());
    }

    test('imports a menu file and serves it from the database', () async {
      final url = postgres.url(await postgres.createDatabase());
      // Blank settings count as unset.
      final env = {
        'DATABASE_URL': url,
        for (final name in [
          ...['HOST', 'TAVERN_VENUE_FILE', 'TAVERN_MENU_FILE'],
          ...['MIGRATIONS_DIR', 'DATABASE_URL_FILE'],
        ])
          name: '',
      };
      expect(await run(['import-menu', 'example/menu.json'], env), (
        0,
        'Imported 2 categories, 6 items.\n',
      ));

      expect(await run(['import-venue', 'example/example_venue.json'], env), (
        0,
        'Imported the details of Example Tavern.\n',
      ));

      final server = await start([], env);
      addTearDown(server.kill);
      final port = await portOf(server);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.get('127.0.0.1', port, getMenu.path);
      final response = await request.close();
      final json = jsonDecode(await utf8.decodeStream(response));
      expect(response.statusCode, 200);
      expect(
        MenuDto.fromJson(json as Map<String, Object?>),
        readMenuFile(File('example/menu.json')),
      );
      final hoursRequest = await client.get(
        '127.0.0.1',
        request.uri.port,
        getOpeningHours.path,
      );
      final hours = await hoursRequest.close();
      expect(
        OpeningHoursDto.fromJson(
          jsonDecode(await utf8.decodeStream(hours)) as Map<String, Object?>,
        ),
        readVenueFile(File('example/example_venue.json')).openingHours,
      );
      server.kill();
      expect(await server.exitCode, 0);
    });

    test('protects songs with the code, also without orders', () async {
      final server = await start([], {
        'DATABASE_URL': postgres.url(await postgres.createDatabase()),
        'ONLINE_ORDERING': 'false',
        'VENUE_CODE': 'true',
        'SONG_REQUESTS': 'true',
      });
      addTearDown(server.kill);
      final port = await portOf(server);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.get(
        '127.0.0.1',
        port,
        getVenueBootstrap.path,
      );
      final json = jsonDecode(await utf8.decodeStream(await request.close()));
      final VenueCapabilities(
        :onlineOrderingEnabled,
        :songRequestsEnabled,
        :venueCodeEnabled,
      ) = VenueBootstrap.fromJson(json as Map<String, Object?>)
          .capabilities;
      expect(
        (onlineOrderingEnabled, songRequestsEnabled, venueCodeEnabled),
        (false, true, true),
      );
    });

    test('prints a setup link until there is an admin', () async {
      final env = {
        'DATABASE_URL': postgres.url(await postgres.createDatabase()),
      };
      final link = RegExp(r'(\S*)/staff/#/setup/([A-Za-z0-9_-]{43})\n');
      // The link comes last, so what is before it says too little.
      Future<String> outputOf(
        Map<String, String> more, {
        required Pattern until,
      }) async {
        final server = await start([], {...env, ...more});
        final output = StringBuffer();
        final done = server.stdout
            .transform(utf8.decoder)
            .forEach(output.write);
        while (!'$output'.contains(until)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        server.kill();
        await done;
        return '$output';
      }

      final first = await outputOf({}, until: link);
      expect(link.firstMatch(first)![1], isEmpty);
      final output = await outputOf({
        'PUBLIC_URL': 'https://example.com',
      }, until: link);
      final match = link.firstMatch(output)!;
      expect(match[1], 'https://example.com');

      final database = (await TavernDatabase.open(
        env,
        defaultMigrations: _migrations,
        defaultAuthMigrations: _authMigrations,
      ))!;
      addTearDown(database.close);
      final admin = await database.auth.completeSetup(
        token: match[2]!,
        email: 'ana@example.com',
        password: 'kava ob petih',
      );
      expect(admin.isOk, isTrue);
      expect(
        await outputOf({}, until: 'No venue details'),
        isNot(contains('setup')),
      );

      final (code, reset) = await run(['reset-admin'], env);
      expect(code, 0);
      expect(reset, matches(link));
      expect(await database.auth.resume(admin.valueOrNull!.token), isNull);

      for (final url in ['example.com', 'https://example.com/tavern']) {
        final (failed, reason) = await run(
          ['reset-admin'],
          {...env, 'PUBLIC_URL': url},
        );
        expect(failed, 1);
        expect(reason, startsWith('PUBLIC_URL must be'));
      }
    });

    test('stops if takeaway or reservations have no right time zone', () async {
      final url = postgres.url(await postgres.createDatabase());
      for (final setting in ['TAKEAWAY', 'RESERVATIONS']) {
        for (final (zone, reason) in [
          ('', '$setting needs TIME_ZONE'),
          ('Nowhere', 'TIME_ZONE must be'),
        ]) {
          final (code, output) = await run([], {
            'DATABASE_URL': url,
            setting: 'true',
            'TIME_ZONE': zone,
          });
          expect(code, 1);
          expect(output, contains(reason));
        }
      }
    });

    test('stops if there is nowhere to keep reservations', () async {
      final (code, output) = await run([], {
        'RESERVATIONS': 'true',
        'TIME_ZONE': 'Europe/London',
      });
      expect(code, 1);
      expect(output, contains('RESERVATIONS needs a database'));
    });

    test('forgets old reservations, also once guests cannot reserve', () async {
      final url = postgres.url(await postgres.createDatabase());
      for (final isOn in [true, false]) {
        final server = await start([], {
          'DATABASE_URL': url,
          'RESERVATIONS': '$isOn',
          'TIME_ZONE': 'Europe/London',
        });
        addTearDown(server.kill);
        final port = await portOf(server);
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final request = await client.get(
          '127.0.0.1',
          port,
          getReservationTimes.path,
        );
        expect((await request.close()).statusCode, isOn ? 200 : 404);
        final pool = openDatabase(url);
        addTearDown(pool.close);
        if (isOn) {
          await pool.execute('''
INSERT INTO reservations
  (token_hash, starts_at, guests, name, phone, status, changed_at)
SELECT decode(repeat(lpad(to_hex(days), 2, '0'), 32), 'hex'),
  (now() AT TIME ZONE 'UTC') - make_interval(days => days), 2, 'Ana Example',
  '+15550100123', 'accepted', now()
FROM generate_series(0, 3) AS days''');
        } else {
          final left = await pool.execute('SELECT FROM reservations');
          expect(left, hasLength(1));
        }
        server.kill();
        await server.exitCode;
      }
    });

    test('stops when its port is taken, also with an open database', () async {
      final taken = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(taken.close);
      final (code, output) = await run([], {
        'DATABASE_URL': postgres.url(await postgres.createDatabase()),
        'PORT': '${taken.port}',
      }).timeout(const Duration(seconds: 20));
      expect(code, 1);
      expect(const LineSplitter().convert(output), hasLength(1));
      expect(output, contains('${taken.port}'));
    });

    test('explains a bad setup in one line, without the password', () async {
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = closed.port;
      await closed.close();
      // Agrees to TLS, then sends something else.
      final notTls = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(notTls.close);
      notTls.listen((socket) {
        var greeted = false;
        socket.listen((_) {
          socket.write(greeted ? 'this is not TLS at all' : 'S');
          greeted = true;
        }, onError: (_) {});
      });
      final unmigrated = await postgres.createDatabase();
      final brokenMenu = File(
        '${Directory.systemTemp.createTempSync('menu').path}/menu.json',
      );
      addTearDown(() => brokenMenu.parent.deleteSync(recursive: true));
      brokenMenu.writeAsStringSync(
        jsonEncode(
          _menu({
            'drinks': [_item('nul\u0000')],
          }).toJson(),
        ),
      );
      const import = ['import-menu', 'example/menu.json'];
      Map<String, String> url(String value) => {'DATABASE_URL': value};
      final cases = [
        (<String>[], url('mysql://user:hunter2@host/db'), 'not valid'),
        (
          <String>[],
          url('postgres://user:hunter2@127.0.0.1:$closedPort/db'),
          'refused',
        ),
        (
          <String>[],
          url(
            postgres
                .url('postgres')
                .replaceFirst('postgres@', 'nobody:hunter2@'),
          ),
          'nobody',
        ),
        (
          <String>[],
          {
            ...url(postgres.url(unmigrated)),
            'TAVERN_MENU_FILE': 'example/menu.json',
          },
          'not both',
        ),
        (
          <String>[],
          {
            ...url(postgres.url(unmigrated)),
            'TAVERN_VENUE_FILE': 'example/example_venue.json',
          },
          'import-venue',
        ),
        (
          <String>[],
          url('postgres://user:hunter2@127.0.0.1:${notTls.port}/db'),
          'Handshake',
        ),
        (
          <String>[],
          url('postgres://user:P@hunter2#1@127.0.0.1:$closedPort/db'),
          'not valid',
        ),
        for (final port in ['99999', '-1', 'abc'])
          (
            <String>[],
            {...url(postgres.url(unmigrated)), 'PORT': port},
            'PORT must be',
          ),
        (
          <String>[],
          {...url(postgres.url(unmigrated)), 'HOST': 'no-such-host.invalid'},
          'no-such-host.invalid',
        ),
        (import, const <String, String>{}, 'DATABASE_URL'),
        (
          ['import-venue', 'example/example_venue.json'],
          const <String, String>{},
          'DATABASE_URL',
        ),
        (['import-menu', 'no.json'], const <String, String>{}, 'no.json'),
        (
          ['import-menu', brokenMenu.path],
          url(postgres.url(await postgres.createDatabase())),
          'Database error',
        ),
      ];
      final results = await Future.wait([
        for (final (args, env, _) in cases) run(args, env),
      ]);
      for (final (i, (code, output)) in results.indexed) {
        final expected = cases[i].$3;
        expect(code, 1, reason: expected);
        expect(output, contains(expected));
        expect(output, isNot(contains('hunter2')));
        final lines = const LineSplitter().convert(output);
        expect(lines, hasLength(1), reason: output);
      }
      expect(
        await postgres.dumpSchema(unmigrated),
        isNot(contains('menu_items')),
        reason: 'A refused start must not change the database.',
      );
      final (code, output) = await run(['unknown'], const {});
      expect(code, 1);
      expect(output, contains('Usage'));
    });
  });
}
