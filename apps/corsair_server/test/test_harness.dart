import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:relic/relic.dart' hide Cookie, Result, SameSite;
import 'package:test/test.dart';

import 'fast_hasher.dart';

/// Strong test password that satisfies `checkNewPassword` (12+ chars, non-common).
const testPassword = 'harbor-lantern-compass-42';

/// Lightweight HTTP/WebSocket test client holding its own cookie jar.
class TestBrowser(final int _port) {
  final HttpClient _client = HttpClient();
  final Map<String, String> _cookies = {};

  /// Last `Set-Cookie` header values observed from the server.
  List<Cookie> lastSetCookies = const [];

  /// Calls typed [endpoint] with [body] as the Corsair client does.
  Future<ApiResult<Res>> call<Req, Res>(
    Endpoint<Req, Res> endpoint,
    Req body, {
    String site = 'same-origin',
  }) async {
    final request = await _client.open(
      endpoint.method.wireName,
      '127.0.0.1',
      _port,
      endpoint.path,
    );
    request.headers.set('sec-fetch-site', site);
    if (_cookies.isNotEmpty) {
      request.headers.set('cookie', _cookieHeader);
    }
    if (endpoint.method != .get && endpoint.method != .delete) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(endpoint.encodeRequest(body))));
    }
    final response = await request.close();
    lastSetCookies = response.cookies;
    for (final cookie in response.cookies) {
      if (cookie.value.isEmpty) {
        _cookies.remove(cookie.name);
      } else {
        _cookies[cookie.name] = cookie.value;
      }
    }
    final raw = await utf8.decodeStream(response);
    final json = jsonDecode(raw) as Map<String, Object?>;
    return response.statusCode == 200
        ? Ok(endpoint.decodeResponse(json))
        : Err(ApiError.fromJson(json));
  }

  /// Sends a raw GET request and returns `(statusCode, decodedJson)`.
  Future<(int, Map<String, Object?>)> getJson(String path) async {
    final request = await _client.get('127.0.0.1', _port, path);
    if (_cookies.isNotEmpty) {
      request.headers.set('cookie', _cookieHeader);
    }
    final response = await request.close();
    final raw = await utf8.decodeStream(response);
    return (response.statusCode, jsonDecode(raw) as Map<String, Object?>);
  }

  /// Connects to the general live-updates WebSocket (`/api/v1/ws`).
  Future<WebSocket> connectLive({String site = 'same-origin'}) =>
      WebSocket.connect(
        'ws://127.0.0.1:$_port/api/v1/ws',
        headers: {'sec-fetch-site': site, 'cookie': _cookieHeader},
      );

  /// Connects to the authoritative match WebSocket (`/api/v1/matches/:id/ws`).
  Future<WebSocket> connectMatch(
    String matchId, {
    String site = 'same-origin',
  }) => WebSocket.connect(
    'ws://127.0.0.1:$_port${matchWebSocketPath(matchId)}',
    headers: {'sec-fetch-site': site, 'cookie': _cookieHeader},
  );

  /// Connects where a device shares its match.
  Future<WebSocket> connectShare(
    String matchId, {
    String site = 'same-origin',
  }) => WebSocket.connect(
    'ws://127.0.0.1:$_port${shareMatchPath(matchId)}',
    headers: {'sec-fetch-site': site, 'cookie': _cookieHeader},
  );

  String get _cookieHeader =>
      _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  /// Closes underlying HTTP sockets.
  void close() => _client.close(force: true);
}

/// Running test server handle backed by a fresh Postgres database.
typedef RunningCorsairServer = ({
  int port,
  CorsairDatabase database,
  TestBrowser Function() openBrowser,
});

/// Boots a migrated Corsair server bound to an ephemeral loopback port.
Future<RunningCorsairServer> openCorsairServer(
  TestPostgres postgres, {
  RegistrationMode registrationMode = .open,
  String? cardPackUrl,
  CardPackManifest? cardPack,
  String? databaseName,
  String resourceLabel = 'Energy',
  String name = 'Corsair',
  int primaryColorArgb = 0xFF1D4ED8,
  Duration disconnectGrace = const Duration(seconds: 90),
  Duration? turnLimit = const Duration(minutes: 4),
  Duration emoteCooldown = MatchEmote.cooldown,
  int maxInboundBytes = 16 * 1024,
  int maxMessagesPerWindow = 60,
  Duration rateLimitWindow = const Duration(seconds: 5),
  Duration sessionCheck = const Duration(seconds: 30),
  Duration staleRoomTtl = const Duration(minutes: 30),
  SharedMatchHub? sharedMatches,
  DateTime Function() clock = DateTime.now,
}) async {
  final databaseUrl = postgres.url(
    databaseName ?? await postgres.createDatabase(),
  );
  final config = CorsairServerConfig(
    registrationMode: registrationMode,
    cardPackUrl: cardPackUrl,
    resourceLabel: resourceLabel,
    name: name,
    primaryColorArgb: primaryColorArgb,
    turnLimit: turnLimit,
    databaseUrl: databaseUrl,
  );
  final database = (await CorsairDatabase.open(
    {'DATABASE_URL': databaseUrl},
    config: config,
    catalog: buildDefaultCorsairCatalog(customPack: cardPack),
    defaultMigrations: Directory('migrations'),
    defaultAuthMigrations: Directory('../../packages/realm_auth/migrations'),
    disconnectGrace: disconnectGrace,
    emoteCooldown: emoteCooldown,
    hasher: const FastHasher(),
    maxInboundBytes: maxInboundBytes,
    maxMessagesPerWindow: maxMessagesPerWindow,
    rateLimitWindow: rateLimitWindow,
    sessionCheck: sessionCheck,
    staleRoomTtl: staleRoomTtl,
    clock: clock,
  ))!;

  // Tests say themselves when time passes.
  await database.tournaments.open(interval: const Duration(days: 1));
  final app = createCorsairServerApp(
    config: config,
    cardPack: cardPack,
    auth: database.auth,
    registration: database.registration,
    profiles: database.profiles,
    decks: database.decks,
    cardLists: database.cardLists,
    saves: database.saves,
    rooms: database.rooms,
    matchmaking: database.matchmaking,
    arena: database.arena,
    tournaments: database.tournaments,
    matches: database.matches,
    live: database.live,
    onlinePlayers: database.onlinePlayers,
    matchSockets: database.matchSockets,
    sharedMatches: sharedMatches ?? database.sharedMatches,
  );

  final server = await app.serve(
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
  addTearDown(() async {
    await database.matchSockets.close();
    await app.close();
    await database.close();
  });

  TestBrowser openBrowser() {
    final browser = TestBrowser(server.port);
    addTearDown(browser.close);
    return browser;
  }

  return (port: server.port, database: database, openBrowser: openBrowser);
}

/// Registers a new player browser and asserts registration succeeds.
Future<(TestBrowser, SessionDto)> registerTestPlayer(
  RunningCorsairServer server, {
  required String email,
  required String handle,
  String password = testPassword,
}) async {
  final browser = server.openBrowser();
  final result = await browser.call(
    registerPlayer,
    RegisterPlayerRequest(email: email, password: password, handle: handle),
  );
  expect(
    result.isOk,
    isTrue,
    reason: 'Registration failed: ${result.errorOrNull}',
  );
  return (browser, result.valueOrNull!);
}

/// Saves a tournament-legal starter deck for [browser] and returns its DTO.
Future<SavedDeckDto> saveStarterDeck(
  TestBrowser browser, {
  CardColor color = .red,
  String? name,
}) async {
  final deck = buildStarterDeck(color);
  final result = await browser.call(
    saveDeck,
    SaveDeckRequest(
      name: name ?? deck.name,
      leaderId: deck.leaderId,
      mainDeck: deck.mainDeck,
    ),
  );
  expect(
    result.isOk,
    isTrue,
    reason: 'Save deck failed: ${result.errorOrNull}',
  );
  final saved = result.valueOrNull!;
  expect(saved.isValid, isTrue);
  return saved;
}
