import 'dart:convert';
import 'dart:io';

import 'package:grimoire_server/grimoire_server.dart';
import 'package:realm_core/realm_core.dart';
import 'package:relic/relic.dart';
import 'package:test/test.dart';

import 'test_server.dart';

Future<({int statusCode, Map<String, Object?> body})> _getJson(
  HttpClient client,
  int port,
  String path,
) async {
  final request = await client.getUrl(
    Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path),
  );
  final response = await request.close();
  final raw = await utf8.decodeStream(response);
  return (
    statusCode: response.statusCode,
    body: jsonDecode(raw) as Map<String, Object?>,
  );
}

void main() {
  test(
    'grimoire_server serves health, bootstrap, and zero-knowledge status',
    () async {
      final app = createGrimoireServerApp(config);
      final server = await app.serve(
        address: InternetAddress.loopbackIPv4,
        port: 0,
      );
      final client = HttpClient();
      addTearDown(() async {
        client.close(force: true);
        await app.close();
      });

      final health = await _getJson(client, server.port, '/health');
      expect(health.statusCode, 200);
      expect(health.body['service'], 'grimoire_server');

      final boot = await _getJson(client, server.port, '/api/v1/bootstrap');
      expect(boot.statusCode, 200);
      final bootstrap = AppBootstrap.fromJson(boot.body);
      expect(bootstrap.branding, config.branding);
      expect(bootstrap.capabilities.aiAssistantEnabled, isFalse);
      expect(bootstrap.capabilities.enabledModules, {
        'grimoire',
      }, reason: 'without a database it keeps no notes, and has to say so');

      final status = await _getJson(
        client,
        server.port,
        '/api/v1/grimoire/status',
      );
      expect(status.statusCode, 200);
      expect(status.body['app'], 'grimoire');
      expect(status.body['zeroKnowledgeSync'], isFalse);
      expect(
        status.body['supportedCiphers'],
        equals(['xchacha20Poly1305', 'aes256Gcm']),
      );
    },
  );

  test('says that the pages may ask a language model', () {
    bool allowsAi(String origins) =>
        GrimoireServerConfig.fromEnvironment({'AI_ORIGINS': origins}).allowsAi;
    expect(allowsAi(''), isFalse);
    expect(allowsAi('  '), isFalse);
    expect(
      allowsAi('https://api.example.com http://localhost:* http://127.0.0.1:1'),
      isTrue,
    );
  });

  test('settings are read, and wrong ones are explained', () {
    final read = GrimoireServerConfig.fromEnvironment(const {
      'GRIMOIRE_NAME': 'Example Notes',
      'GRIMOIRE_COLOR': '#0A5C36',
      'PUBLIC_URL': 'https://notes.example.com',
      'TRUST_PROXY': 'true',
      'PORT': '9090',
    });
    expect(read.branding.name, 'Example Notes');
    expect(read.branding.primaryColorArgb, 0xFF0A5C36);
    expect(read.publicUrl, Uri.parse('https://notes.example.com'));
    expect(read.trustProxy, isTrue);
    expect(read.port, 9090);
    for (final wrong in const [
      {'GRIMOIRE_COLOR': 'green'},
      {'PUBLIC_URL': 'https://example.com/notes'},
      {'TRUST_PROXY': 'yes'},
      {'PORT': '99999'},
      {'AI_ORIGINS': 'https://ai.example.com/v1'},
      {'AI_ORIGINS': 'https://ai.example.com; script-src *'},
      {'AI_ORIGINS': 'https://ai.example.com,http://localhost:*'},
      {'AI_ORIGINS': 'https://*'},
      {'AI_ORIGINS': '*'},
    ]) {
      expect(
        () => GrimoireServerConfig.fromEnvironment(wrong),
        throwsStateError,
      );
    }
  });
}
