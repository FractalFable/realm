import 'dart:async';
import 'dart:convert';

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair/src/corsair_start.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

/// A server for one browser, which shows its [pack] only to players.
class _Server {
  CardPackManifest? pack = lanternPack();
  bool isSignedIn = false;
  bool isGone = false;

  /// Whether it cannot give its cards for the moment.
  bool isBusy = false;

  /// What the answer with the decks waits for.
  Future<void>? decksPause;

  /// Whether the browser keeps the session after signing in.
  bool keepsSession = true;
  final invites = <String?>[];

  static const _session = SessionDto(
    accountId: 'ana',
    email: 'ana@example.com',
    role: .member,
    idleMinutes: 60,
  );

  ApiClient connect() {
    final http = MockClient((request) async {
      if (isGone) {
        throw ClientException('No connection.');
      }
      if (isBusy && request.url.path == getCardPack.path) {
        return Response('', 503);
      }
      if (request.url.path == listDecks.path) {
        await decksPause;
        return Response(
          jsonEncode(DeckListResponse(decks: const []).toJson()),
          200,
        );
      }
      final answer = _answer(request);
      return answer == null
          ? Response(
              jsonEncode(
                ApiError(code: .unauthorized, message: 'Sign in.').toJson(),
              ),
              401,
            )
          : Response(jsonEncode(answer), 200);
    });
    return ApiClient(
      config: ClientEndpointConfig.resolve(
        webOrigin: Uri.parse('http://localhost'),
      ),
      httpClient: http,
    );
  }

  Map<String, Object?>? _answer(Request request) {
    final path = request.url.path;
    if (path == '/api/v1/bootstrap') {
      return AppBootstrap(
        branding: AppBranding(name: 'Example', primaryColorArgb: 0xFF0A0B0C),
      ).toJson();
    }
    if (path == getCorsairConfig.path) {
      return const CorsairConfigDto(registrationMode: .inviteOnly).toJson();
    }
    if (path == resumeSession.path) {
      return ResumedSessionDto(isSignedIn ? _session : null).toJson();
    }
    if (path == acceptInvite.path) {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      if (body['token'] != 'token-1') {
        return null;
      }
      isSignedIn = true;
      return _session.toJson();
    }
    if (path == signIn.path || path == registerPlayer.path) {
      isSignedIn = keepsSession;
      if (path == registerPlayer.path) {
        final body = jsonDecode(request.body) as Map<String, Object?>;
        invites.add(body['inviteCode'] as String?);
      }
      return _session.toJson();
    }
    if (path == getCardPack.path && (isSignedIn || pack == null)) {
      return CardPackResponse(
        pack: pack,
        catalogFingerprint: buildDefaultCorsairCatalog(customPack: pack)
            .fingerprint,
      ).toJson();
    }
    if (path == getCardVersion.path && isSignedIn) {
      return CardVersionResponse(
        catalogFingerprint: buildDefaultCorsairCatalog(customPack: pack)
            .fingerprint,
      ).toJson();
    }
    if (path == signOut.path) {
      isSignedIn = false;
      return {};
    }
    return path == getMyProfile.path
        ? const PlayerProfileDto(
            accountId: 'ana',
            handle: 'Ana',
            avatarSeed: 1,
            mmrCasual: 1000,
            mmrRanked: 1000,
            wins: 0,
            losses: 0,
          ).toJson()
        : null;
  }
}

/// Remembers which connections the app opens through it.
class _Session extends ServerSession {
  final sockets = <Uri>[];

  @override
  Future<Never> connect(Uri url) {
    sockets.add(url);
    return Future.error(StateError('No connection.'));
  }

  @override
  Map<String, String>? headersFor(Uri url) => {'cookie': 'for ${url.path}'};
}

void main() {
  late MemoryAppStorage storage;
  late _Server server;
  setUp(() {
    storage = MemoryAppStorage();
    server = _Server();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(
    WidgetTester tester, {
    String address = '/',
    ServerSession session = const ServerSession(),
  }) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.defaultRouteNameTestValue = address;
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final opening = await CorsairOpening.load(server.connect(), storage);
    await tester.pumpWidget(
      CorsairStart(
        key: UniqueKey(),
        config: ClientEndpointConfig.resolve(
          webOrigin: Uri.parse('http://localhost'),
        ),
        storage: storage,
        session: session,
        opening: opening,
        openApi: server.connect,
      ),
    );
    await settle(tester);
  }

  Finder field(String name) => find.descendant(
    of: find.byKey(ValueKey('corsair_auth_${name}_field')),
    matching: find.byType(EditableText),
  );

  Future<void> submit(WidgetTester tester, {String? handle}) async {
    await tester.enterText(field('email'), 'ana@example.com');
    if (handle != null) {
      await tester.enterText(field('handle'), handle);
    }
    await tester.enterText(field('password'), 'seven calm harbors');
    await tester.tap(find.byKey(const ValueKey('corsair_auth_submit_button')));
    await settle(tester);
  }

  final app = find.byType(CorsairApp);
  final signInPage = find.byType(CorsairSignInScreen);
  String gameOf(WidgetTester tester) =>
      tester.widget<CorsairApp>(app).dependencies.initialCatalog!.rules.id;

  testWidgets('guests sign in first, and then the game opens', (tester) async {
    await start(tester, address: CorsairRoutes.profile);
    expect(app, findsNothing);
    expect(signInPage, findsOneWidget);
    expect(
      RealmStyle.of(tester.element(signInPage)).isInk,
      isTrue,
      reason: 'the same look as in the game',
    );
    expect(find.textContaining('Example'), findsWidgets);
    expect(
      find.byKey(const ValueKey('corsair_auth_solo_button')),
      findsNothing,
    );

    await submit(tester);
    expect(gameOf(tester), 'lanterns');
    expect(
      find.byType(CorsairProfileScreen),
      findsOneWidget,
      reason: 'the page that the address asks for',
    );
  });

  testWidgets('every connection belongs to the player', (tester) async {
    server.isSignedIn = true;
    final session = _Session();
    await start(tester, session: session);
    expect(session.sockets.toSet(), {
      Uri.parse('ws://localhost$lobbyLiveUpdatesPath'),
    });

    final CorsairApp(:dependencies) = tester.widget(app);
    session.sockets.clear();
    await expectLater(
      dependencies.matchRepository!.connect('m1'),
      throwsStateError,
    );
    expect(
      session.sockets,
      contains(Uri.parse('ws://localhost${matchWebSocketPath('m1')}')),
    );

    final url = Uri.parse('http://localhost/a.png');
    expect(
      CardPictureHeaders.of(
        tester.element(find.byType(CorsairLobbyScreen)),
        url,
      ),
      {'cookie': 'for /a.png'},
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('players do not see the sign-in page', (tester) async {
    server.isSignedIn = true;
    await start(tester);
    expect(gameOf(tester), 'lanterns');
    expect(signInPage, findsNothing);

    // Also without a connection.
    server.isGone = true;
    await start(tester);
    expect(gameOf(tester), 'lanterns');
  });

  testWidgets('signing out takes the cards away until the next time', (
    tester,
  ) async {
    server.isSignedIn = true;
    await start(tester, address: CorsairRoutes.profile);
    final before = tester.widget(app);
    await tester
        .element(find.byType(CorsairProfileScreen))
        .read<PlayerAuthCubit>()
        .signOut();
    await settle(tester);
    expect(app, findsNothing);
    expect(signInPage, findsOneWidget);
    expect(storage.read('card_pack'), isNull);

    await submit(tester);
    expect(tester.widget(app), isNot(same(before)));
    expect(gameOf(tester), 'lanterns');
    expect(find.byType(CorsairLobbyScreen), findsOneWidget);
  });

  testWidgets('an invite link creates an account, then opens the profile', (
    tester,
  ) async {
    await start(tester, address: '/invite/code-1');
    await submit(tester, handle: 'Ana');
    expect(server.invites, ['code-1']);
    expect(gameOf(tester), 'lanterns');
    expect(find.byType(CorsairProfileScreen), findsOneWidget);
  });

  testWidgets('a link for a new password signs in, then opens the profile', (
    tester,
  ) async {
    for (final isOpenAlready in [false, true]) {
      server.isSignedIn = false;
      storage = MemoryAppStorage();
      await start(tester, address: isOpenAlready ? '/' : '/reset/token-1');
      if (isOpenAlready) {
        await tester.binding.handlePushRoute('/reset/token-1');
        await settle(tester);
      }
      expect(find.byType(CorsairResetPasswordScreen), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('corsair_password_new_field')),
        'seven calm harbors',
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_password_submit_button')),
      );
      await settle(tester);
      expect(gameOf(tester), 'lanterns');
      expect(find.byType(CorsairProfileScreen), findsOneWidget);
    }
  });

  testWidgets('a link for a new password can be left for signing in', (
    tester,
  ) async {
    await start(tester, address: '/reset/old');
    await tester.tap(
      find.byKey(const ValueKey('corsair_password_cancel_button')),
    );
    await settle(tester);
    expect(signInPage, findsOneWidget);
    await submit(tester);
    expect(find.byType(CorsairProfileScreen), findsOneWidget);
  });

  testWidgets('an address opened on the sign-in page counts', (tester) async {
    await start(tester);
    Future<void> open(String address) async {
      await tester.binding.handlePushRoute(address);
      await settle(tester);
    }

    await open('/invite/code-2');
    expect(field('handle'), findsOneWidget);
    await open(CorsairRoutes.profile);
    expect(field('handle'), findsNothing);
    await submit(tester);
    expect(find.byType(CorsairProfileScreen), findsOneWidget);

    // The app has a router for that.
    await open(CorsairRoutes.lobby);
    expect(find.byType(CorsairLobbyScreen), findsOneWidget);
  });

  testWidgets('cards that do not come after signing in can be asked again', (
    tester,
  ) async {
    await start(tester);
    server.isBusy = true;
    await submit(tester);
    expect(app, findsNothing);
    final retry = find.byKey(const ValueKey('corsair_start_retry'));
    await tester.tap(retry);
    await settle(tester);
    expect(retry, findsOneWidget);

    server.isBusy = false;
    await tester.tap(retry);
    await settle(tester);
    expect(gameOf(tester), 'lanterns');
  });

  testWidgets('a session that the browser loses leads back to signing in', (
    tester,
  ) async {
    server.keepsSession = false;
    await start(tester);
    await submit(tester);
    expect(signInPage, findsOneWidget);
    server.keepsSession = true;
    await submit(tester);
    expect(gameOf(tester), 'lanterns');
  });

  test('decks that come after signing out are not kept', () async {
    server.isSignedIn = true;
    final api = server.connect();
    addTearDown(api.close);
    final app = CorsairDependencies.live(
      ClientEndpointConfig.resolve(webOrigin: Uri.parse('http://localhost')),
      api: api,
      session: const ServerSession(),
      cards: (await ServerCards.load(api, storage))!,
      storage: storage,
    );
    app.sessionStatus!.accountId = 'ana';
    await app.deckRepository.listDecks();
    expect(storage.read('account_decks'), isNotNull);

    final pause = Completer<void>();
    server.decksPause = pause.future;
    final late = app.deckRepository.listDecks();
    await app.authRepository.signOut();
    pause.complete();
    await late;
    expect(storage.read('account_decks'), isNull);
  });

  testWidgets('without own cards guests can play', (tester) async {
    server.pack = null;
    await start(tester);
    expect(gameOf(tester), isNot('lanterns'));
    expect(signInPage, findsNothing);

    // And signing out leaves the app as it is.
    server.isSignedIn = true;
    await start(tester, address: CorsairRoutes.profile);
    final before = tester.widget(app);
    await tester
        .element(find.byType(CorsairProfileScreen))
        .read<PlayerAuthCubit>()
        .signOut();
    await settle(tester);
    expect(tester.widget(app), same(before));
  });
}
