import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('an order remembers who makes each item', () async {
    const none = EmptyPayload();
    final venue = await openVenue(postgres);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: null),
    );
    final tables = (await venue.boss.call(getTables, none)).valueOrNull!.tables;
    final menu = (await venue.guest.call(getMenu, none)).valueOrNull!;
    final items = [
      for (final station in PrepStation.values.reversed)
        menu.categories
            .firstWhere((category) => category.station == station)
            .items
            .firstWhere((item) => item.isAvailable),
    ];
    final order = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        tableCode: tables.single.code,
        token: .random(),
        items: [
          for (final item in items)
            OrderItemRequest(itemId: item.id, quantity: 1),
        ],
        note: null,
        expectedTotal: Money(
          minorUnits: items.fold(0, (sum, item) => sum + item.price.minorUnits),
          currencyCode: 'EUR',
        ),
      ),
    );
    expect(order.isOk, isTrue);
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    final rows = await pool.execute(
      'SELECT item_id::text, station FROM order_lines ORDER BY position',
    );
    expect(rows, [
      [items.first.id, 'kitchen'],
      [items.last.id, 'bar'],
    ]);
  });

  test('orders and menus from before are all for the bar', () async {
    final before = Directory.systemTemp.createTempSync('tavern_migrations_');
    addTearDown(() => before.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0010') < 0) {
        file.copySync('${before.path}/$name');
      }
    }
    final url = postgres.url(await postgres.createDatabase());
    final pool = openDatabase(url);
    addTearDown(pool.close);
    final auth = authMigrations(
      Directory('../../packages/realm_auth/migrations'),
    );
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('tavern', before),
    ]);
    await pool.executeAll('''
INSERT INTO menu_categories (id, position, name)
  VALUES ('soups', 0, '{"en": "Soups"}');
INSERT INTO venue_tables (name, code) VALUES ('1', 'abcdefghijklmnopqrstuv');
INSERT INTO bills (table_id, currency_code) SELECT id, 'EUR' FROM venue_tables;
INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT id, '1', sha256('a') FROM bills;
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
  SELECT id, 0, 'soup', '{"en": "Soup"}', 1, 400 FROM orders;''');
    // Someone who is reading meanwhile, such as a backup, still sees all rows.
    final reader = await Connection.openFromUrl(url);
    addTearDown(reader.close);
    await reader.execute('BEGIN ISOLATION LEVEL REPEATABLE READ');
    await reader.execute('SELECT count(*) FROM shifts');
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('tavern', Directory('migrations')),
    ]);
    for (final table in ['order_lines', 'menu_categories']) {
      final count = await reader.execute('SELECT count(*) FROM $table');
      expect(count.single.single, 1, reason: table);
    }
    await reader.execute('COMMIT');
    final rows = await pool.execute('''
SELECT c.station, l.station FROM menu_categories c, order_lines l''');
    expect(rows.single, ['bar', 'bar']);
  });
}
