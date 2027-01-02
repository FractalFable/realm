import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_results/corsair_results.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:web_socket/web_socket.dart';

void main() {
  late MemoryAppStorage storage;
  late LongTexts texts;
  setUp(() {
    storage = MemoryAppStorage();
    texts = StoredLongTexts(storage);
  });

  group('what the server said last time', () {
    final own = CardPackManifest(
      packId: 'own',
      name: 'Example Pack',
      version: '1',
      cards: [
        CardDefinition(
          id: 'OWN-001',
          name: 'Example Card',
          type: .event,
          colors: const {.red},
          cost: 1,
        ),
      ],
    );

    ApiClient server(Future<Response> Function(Request request) answer) {
      final api = ApiClient(
        config: ClientEndpointConfig.resolve(
          webOrigin: Uri.parse('http://localhost'),
        ),
        httpClient: MockClient(answer),
      );
      addTearDown(api.close);
      return api;
    }

    ApiClient answering(CardPackManifest? pack) => server(
      (request) async => Response(
        jsonEncode(
          request.url.path == getCardPack.path ||
                  // It is a part of the same answer.
                  request.url.path == getCardVersion.path
              ? CardPackResponse(
                  pack: pack,
                  catalogFingerprint: buildDefaultCorsairCatalog(
                    customPack: pack,
                  ).fingerprint,
                ).toJson()
              : AppBootstrap(
                  branding: AppBranding(
                    name: 'Example',
                    primaryColorArgb: 0xFF0A0B0C,
                  ),
                ).toJson(),
        ),
        200,
      ),
    );
    final refusal = Response(
      jsonEncode(
        ApiError(code: .unauthorized, message: 'Sign in first.').toJson(),
      ),
      401,
    );
    late ApiClient gone;
    setUp(
      () => gone = server((_) async => throw ClientException('No connection.')),
    );

    Future<bool> hasOwn(ApiClient api) async =>
        (await ServerCards.load(api, texts))!.catalog['OWN-001'] != null;

    test('counts without a connection, also after a refusal', () async {
      expect(await hasOwn(gone), isFalse);
      expect(await loadServerBranding(gone, storage), isNull);
      expect(await hasOwn(answering(own)), isTrue);
      await loadServerBranding(answering(own), storage);

      expect(await hasOwn(gone), isTrue);
      expect(await hasOwn(server((_) async => Response('', 502))), isTrue);
      expect((await loadServerBranding(gone, storage))?.name, 'Example');
    });

    test('does not count when the server wants a sign-in first', () async {
      expect(
        await ServerCards.load(server((_) async => refusal), texts),
        isNull,
      );
      await hasOwn(answering(own));
      expect(
        await ServerCards.load(server((_) async => refusal), texts),
        isNull,
      );
      expect(await hasOwn(gone), isTrue, reason: 'for a day without it');
      await (await ServerCards.load(gone, texts))!.forget(texts);
      expect(await hasOwn(gone), isFalse);
    });

    test('goes when the server has something else', () async {
      await hasOwn(answering(own));
      expect(await hasOwn(answering(null)), isFalse);
      expect(await hasOwn(gone), isFalse);
    });

    test(
      'damaged, or with the ID of a built-in card, does not count',
      () async {
        for (final text in [
          '{',
          '[]',
          jsonEncode(
            CardPackResponse(
              pack: CardPackManifest(
                packId: 'own',
                name: 'Example Pack',
                version: '1',
                cards: [buildStarterCatalog().manifest.cards.first],
              ),
            ).toJson(),
          ),
        ]) {
          storage.write('card_pack', text);
          expect(await hasOwn(gone), isFalse);
        }
      },
    );

    test('can be another game, with its rules and decks', () async {
      Future<CardCatalog> load(ApiClient api) async =>
          (await ServerCards.load(api, texts))!.catalog;
      final online = await load(answering(lanternPack()));
      expect(online.rules.id, 'lanterns');
      expect(online.byId, hasLength(6));
      expect((await load(gone)).fingerprint, online.fingerprint);
      expect((await load(gone)).starterDecks, hasLength(2));

      // Only the rules differ from last time.
      final rules = {
        ...lanternPackJson()['rules']! as Map<String, Object?>,
        'name': 'Other',
      };
      final changed = ServerCards(
        answering(lanternPack({'rules': rules})),
        online,
      );
      await expectLater(
        changed.check(),
        throwsA(isA<CardsNotCheckedException>()),
      );

      // Rules of a newer version do not count without the server.
      storage.write(
        'card_pack',
        jsonEncode({
          'pack': lanternPackJson({
            'rules': {...rules, 'format': 2},
          }),
        }),
      );
      expect((await load(gone)).rules, same(GameRules.builtIn));
    });

    test('is not kept when there is no room, rather than an old one', () async {
      await hasOwn(answering(own));
      storage.isFull = true;
      expect(await hasOwn(answering(null)), isFalse);
      expect(storage.read('card_pack'), isNull);
    });

    test('is no reason to open a match with other cards', () async {
      final changed = CardPackManifest(
        packId: own.packId,
        name: own.name,
        version: own.version,
        cards: [
          CardDefinition(
            id: 'OWN-001',
            name: 'Example Card',
            type: .event,
            colors: const {.red},
            cost: 2,
          ),
        ],
      );
      // The server is gone when the app starts, and answers like `later` then.
      Future<ServerCards> startOffline(ApiClient Function() later) async {
        await hasOwn(answering(own));
        final back = later();
        var isBack = false;
        final api = server((request) async {
          if (!isBack) {
            throw ClientException('No connection.');
          }
          expect(request.url.path, getCardVersion.path, reason: 'is small');
          final answer = await back.call(getCardVersion, const EmptyPayload());
          return answer.isOk
              ? Response(jsonEncode(answer.valueOrNull!.toJson()), 200)
              : Response(
                  '',
                  answer.errorOrNull?.code == .unauthorized ? 401 : 502,
                );
        });
        final cards = await ServerCards.load(api, texts);
        isBack = true;
        return cards!;
      }

      Matcher saying(String text) => throwsA(
        isA<CardsNotCheckedException>().having(
          (error) => '$error',
          'message',
          contains(text),
        ),
      );
      final same = await startOffline(() => answering(own));
      await same.check();
      final other = await startOffline(() => answering(changed));
      await expectLater(other.check(), saying('Open the app again'));
      final none = await startOffline(() => answering(null));
      await expectLater(none.check(), saying('Open the app again'));
      final still = await startOffline(() => gone);
      await expectLater(still.check(), saying('Try again'));
      final out = await startOffline(() => server((_) async => refusal));
      await expectLater(out.check(), saying('Sign in again'));
      await (await ServerCards.load(answering(changed), texts))!.check();

      // This page is from before a release that changed a built-in card.
      final older = ServerCards(answering(null), buildStarterCatalog());
      await expectLater(older.check(), saying('Open the app again'));
      // And this one is newer than its server.
      final ahead = ServerCards(
        server((_) async => Response('', 404)),
        buildDefaultCorsairCatalog(),
      );
      await expectLater(ahead.check(), saying('Try again'));
    });

    testWidgets('is enough when the server is slow', (tester) async {
      await tester.runAsync(() => hasOwn(answering(own)));
      final late = Completer<void>();
      final asked = <String>[];
      final none = answering(null);
      ServerCards? cards;
      unawaited(
        ServerCards.load(
          server((request) async {
            asked.add(request.url.path);
            await late.future;
            final answer = request.url.path == getCardPack.path
                ? (await none.call(
                    getCardPack,
                    const EmptyPayload(),
                  )).valueOrNull!.toJson()
                : (await none.call(
                    getCardVersion,
                    const EmptyPayload(),
                  )).valueOrNull!.toJson();
            return Response(jsonEncode(answer), 200);
          }),
          texts,
        ).then((value) => cards = value),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(cards, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(cards?.catalog['OWN-001'], isNotNull);

      // What it says then counts the next time.
      late.complete();
      bool? isNew;
      unawaited(cards!.getChanges(texts).then((value) => isNew = value));
      await tester.pump();
      expect(isNew, isTrue);
      expect(asked.where((path) => path == getCardPack.path), hasLength(1));
      expect(await tester.runAsync(() => hasOwn(gone)), isFalse);
    });

    test('is not sent again while the server has the same', () async {
      final asked = <String>[];
      ApiClient counting(CardPackManifest? pack) {
        final behind = answering(pack);
        return server((request) async {
          asked.add(request.url.path);
          return Response(
            jsonEncode(
              request.url.path == getCardPack.path
                  ? (await behind.call(
                      getCardPack,
                      const EmptyPayload(),
                    )).valueOrNull!.toJson()
                  : (await behind.call(
                      getCardVersion,
                      const EmptyPayload(),
                    )).valueOrNull!.toJson(),
            ),
            200,
          );
        });
      }

      int packs() => asked.where((path) => path == getCardPack.path).length;
      expect(await hasOwn(counting(own)), isTrue);
      expect(packs(), 1);
      expect(await hasOwn(counting(own)), isTrue);
      expect(packs(), 1);

      // Nor do they come back after signing out while newer ones are on their way.
      final left = (await ServerCards.load(gone, texts))!;
      final online = ServerCards(counting(null), left.catalog);
      final coming = online.getChanges(texts);
      await online.forget(texts);
      expect(await coming, isFalse);
      expect(await texts.read('card_pack'), isNull);
      expect(packs(), 2);

      // A device without room does not get them again and again either.
      final cards = ServerCards(counting(null), left.catalog);
      storage.isFull = true;
      expect(await cards.getChanges(texts), isFalse);
      expect(await cards.getChanges(texts), isFalse);
      expect(packs(), 3);
    });
  });

  group('decks', () {
    final offline = ApiError(code: .networkError, message: 'No connection.');
    late FakeDeckRepository account;
    late CorsairSessionStatus session;

    setUp(() {
      account = FakeDeckRepository(initialDecks: []);
      session = CorsairSessionStatus();
      addTearDown(session.dispose);
    });

    OfflineFallbackDeckRepository open() => OfflineFallbackDeckRepository(
      remote: account,
      local: LocalDeckRepository(storage: storage),
      sessionStatus: session,
      accountDecks: AccountDeckCopy(storage),
      storage: storage,
    );

    SaveDeckRequest request(String name, {String? id}) {
      final deck = buildStarterDeck(.red);
      return SaveDeckRequest(
        id: id,
        name: name,
        leaderId: deck.leaderId,
        mainDeck: deck.mainDeck,
      );
    }

    // Without the ready decks, which are always there.
    final ready = {
      for (final deck in buildStarterCatalog().readyDecks.values) deck.name,
    };
    Future<List<String>> names(DeckRepository decks) async => [
      for (final deck in (await decks.listDecks()).valueOrNull!)
        if (!ready.contains(deck.name)) deck.name,
    ];

    void goOffline() => account
      ..listError = offline
      ..saveError = offline
      ..deleteError = offline;

    void goOnline() => account
      ..listError = null
      ..saveError = null
      ..deleteError = null;

    test('the ready ones are there online, too, but not changed ones', () async {
      final decks = open();
      await decks.saveDeck(request('My red', id: 'starter-red'));
      session.accountId = 'ana';
      final all = (await decks.listDecks()).valueOrNull!;
      final mine = all.singleWhere((deck) => deck.name == 'My red');
      expect(decks.takeMoves(), {'starter-red': mine.id});
      expect(decks.takeMoves(), isEmpty);
      expect(all.map((deck) => deck.id), contains('starter-blue'));
      expect(
        await account.listDecks().then((d) => d.valueOrNull),
        hasLength(1),
      );

      // Moved, the change is a deck of the account, and the ready one is back.
      final later = (await decks.listDecks()).valueOrNull!;
      expect(
        later.where(
          (deck) => deck.name == 'My red' || deck.id == 'starter-red',
        ),
        hasLength(2),
      );
    });

    test('one that is only here moves before it is played online', () async {
      session.accountId = 'ana';
      final decks = open();
      var reloads = 0;
      decks.onMoved = () => reloads++;
      final remote = _DeckLobby();
      final lobby = OfflineFallbackLobbyRepository(
        remote: remote,
        sessionStatus: session,
        onlineIdOf: decks.onlineIdOf,
      );
      addTearDown(lobby.dispose);
      Future<ApiErrorCode?> play(String deckId) async => (await lobby.enqueue(
        EnqueueMatchmakingRequest(mode: .casual, deckId: deckId),
      )).errorOrNull?.code;

      goOffline();
      await LocalDeckRepository(storage: storage)
          .saveDeck(request('My red', id: 'starter-red'));
      expect(await play('starter-blue'), isNull);
      expect(await play('starter-red'), ApiErrorCode.validationFailed);
      expect(remote.played, [
        'starter-blue',
      ], reason: 'the server would play the unchanged red one');
      expect(reloads, 0);

      goOnline();
      expect(await play('starter-red'), isNull);
      final mine = (await account.listDecks()).valueOrNull!.single.id;
      expect(await play('starter-red'), isNull, reason: 'before the reload');
      expect(remote.played, ['starter-blue', mine, mine]);
      expect(reloads, 1);
      expect(decks.takeMoves(), {'starter-red': mine});
      expect(await play('starter-red'), isNull);
      expect(remote.played.last, 'starter-red', reason: 'the unchanged one');
    });

    test('a player who signs in again is connected and online again', () async {
      final sockets = <_QuietSocket>[];
      final config = ClientEndpointConfig(
        apiBaseUrl: Uri.parse('https://example.com'),
      );
      final api = ApiClient(
        config: config,
        httpClient: MockClient((_) async => Response('{}', 500)),
      );
      addTearDown(api.close);
      final lobby = OfflineFallbackLobbyRepository(
        remote: ApiLobbyRepository(
          api: api,
          live: LiveConnection(
            config: config,
            path: lobbyLiveUpdatesPath,
            connect: (_) async => (sockets..add(_QuietSocket())).last,
          ),
        ),
        sessionStatus: session,
      );
      addTearDown(lobby.dispose);
      lobby.sayPlace(.voyage);
      for (final (accountId, count) in [('ana', 1), (null, 1), ('ana', 2)]) {
        session.accountId = accountId;
        await pumpEventQueue();
        expect(sockets, hasLength(count));
        expect(sockets.last.isClosed, accountId == null);
        expect(sockets.last.said, ['{"place":"voyage"}']);
      }
    });

    test('those made without an account move there once', () async {
      final decks = open();
      await decks.saveDeck(request('Mine'));
      await decks.saveDeck(request('My red', id: 'starter-red'));

      session.accountId = 'ana';
      final both = await Future.wait([names(decks), names(decks)]);
      expect(both, everyElement(unorderedEquals(['Mine', 'My red'])));
      expect(await names(account), hasLength(2));

      session.accountId = null;
      expect(
        await names(LocalDeckRepository(storage: storage)),
        isNot(contains('Mine')),
      );
    });

    test('those that the server refuses stay on the device', () async {
      final decks = open();
      await decks.saveDeck(request('Mine'));
      session.accountId = 'ana';
      account.saveError = ApiError(code: .validationFailed, message: 'No.');
      expect(await names(decks), ['Mine']);
      expect(await names(account), isEmpty);
    });

    test('those of the account are there without a connection', () async {
      session.accountId = 'ana';
      final saved = (await open().saveDeck(request('Cloud'))).valueOrNull!;
      // The fake names its decks as a device does, and the server does not.
      account = FakeDeckRepository(
        initialDecks: [
          SavedDeckDto(
            id: '7b0c',
            name: saved.name,
            leaderId: saved.leaderId,
            mainDeck: saved.mainDeck,
            isValid: true,
            updatedAt: saved.updatedAt,
          ),
        ],
      );
      expect(await names(open()), ['Cloud']);

      goOffline();
      session.accountId = null; // As when the page opens without the server.
      final decks = open();
      expect(await names(decks), contains('Cloud'));
      expect((await decks.deleteDeck('7b0c')).isOk, isFalse);

      // A change becomes a deck of its own, and moves to the account later.
      final copy = await decks.saveDeck(request('C' * 80, id: '7b0c'));
      expect(copy.valueOrNull?.name, endsWith('C (offline copy)'));
      expect(copy.valueOrNull?.name, hasLength(80));
      goOnline();
      session.accountId = 'ana';
      expect(await names(decks), ['Cloud', copy.valueOrNull!.name]);
    });

    test('a save that does not reach the server stays here', () async {
      session.accountId = 'ana';
      goOffline();
      final decks = open();
      final saved = await decks.saveDeck(request('Mine'));
      expect(saved.isOk, isTrue);
      expect(await names(decks), contains('Mine'));

      // Saving it again sends it as a new one, and the device lets go of it.
      goOnline();
      await decks.saveDeck(request('Mine', id: saved.valueOrNull!.id));
      expect(await names(decks), ['Mine']);
      expect(LocalDeckRepository(storage: storage).ownDecks, isEmpty);
    });

    test('those saved offline for one account never reach another', () async {
      session.accountId = 'ana';
      goOffline();
      await open().saveDeck(request('Secret'));

      goOnline();
      account = FakeDeckRepository(initialDecks: []);
      AccountDeckCopy(storage).forget(); // Ana has signed out.
      session.accountId = null;
      expect(await names(open()), isNot(contains('Secret')));
      session.accountId = 'ben';
      expect(await names(open()), isEmpty);

      session.accountId = 'ana';
      expect(await names(open()), ['Secret']);
    });

    test('what changes online is right offline too', () async {
      SavedDeckDto deck(String id) => SavedDeckDto(
        id: id,
        name: id,
        leaderId: 'EX01-001',
        mainDeck: const [],
        isValid: false,
        updatedAt: DateTime.utc(2026),
      );
      session.accountId = 'ana';
      account = FakeDeckRepository(initialDecks: [deck('one'), deck('two')]);
      final decks = open();
      await names(decks);
      await decks.saveDeck(request('changed', id: 'one'));
      await decks.saveDeck(request('new'));
      await decks.deleteDeck('two');
      goOffline();
      expect((await names(decks)).take(2), ['changed', 'new']);
      expect(await names(decks), isNot(contains('two')));
    });

    test('saving one while it moves changes the one in the account', () async {
      final decks = open();
      final mine = (await decks.saveDeck(request('Mine'))).valueOrNull!;
      session.accountId = 'ana';
      final moving = names(decks);
      await decks.saveDeck(request('Better', id: mine.id));
      await moving;
      expect(await names(decks), ['Better']);
      await decks.deleteDeck(mine.id);
      expect(await names(decks), isEmpty);
    });

    test('an answer from before the sign-out keeps nothing', () async {
      session.accountId = 'ana';
      final copy = AccountDeckCopy(storage);
      final decks = OfflineFallbackDeckRepository(
        remote: account,
        local: LocalDeckRepository(storage: storage),
        sessionStatus: session,
        accountDecks: copy,
        storage: storage,
      );
      final late = decks.listDecks();
      copy.forget();
      await late;
      expect(copy.owner, isNull);
    });

    test('a link for a new password can be for another account', () async {
      final copy = AccountDeckCopy(storage);
      final server = FakePlayerAuthRepository();
      final status = CorsairSessionStatus();
      final auth = OfflineFallbackAuthRepository(
        remote: server,
        accountDecks: copy,
        sessionStatus: status,
      );
      copy.save('somebody else', const []);
      const request = AcceptInviteRequest(
        token: 'token-1',
        password: 'long enough password',
      );
      server.errors['resetPassword'] = [
        ApiError(code: .notFound, message: 'This link no longer works.'),
      ];
      expect((await auth.resetPassword(request)).isOk, isFalse);
      expect(status.isServerGone, isFalse, reason: 'it did answer');
      expect(copy.owner, 'somebody else');

      final owner = (await auth.resetPassword(request)).valueOrNull!.accountId;
      expect(copy.owner, isNull);
      copy.save(owner, const []);
      await auth.resetPassword(request);
      expect(copy.owner, owner);
    });

    test('signing out forgets the account, and so does another one', () async {
      final copy = AccountDeckCopy(storage);
      final server = FakePlayerAuthRepository();
      final auth = OfflineFallbackAuthRepository(
        remote: server,
        accountDecks: copy,
        localMatches: LocalMatchStore(storage),
        modeMatches: [LocalMatchStore(storage, slot: 'learning')],
        matchLogs: MatchLogStore(storage),
        replayFlags: ReplayFlagStore(storage),
        findings: FindingsStore(storage),
        cardLists: SyncedCardListRepository(
          remote: FakeCardLists(),
          storage: storage,
          accountId: () => null,
        ),
      );
      final deck = (await FakeDeckRepository().listDecks()).valueOrNull!.first;
      void keep(String owner) {
        copy.save(owner, [deck]);
        storage
          ..write('local_match.soloBot', '{}')
          ..write('local_match.learning.soloBot', '{}')
          ..write('match_logs', '{"a": 2}')
          ..write('match_log.a', '{}')
          ..write('replay_flags', '{}')
          ..write('match_findings', '{}')
          ..write('card_lists.account', '{}');
      }

      Future<String> register() async => (await auth.register(
        email: 'ana@example.com',
        password: 'long enough password',
        handle: 'Ana',
      )).valueOrNull!.accountId;

      keep('somebody else');
      final ana = await register();
      expect(storage.texts, isEmpty);

      keep(ana);
      await register();
      server.errors['signOut'] = [offline];
      await auth.signOut();
      expect(copy.decks, hasLength(1), reason: 'the same, and still signed in');
      await auth.signOut();
      expect(storage.texts, isEmpty);

      keep(ana);
      await auth.resumeSession();
      expect(copy.decks, hasLength(1), reason: 'it only ended by itself');
    });
  });

  test(
    'any answer about the account says whether the server is there',
    () async {
      final gone = ApiError(code: .networkError, message: 'No connection.');
      final status = CorsairSessionStatus();
      addTearDown(status.dispose);
      final server = FakePlayerAuthRepository();
      final auth = OfflineFallbackAuthRepository(
        remote: server,
        sessionStatus: status,
      );
      Future<void> signUp() => auth.register(
        email: 'ana@example.com',
        password: 'long enough password',
        handle: 'Ana',
      );
      for (final (name, ask) in [
        ('loadConfig', auth.loadConfig),
        ('register', signUp),
        ('resumeSession', auth.resumeSession),
        ('signOut', auth.signOut),
      ]) {
        server.errors[name] = [gone];
        await ask();
        expect(status.isServerGone, isTrue, reason: name);
        await ask();
        expect(status.isServerGone, isFalse, reason: name);
      }
    },
  );

  testWidgets('the lobby says that the server is gone, and finds it again', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final status = CorsairSessionStatus();
    addTearDown(status.dispose);
    final offline = CorsairDependencies.offline(
      lobbyRepository: FakeLobbyRepository.preview(),
    );
    final gone = ApiError(code: .networkError, message: 'No connection.');
    final server = FakePlayerAuthRepository()
      ..errors['loadConfig'] = [gone, gone]
      ..errors['resumeSession'] = [gone, gone];
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies(
          catalogRepository: offline.catalogRepository,
          deckRepository: offline.deckRepository,
          lobbyRepository: offline.lobbyRepository,
          cardListRepository: offline.cardListRepository,
          authRepository: OfflineFallbackAuthRepository(
            remote: server,
            sessionStatus: status,
          ),
          sessionStatus: status,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final again = find.byKey(const ValueKey('corsair_lobby_reconnect_button'));
    final signIn = find.byKey(const ValueKey('corsair_lobby_sign_in_button'));
    expect(signIn, findsNothing);

    // While it looks, nothing moves and only the button changes.
    Map<String, Rect> places() => {
      for (final name in const [
        'corsair_quick_solo_button',
        'corsair_mode_voyage_button',
        'corsair_lobby_reconnect_button',
      ])
        name: tester.getRect(find.byKey(ValueKey(name))),
    };
    await tester.ensureVisible(again);
    await tester.pumpAndSettle();
    final before = places();
    final answer = Completer<void>();
    server.delay = answer.future;
    await tester.tap(again);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(places(), before);
    expect(find.text('Multiplayer Lobby'), findsNothing);
    expect(find.text('Trying…'), findsOneWidget);
    final asked = server.calls.length;
    await tester.tap(again);
    await tester.pump();
    expect(server.calls, hasLength(asked), reason: 'one try at a time');
    answer.complete();
    await tester.pumpAndSettle();
    expect(again, findsOneWidget, reason: 'still gone');
    expect(find.text('Try again'), findsOneWidget);
    expect(places(), before);
    await tester.tap(again);
    await tester.pumpAndSettle();
    expect(again, findsNothing);
    expect(signIn, findsOneWidget);
  });

  testWidgets('win rates tell a missing server from a missing account', (
    tester,
  ) async {
    final gone = ApiError(code: .networkError, message: 'No connection.');
    final status = CorsairSessionStatus();
    addTearDown(status.dispose);
    final auth =
        FakePlayerAuthRepository(
            session: const SessionDto(
              accountId: 'ana',
              email: 'ana@example.com',
              role: .member,
              idleMinutes: 60,
            ),
          )
          ..errors['loadConfig'] = [gone, gone]
          ..errors['resumeSession'] = [gone, gone];
    final api = ApiClient(
      config: ClientEndpointConfig.resolve(
        webOrigin: Uri.parse('http://localhost'),
      ),
      httpClient: MockClient(
        (_) async => Response(
          jsonEncode(
            MatchResultsResponse(
              results: const [
                PlayedResult(
                  id: 'm',
                  mode: 'ranked',
                  startedAt: 1,
                  deckName: 'Example Deck',
                  leaderId: 'EX01-001',
                  opponentLeaderId: 'EX01-001',
                  wentFirst: true,
                  won: true,
                ),
              ],
            ).toJson(),
          ),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(api.close);
    final parts = CorsairDependencies.offline();
    addTearDown(parts.onDispose!);
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies(
          catalogRepository: parts.catalogRepository,
          deckRepository: parts.deckRepository,
          lobbyRepository: parts.lobbyRepository,
          cardListRepository: parts.cardListRepository,
          authRepository: OfflineFallbackAuthRepository(
            remote: auth,
            sessionStatus: status,
          ),
          resultRepository: ApiResultRepository(
            api,
            onDevice: () => const [],
            isSignedIn: () => status.isSignedIn,
            isServerGone: () => status.isServerGone,
          ),
          sessionStatus: status,
        ),
        initialLocation: CorsairRoutes.results,
      ),
    );
    await tester.pumpAndSettle();
    final again = find.byKey(const ValueKey('corsair_results_retry'));
    expect(find.textContaining('cannot be reached'), findsOneWidget);
    await tester.tap(again);
    await tester.pumpAndSettle();
    expect(again, findsOneWidget, reason: 'still gone');
    await tester.tap(again);
    await tester.pumpAndSettle();
    expect(again, findsNothing);
    expect(find.text('Example Deck'), findsOneWidget);
  });

  testWidgets('lists changed after a start without a connection are sent', (
    tester,
  ) async {
    const session = SessionDto(
      accountId: 'ana',
      email: 'ana@example.com',
      role: .member,
      idleMinutes: 60,
    );
    final server = FakeCardLists();
    final offline = ApiError(code: .networkError, message: 'Offline.');
    await SyncedCardListRepository(
      remote: server,
      storage: storage,
      accountId: () => 'ana',
    ).load();

    final status = CorsairSessionStatus();
    addTearDown(status.dispose);
    final auth = FakePlayerAuthRepository(session: session)
      ..errors['loadConfig'] = [offline]
      ..errors['resumeSession'] = [offline];
    final parts = CorsairDependencies.offline();
    addTearDown(parts.onDispose!);
    server.error = offline;
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies(
          catalogRepository: parts.catalogRepository,
          deckRepository: parts.deckRepository,
          lobbyRepository: parts.lobbyRepository,
          authRepository: OfflineFallbackAuthRepository(remote: auth),
          cardListRepository: SyncedCardListRepository(
            remote: server,
            storage: storage,
            accountId: () => status.accountId,
          ),
          sessionStatus: status,
        ),
        initialLocation: CorsairRoutes.cardLists,
      ),
    );
    await tester.pumpAndSettle();
    final lists = tester
        .element(find.byType(CardListsScreen))
        .read<CardListsCubit>();
    await lists.step('EX01-001', wanted: 1);
    await tester.pumpAndSettle();
    expect(server.sent, isEmpty);

    server.error = null;
    await tester.tap(find.byKey(const ValueKey('corsair_lists_send')));
    await tester.pumpAndSettle();
    expect(server.lists['EX01-001'].wanted, 1);
    expect(lists.state, CardListsReady(server.lists));
  });

  group('a solo match', () {
    Future<TableCubit> open(WidgetTester tester, String address) async {
      await tester.pumpWidget(
        CorsairApp(
          key: UniqueKey(),
          dependencies: CorsairDependencies.offline(
            lobbyRepository: FakeLobbyRepository.preview(),
            localMatches: LocalMatchStore(storage),
          ),
          initialLocation: address,
        ),
      );
      await tester.pumpAndSettle();
      return tester.element(find.byType(GameTableScreen)).read<TableCubit>();
    }

    testWidgets('is new each time, but goes on after a reload', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final first = (await open(tester, '/play/solo')).localReplayRecord!;
      final again = (await open(tester, '/play/solo')).localReplayRecord!;
      expect(again.seed, first.seed);

      await tester.tap(find.byKey(const ValueKey('corsair_back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('corsair_quick_solo_button')));
      await tester.pumpAndSettle();
      final next = tester
          .element(find.byType(GameTableScreen))
          .read<TableCubit>()
          .localReplayRecord!;
      expect(next.seed, isNot(first.seed));
    });

    testWidgets('can be continued from the lobby, until it is over', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final (path, name) in [
        ('/play/solo', 'corsair_continue_solo_button'),
        ('/play/goldfish', 'corsair_continue_goldfish_button'),
        (
          CorsairRoutes.playBothSides,
          'corsair_mode_continue_both_sides_button',
        ),
      ]) {
        final button = find.byKey(ValueKey(name));
        final seed = (await open(tester, path)).localReplayRecord!.seed;
        await tester.tap(find.byKey(const ValueKey('corsair_back')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('replaces the unfinished one.'),
          findsOneWidget,
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        final table = tester
            .element(find.byType(GameTableScreen))
            .read<TableCubit>();
        expect(table.localReplayRecord!.seed, seed);

        await table.concede();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('corsair_back')));
        await tester.pumpAndSettle();
        expect(find.byType(CorsairLobbyScreen), findsOneWidget);
        expect(button, findsNothing);
      }
    });

    testWidgets('has the cards that the address asks for', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await open(tester, '/play/solo');
      for (final path in [
        '/play/solo',
        '/play/goldfish',
        CorsairRoutes.playBothSides,
      ]) {
        final table = await open(tester, '$path?seed=42');
        expect(table.localReplayRecord?.seed, 42);
      }
    });
  });
}

/// Remembers which decks the server was asked to play.
class _DeckLobby extends FakeLobbyRepository {
  final List<String> played = [];

  @override
  Future<ApiResult<MatchmakingStatusDto>> enqueue(
    EnqueueMatchmakingRequest request,
  ) {
    played.add(request.deckId);
    return super.enqueue(request);
  }
}

/// A connection on which the server says nothing.
class _QuietSocket implements WebSocket {
  final Stream<WebSocketEvent> _events = Stream.multi((_) {});
  final List<String> said = [];
  bool isClosed = false;

  @override
  Stream<WebSocketEvent> get events => _events;

  @override
  void sendText(String s) => said.add(s);

  @override
  void sendBytes(Uint8List b) {}

  @override
  Future<void> close([int? code, String? reason]) async => isClosed = true;

  @override
  String get protocol => '';
}
