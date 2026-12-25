import 'dart:convert';
import 'dart:io';

import 'package:relic/relic.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

File _tempFile(String content) {
  final dir = Directory.systemTemp.createTempSync('menu_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  return File('${dir.path}/menu.json')..writeAsStringSync(content);
}

Future<(int, MenuDto)> _getMenu(
  MenuRepository? menu, {
  bool hasOptions = false,
}) async {
  final app = createTavernServerApp(
    menu: menu,
    capabilities: () => VenueCapabilities(itemOptionsEnabled: hasOptions),
  );
  final server = await app.serve(
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
  final client = HttpClient();
  addTearDown(() async {
    client.close(force: true);
    await app.close();
  });
  final request = await client.get('127.0.0.1', server.port, getMenu.path);
  final response = await request.close();
  final json = jsonDecode(await utf8.decodeStream(response));
  return (response.statusCode, MenuDto.fromJson(json as Map<String, Object?>));
}

void main() {
  test('serves the example menu, sold-out items included', () async {
    final (status, menu) = await _getMenu(
      InMemoryMenuRepository(readMenuFile(File('example/menu.json'))),
    );
    expect(status, 200);
    expect(menu.categories.map((c) => c.id), ['drinks', 'kitchen']);
    final items = menu.categories.expand((c) => c.items);
    expect(items.where((i) => !i.isAvailable), hasLength(1));
  });

  test('serves choices and extras only to a venue that uses them', () async {
    final price = Money(minorUnits: 40, currencyCode: 'EUR');
    final name = LocalizedText({'en': 'Oat'});
    final menu = MenuDto(
      categories: [
        MenuCategoryDto(
          id: 'drinks',
          name: name,
          items: [
            MenuItemDto(
              id: 'coffee',
              name: name,
              price: price,
              optionGroupIds: const ['milk'],
            ),
          ],
        ),
      ],
      optionGroups: [
        OptionGroupDto(
          id: 'milk',
          name: name,
          min: 1,
          max: 1,
          options: [MenuOptionDto(id: 'oat', name: name, price: price)],
        ),
      ],
    );
    final repository = InMemoryMenuRepository(menu);
    expect(await _getMenu(repository, hasOptions: true), (200, menu));
    expect(await _getMenu(repository), (200, menu.withoutOptions()));
  });

  test('serves an empty menu when none is configured', () async {
    final (status, menu) = await _getMenu(null);
    expect(status, 200);
    expect(menu.categories, isEmpty);
  });

  test('refuses a broken menu file and names it', () {
    for (final bad in ['', '[]', '{}', '{"categories":[{"id":1}]}']) {
      expect(
        () => readMenuFile(_tempFile(bad)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('menu.json'),
          ),
        ),
        reason: bad,
      );
    }
  });
}
