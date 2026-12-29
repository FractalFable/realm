import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

/// What the app needs before anybody is signed in. Think twice before you add
/// something here: everyone on the internet can use it.
const _public = {'/api/v1/corsair/config', '/api/v1/players/register'};

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('a stranger reaches nothing but what signing in needs', () async {
    final server = await openCorsairServer(
      postgres,
      registrationMode: .inviteOnly,
      cardPack: CardPackManifest(
        packId: 'own',
        name: 'Own',
        version: '1',
        cards: [
          CardDefinition(
            id: 'OWN-001',
            name: 'Own Leader',
            type: .leader,
            colors: const {.green},
            power: 5000,
            life: 5,
          ),
        ],
      ),
    );
    // From the source, so that a new endpoint is in here from the start.
    final endpoints = [
      for (final file in Directory(
        '../../packages/corsair_protocol/lib/src',
      ).listSync().whereType<File>())
        for (final match in RegExp(
          r"\.(get|post|put|patch|delete)\(\s*'(/api/[^']+)'",
        ).allMatches(file.readAsStringSync()))
          (match[1]!.toUpperCase(), match[2]!),
    ];
    expect(endpoints.length, greaterThan(20));
    expect({for (final (_, path) in endpoints) path}, containsAll(_public));

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    for (final (method, path) in endpoints) {
      if (_public.contains(path)) {
        continue;
      }
      final request = await client.open(method, '127.0.0.1', server.port, path);
      request.headers.set('sec-fetch-site', 'same-origin');
      if (method != 'GET') {
        request.headers.contentType = ContentType.json;
        request.write('{}');
      }
      final response = await request.close();
      final body = await utf8.decodeStream(response);
      expect(response.statusCode, 401, reason: '$method $path: $body');
    }

    final stranger = server.openBrowser();
    for (final connect in [
      stranger.connectLive,
      () => stranger.connectMatch('00000000-0000-4000-8000-000000000000'),
    ]) {
      await expectLater(connect(), throwsA(isA<WebSocketException>()));
    }
    final refused = await stranger.call(
      registerPlayer,
      const RegisterPlayerRequest(
        email: 'stranger@example.com',
        password: testPassword,
        handle: 'Stranger',
      ),
    );
    expect(refused.errorOrNull?.code, ApiErrorCode.forbidden);
  });
}
