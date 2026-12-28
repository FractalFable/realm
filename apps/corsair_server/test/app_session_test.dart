import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';
import 'package:web_socket/web_socket.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('an app that is no page signs in, and plays online', () async {
    final server = await openCorsairServer(postgres);
    final config = ClientEndpointConfig(
      apiBaseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
    );
    final session = openServerSession(config, MemoryAppStorage());
    final api = ApiClient(config: config, httpClient: session.openHttp());
    addTearDown(api.close);
    Future<String?> player() async => (await api.call(
      resumeSession,
      const EmptyPayload(),
    )).valueOrNull!.session?.email;

    expect(await player(), isNull);
    final registered = await api.call(
      registerPlayer,
      const RegisterPlayerRequest(
        email: 'app@example.com',
        password: testPassword,
        handle: 'AppCaptain',
      ),
    );
    expect(registered.errorOrNull, isNull);
    expect(await player(), 'app@example.com');

    final live = LiveConnection(
      config: config,
      path: '/api/v1/ws',
      connect: session.connect,
    );
    expect(await live.signals.first, isA<LiveConnected>());

    // Against somebody in a browser.
    final (browser, _) = await registerTestPlayer(
      server,
      email: 'browser@example.com',
      handle: 'PageCaptain',
    );
    final ownDeck = buildStarterDeck(.red);
    final saved = await api.call(
      saveDeck,
      SaveDeckRequest(
        name: ownDeck.name,
        leaderId: ownDeck.leaderId,
        mainDeck: ownDeck.mainDeck,
      ),
    );
    await api.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .ranked, deckId: saved.valueOrNull!.id),
    );
    final otherDeck = await saveStarterDeck(browser, color: .blue);
    final paired = await browser.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .ranked, deckId: otherDeck.id),
    );
    final path = matchWebSocketPath(paired.valueOrNull!.matchedMatchId!);
    final url = config.endpoint(path).replace(scheme: 'ws');
    final socket = await session.connect(url);
    expect(await socket.events.first, isA<TextDataReceived>());
    await socket.close();

    expect((await api.call(signOut, const EmptyPayload())).isOk, isTrue);
    expect(await player(), isNull);
    await expectLater(session.connect(url), throwsA(isA<WebSocketException>()));
  });
}
