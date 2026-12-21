import 'dart:convert';
import 'dart:io';

import 'package:relic/relic.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

final _bootstrap = VenueBootstrap(
  branding: VenueBranding(name: 'Example Venue', primaryColorArgb: 0xFF6B2D5C),
);

File _tempFile(String content) {
  final dir = Directory.systemTemp.createTempSync('menu_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  return File('${dir.path}/menu.json')..writeAsStringSync(content);
}

Future<(int, MenuDto)> _getMenu(MenuRepository? menu) async {
  final app = createTavernServerApp(_bootstrap, menu: menu);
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
      InMemoryMenuRepository.fromFile(File('example/menu.json')),
    );
    expect(status, 200);
    expect(menu.categories.map((c) => c.id), ['drinks', 'kitchen']);
    final items = menu.categories.expand((c) => c.items);
    expect(items.where((i) => !i.isAvailable), hasLength(1));
  });

  test('serves an empty menu when none is configured', () async {
    final (status, menu) = await _getMenu(null);
    expect(status, 200);
    expect(menu.categories, isEmpty);
  });

  test('refuses a broken menu file and names it', () {
    for (final bad in ['', '[]', '{}', '{"categories":[{"id":1}]}']) {
      expect(
        () => InMemoryMenuRepository.fromFile(_tempFile(bad)),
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
