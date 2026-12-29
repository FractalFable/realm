import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

const _createBeers = 'CREATE TABLE beers (name text PRIMARY KEY);';

void main() {
  late TestPostgres postgres;
  late Pool<void> db;
  late Directory dir;

  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());
  setUp(() async {
    db = await postgres.openEmptyDatabase();
    dir = Directory.systemTemp.createTempSync('migrator_test');
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  MigrationSource source(Map<String, String> files, [String name = 'app']) {
    final folder = Directory('${dir.path}/$name');
    if (folder.existsSync()) {
      folder.deleteSync(recursive: true);
    }
    folder.createSync();
    files.forEach(
      (file, sql) => File('${folder.path}/$file').writeAsStringSync(sql),
    );
    return MigrationSource.fromDirectory(name, folder);
  }

  Future<Object?> value(String sql) async =>
      (await db.execute(sql)).single.single;

  test('applies files with several statements in order, once', () async {
    final app = source({
      '0002_add_stout.sql': "INSERT INTO beers VALUES ('stout');",
      '0001_beers.sql': "$_createBeers INSERT INTO beers VALUES ('lager');",
    });
    expect(await migrate(db, [app]), [
      'app/0001_beers.sql',
      'app/0002_add_stout.sql',
    ]);
    expect(await migrate(db, [app]), isEmpty);
    expect(await value('SELECT count(*) FROM beers'), 2);
  });

  test('opens a database with its migrations applied', () async {
    final url = postgres.url(await postgres.createDatabase());
    final opened = await openMigratedDatabase(url, [
      source({'0001_beers.sql': _createBeers}),
    ]);
    addTearDown(opened.close);
    expect(await opened.execute('SELECT * FROM beers'), isEmpty);

    // The error stays the one of the migration.
    await expectLater(
      openMigratedDatabase(url, [
        source({'0001_beers.sql': '$_createBeers -- edited'}),
      ]),
      throwsStateError,
    );
  });

  test('sources number their files separately and run in list order', () async {
    final shared = source({'0001_beers.sql': _createBeers}, 'shared');
    final app = source({
      '0001_use_shared.sql': "INSERT INTO beers VALUES ('lager');",
    });
    expect(await migrate(db, [shared, app]), [
      'shared/0001_beers.sql',
      'app/0001_use_shared.sql',
    ]);
  });

  test('a failing file is undone, and works once it is fixed', () async {
    const good = {'0001_beers.sql': _createBeers};
    final broken = source({
      ...good,
      '0002_ales.sql': 'CREATE TABLE ales (); SELECT nonsense;',
    });
    await expectLater(
      migrate(db, [broken]),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(contains('app/0002_ales.sql'), contains('nonsense')),
        ),
      ),
    );
    expect(await value("SELECT to_regclass('ales')::text"), isNull);
    expect(await value('SELECT count(*) FROM schema_migrations'), 1);

    final fixed = source({...good, '0002_ales.sql': 'CREATE TABLE ales ();'});
    expect(await migrate(db, [fixed]), ['app/0002_ales.sql']);
  });

  test('two servers starting together apply each file once', () async {
    final app = source({
      '0001_beers.sql': 'SELECT pg_sleep(0.3); $_createBeers',
    });
    final ran = await Future.wait([
      migrate(db, [app]),
      migrate(db, [app]),
    ]);
    expect(ran.expand((files) => files), ['app/0001_beers.sql']);
  });

  test('refuses an applied file that was edited', () async {
    await migrate(db, [
      source({'0001_beers.sql': _createBeers}),
    ]);
    await expectLater(
      migrate(db, [
        source({'0001_beers.sql': '$_createBeers -- edited'}),
      ]),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('app/0001_beers.sql was edited'),
        ),
      ),
    );
    // Windows line endings are not an edit.
    await migrate(db, [
      source({'0001_beers.sql': _createBeers, '0002_two.sql': 'SELECT 1;\n'}),
    ]);
    expect(
      await migrate(db, [
        source({
          '0001_beers.sql': _createBeers,
          '0002_two.sql': 'SELECT 1;\r\n',
        }),
      ]),
      isEmpty,
    );
  });

  test('an older server starts on a newer database', () async {
    const old = {'0001_beers.sql': _createBeers};
    await migrate(db, [
      source({...old, '0002_ales.sql': 'CREATE TABLE ales ();'}),
    ]);
    expect(await migrate(db, [source(old)]), isEmpty);
  });

  test('builds an index concurrently outside a transaction', () async {
    final app = source({
      '0001_beers.sql': _createBeers,
      '0002_index.sql':
          '-- realm:no-transaction\n'
          'CREATE INDEX CONCURRENTLY beers_upper ON beers (upper(name));',
    });
    expect(await migrate(db, [app]), hasLength(2));
    expect(await value("SELECT to_regclass('beers_upper')::text"), isNotNull);
  });

  test('two servers starting together build a concurrent index once', () async {
    final app = source({
      '0001_beers.sql':
          '$_createBeers INSERT INTO beers '
          "SELECT 'beer ' || n FROM generate_series(1, 300000) n;",
      '0002_index.sql':
          '-- realm:no-transaction\n'
          'CREATE INDEX CONCURRENTLY beers_upper ON beers (upper(name));',
    });
    final ran = await Future.wait([
      migrate(db, [app]),
      migrate(db, [app]),
    ]);
    expect(ran.expand((files) => files), hasLength(2));
    expect(
      await value(
        "SELECT indisvalid FROM pg_index WHERE indexrelid = 'beers_upper'::regclass",
      ),
      isTrue,
    );
  });

  test('a failed concurrent index says what to clean up', () async {
    final app = source({
      '0001_beers.sql':
          'CREATE TABLE beers (name text); '
          "INSERT INTO beers VALUES ('lager'), ('lager');",
      '0002_index.sql':
          '-- realm:no-transaction\n'
          'CREATE UNIQUE INDEX CONCURRENTLY beers_name ON beers (name);',
    });
    await expectLater(
      migrate(db, [app]),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(contains('app/0002_index.sql'), contains('DROP INDEX')),
        ),
      ),
    );
    await db.execute('DROP INDEX CONCURRENTLY IF EXISTS beers_name');
    await db.execute('DELETE FROM beers');
    expect(await migrate(db, [app]), ['app/0002_index.sql']);
  });

  test('refuses a file that ends its transaction, but not a function', () {
    for (final sql in [
      'BEGIN; $_createBeers COMMIT;',
      '$_createBeers\ncommit work;',
      'ROLLBACK;',
      'END TRANSACTION;',
      '$_createBeers ROLLBACK',
      '$_createBeers COMMIT -- done',
      '$_createBeers COMMIT AND CHAIN;',
    ]) {
      expect(() => source({'0001_a.sql': sql}), throwsStateError, reason: sql);
    }
    source({
      '0001_a.sql':
          'CREATE FUNCTION one() RETURNS int LANGUAGE plpgsql AS '
          r'$$ BEGIN RETURN 1; END; $$;',
    });
  });

  test('never records a file that ended its transaction unnoticed', () async {
    for (final end in ['END;', '/* done */ ROLLBACK;', '/* done */ COMMIT']) {
      final pool = await postgres.openEmptyDatabase();
      addTearDown(pool.close);
      await expectLater(
        migrate(pool, [
          source({'0001_beers.sql': '$_createBeers $end'}),
        ]),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('app/0001_beers.sql ended its own transaction'),
          ),
        ),
        reason: end,
      );
      final recorded = await pool.execute('SELECT * FROM schema_migrations');
      expect(recorded, isEmpty, reason: end);
    }
  });

  test('names the file when the connection is lost', () async {
    final app = source({
      '0001_beers.sql': 'SELECT pg_terminate_backend(pg_backend_pid());',
    });
    await expectLater(
      migrate(db, [app]),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('app/0001_beers.sql failed'),
        ),
      ),
    );
  });

  test('refuses bad file names, gaps, duplicates, and empty folders', () {
    for (final names in [
      ['1_short.sql'],
      ['0001_Upper.sql'],
      ['0002_gap.sql'],
      ['0001_a.sql', '0001_b.sql'],
      ['notes.txt'],
      <String>[],
    ]) {
      expect(
        () => source({for (final name in names) name: 'SELECT 1;'}),
        throwsStateError,
        reason: '$names',
      );
    }
    expect(
      () => MigrationSource.fromDirectory('app', Directory('${dir.path}/no')),
      throwsStateError,
    );
  });

  test('a schema dump shows tables but not the migrator table', () async {
    final name = await postgres.createDatabase();
    final pool = openDatabase(postgres.url(name));
    addTearDown(pool.close);
    await migrate(pool, [
      source({'0001_beers.sql': _createBeers}),
    ]);
    final dump = await postgres.dumpSchema(name);
    expect(dump, contains('CREATE TABLE public.beers ('));
    expect(dump, isNot(contains('schema_migrations')));
  });
}
