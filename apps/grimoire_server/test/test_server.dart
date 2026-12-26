import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:grimoire_server/grimoire_server.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:relic/relic.dart' show RelicAppIOServeEx;
import 'package:test/test.dart';

const password = 'harbor-lantern-compass-42';

final config = GrimoireServerConfig(
  branding: AppBranding(name: 'Example Grimoire', primaryColorArgb: 0xFF283593),
);

/// Calls the server as the app in a browser does, with its cookies.
class TestBrowser(final int _port) {
  final HttpClient _client = HttpClient();
  final Map<String, String> _cookies = {};

  Future<ApiResult<Res>> call<Req, Res>(
    Endpoint<Req, Res> endpoint,
    Req body, {
    String site = 'same-origin',
  }) => send(endpoint, jsonEncode(endpoint.encodeRequest(body)), site: site);

  Future<ApiResult<Res>> send<Req, Res>(
    Endpoint<Req, Res> endpoint,
    String body, {
    String site = 'same-origin',
  }) async {
    final request = await _client.open(
      endpoint.method.wireName,
      '127.0.0.1',
      _port,
      endpoint.path,
    );
    request.headers
      ..set('sec-fetch-site', site)
      ..set(
        'cookie',
        [for (final e in _cookies.entries) '${e.key}=${e.value}'].join('; '),
      );
    if (endpoint.method != .get) {
      request.headers.contentType = ContentType.json;
      request.write(body);
    }
    final response = await request.close();
    for (final cookie in response.cookies) {
      _cookies[cookie.name] = cookie.value;
    }
    final json =
        jsonDecode(await utf8.decodeStream(response)) as Map<String, Object?>;
    return response.statusCode == 200
        ? Ok(endpoint.decodeResponse(json))
        : Err(ApiError.fromJson(json));
  }

  void close() => _client.close(force: true);
}

typedef TestServer = ({
  int port,
  GrimoireDatabase database,
  TestBrowser Function() open,
});

/// Starts a server with an empty database.
Future<TestServer> startServer(TestPostgres postgres) async {
  final database = await GrimoireDatabase.open(
    postgres.url(await postgres.createDatabase()),
    migrations: Directory('migrations'),
    authMigrationsFolder: Directory('../../packages/realm_auth/migrations'),
  );
  final app = createGrimoireServerApp(config, database: database);
  final server = await app.serve(
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
  addTearDown(() async {
    await app.close();
    await database.close();
  });
  TestBrowser open() {
    final browser = TestBrowser(server.port);
    addTearDown(browser.close);
    return browser;
  }

  return (port: server.port, database: database, open: open);
}

/// Signs [email] in with the setup link, or else with an invite.
Future<TestBrowser> signUp(TestServer server, String email) async {
  final browser = server.open();
  final setup = await server.database.auth.newSetupToken();
  final result = setup != null
      ? await browser.call(
          completeSetup,
          CompleteSetupRequest(token: setup, email: email, password: password),
        )
      : await browser.call(
          acceptInvite,
          AcceptInviteRequest(
            token: (await server.database.accounts.createFromHost(email))
                .valueOrNull!
                .token,
            password: password,
          ),
        );
  expect(result.valueOrNull?.email, email);
  return browser;
}

String bytes(int length, [int value = 7]) =>
    base64Encode(Uint8List(length)..fillRange(0, length, value));

VaultKeysDto keys({String? vaultId, int revision = 0, int fill = 1}) =>
    VaultKeysDto(
      vaultId: vaultId ?? newBlobId(),
      revision: revision,
      cipherSuite: .xchacha20Poly1305,
      memoryKiB: 19456,
      iterations: 2,
      parallelism: 1,
      saltBase64: bytes(16),
      passphraseKey: SealedKeyDto(
        nonceBase64: bytes(24, fill),
        ciphertextBase64: bytes(48, fill),
      ),
      recoveryKey: SealedKeyDto(
        nonceBase64: bytes(24, 9),
        ciphertextBase64: bytes(48, 9),
      ),
    );

EncryptedBlobEnvelope blob(
  String vaultId, {
  String? id,
  int revision = 0,
  int fill = 1,
  int size = 40,
}) => EncryptedBlobEnvelope(
  blobId: id ?? newBlobId(),
  vaultId: vaultId,
  revision: revision,
  cipherSuite: .xchacha20Poly1305,
  keyVersion: 1,
  nonceBase64: bytes(24, fill),
  ciphertextBase64: bytes(size, fill),
  updatedAt: DateTime.utc(2026),
);
