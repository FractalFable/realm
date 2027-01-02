import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

CardPackManifest _pack({String prefix = 'OWN'}) => CardPackManifest(
  packId: 'own-pack',
  name: 'Example Pack',
  version: '3',
  resourceLabel: 'Mana',
  cards: [
    CardDefinition(
      id: '$prefix-001',
      name: 'Example Leader',
      type: .leader,
      colors: const {.green},
      power: 5000,
      life: 5,
    ),
    for (var i = 2; i <= 14; i++)
      CardDefinition(
        id: '$prefix-${'$i'.padLeft(3, '0')}',
        name: 'Example Card $i',
        type: .character,
        colors: const {.green},
        cost: 1,
        power: 2000,
      ),
  ],
);

final _deck = DeckList(
  name: 'Own cards',
  leaderId: 'OWN-001',
  mainDeck: [
    for (var i = 2; i <= 14; i++)
      DeckEntry(cardId: 'OWN-${'$i'.padLeft(3, '0')}', count: i == 14 ? 2 : 4),
  ],
);

String _json(CardPackManifest pack) => jsonEncode(pack.toJson());

void main() {
  group('loadCardPack', () {
    var answers = <(int, String)>[];
    late HttpServer host;
    late CorsairServerConfig config;

    setUp(() async {
      host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => host.close(force: true));
      host.listen((request) async {
        final (status, body) = answers.length > 1
            ? answers.removeAt(0)
            : answers.single;
        request.response
          ..statusCode = status
          ..add(utf8.encode(body));
        await request.response.close();
      });
      config = CorsairServerConfig(
        cardPackUrl: 'http://127.0.0.1:${host.port}/pack.json',
      );
    });

    Future<CardPackManifest?> load() => loadCardPack(config, pause: .zero);
    Matcher refuses(String text) => throwsA(
      isA<StateError>().having((e) => e.message, 'message', contains(text)),
    );

    test('reads the pack, also when the host fails at first', () async {
      answers = [(503, ''), (200, _json(_pack()))];
      expect((await load())?.toJson(), _pack().toJson());
    });

    test('reads a pack that is a game of its own', () async {
      answers = [(200, jsonEncode(lanternPackJson()))];
      expect((await load())?.rules?.id, 'lanterns');
    });

    test('returns null without an address', () async {
      expect(await loadCardPack(const CorsairServerConfig()), isNull);
    });

    test('says what is wrong with the file', () async {
      answers = [(404, 'no')];
      await expectLater(load(), refuses('status 404'));
      answers = [(200, '<html>')];
      await expectLater(load(), refuses('Invalid JSON'));
      answers = [(200, '{"packId": "x"}')];
      await expectLater(load(), refuses('Expected cards List'));
      answers = [(200, _json(_pack(prefix: 'EX01')))];
      await expectLater(load(), refuses('Duplicate card ID "EX01-001"'));
      answers = [
        (200, jsonEncode(lanternPackJson({'starterDecks': null}))),
      ];
      await expectLater(load(), refuses('needs at least one deck'));
      final deck = lanternPack().starterDecks.first.toJson();
      answers = [
        (
          200,
          jsonEncode(
            lanternPackJson({
              'starterDecks': [
                {...deck, 'mainDeck': const <Object?>[]},
              ],
            }),
          ),
        ),
      ];
      await expectLater(
        load(),
        refuses('Starter deck "lights" is not allowed: Main deck has 0 cards'),
      );
      answers = [
        (
          200,
          jsonEncode(
            lanternPackJson({
              'rules': {'format': 1, 'id': 'x', 'name': 'x'},
            }),
          ),
        ),
      ];
      await expectLater(load(), refuses('"minSize" of "deck" of the rules'));
      answers = [(200, ' ' * (maxCardPackBytes + 1))];
      await expectLater(load(), refuses('larger than 128 MB'));
      await host.close(force: true);
      await expectLater(load(), refuses('could not be read'));
    });

    test('reads its own branding folder without a request', () async {
      final folder = await Directory.systemTemp.createTemp('branding');
      addTearDown(() => folder.delete(recursive: true));
      File('${folder.path}/my pack.json').writeAsStringSync(_json(_pack()));
      answers = [(404, '')];
      Future<CardPackManifest?> own(String path) => loadCardPack(
        CorsairServerConfig(
          publicUrl: Uri.parse('http://127.0.0.1:${host.port}'),
          cardPackUrl: 'http://127.0.0.1:${host.port}$path',
        ),
        brandingFolder: folder,
        attempts: 1,
      );
      expect((await own('/branding/my%20pack.json'))?.name, 'Example Pack');
      await expectLater(
        own('/branding/other.json'),
        refuses('not in the branding folder'),
      );
      // Asks the address itself instead of leaving the folder.
      await expectLater(
        own('/branding/..%2Fsecret.json'),
        refuses('status 404'),
      );
    });
  });

  group('with a card pack', () {
    late TestPostgres postgres;
    setUpAll(() async => postgres = await TestPostgres.start());
    tearDownAll(() => postgres.stop());

    test('players get its cards and can use them in decks', () async {
      final server = await openCorsairServer(postgres, cardPack: _pack());
      final (browser, _) = await registerTestPlayer(
        server,
        email: 'own@example.com',
        handle: 'Own',
      );
      final answer = await browser.call(getCardPack, const EmptyPayload());
      expect(answer.valueOrNull?.pack?.toJson(), _pack().toJson());
      expect(
        answer.valueOrNull?.catalogFingerprint,
        buildDefaultCorsairCatalog(customPack: answer.valueOrNull?.pack)
            .fingerprint,
        reason: 'the same as in the app, which gets the pack this way',
      );
      expect(
        (await browser.call(
          getCardVersion,
          const EmptyPayload(),
        )).valueOrNull?.catalogFingerprint,
        answer.valueOrNull?.catalogFingerprint,
      );
      expect(answer.valueOrNull?.botVersion, isNull, reason: 'there is no bot');
      final saved = await browser.call(
        saveDeck,
        SaveDeckRequest(
          name: _deck.name,
          leaderId: _deck.leaderId,
          mainDeck: _deck.mainDeck,
        ),
      );
      expect(saved.valueOrNull?.isValid, isTrue);
      expect((await saveStarterDeck(browser)).isValid, isTrue);
    });

    test('only players get the cards and the files of the owner', () async {
      final server = await openCorsairServer(postgres, cardPack: _pack());
      final guest = server.openBrowser();
      Future<List<ApiErrorCode?>> refusals(TestBrowser browser) async => [
        (await browser.call(
          getCardPack,
          const EmptyPayload(),
        )).errorOrNull?.code,
        (await browser.call(
          getCardVersion,
          const EmptyPayload(),
        )).errorOrNull?.code,
        (await browser.call(
          checkBrandingAccess,
          const EmptyPayload(),
        )).errorOrNull?.code,
      ];
      expect(await refusals(guest), everyElement(ApiErrorCode.unauthorized));

      final (player, _) = await registerTestPlayer(
        server,
        email: 'own@example.com',
        handle: 'Own',
      );
      expect(await refusals(player), everyElement(isNull));
      await player.call(signOut, const EmptyPayload());
      expect(await refusals(player), everyElement(ApiErrorCode.unauthorized));
    });

    test('players play the game of a pack with rules', () async {
      final server = await openCorsairServer(postgres, cardPack: lanternPack());
      final (browser, session) = await registerTestPlayer(
        server,
        email: 'own@example.com',
        handle: 'Own',
      );
      final answer = await browser.call(getCardPack, const EmptyPayload());
      final catalog = buildDefaultCorsairCatalog(
        customPack: answer.valueOrNull?.pack,
      );
      expect(catalog.rules.id, 'lanterns');
      expect(answer.valueOrNull?.catalogFingerprint, catalog.fingerprint);

      Future<bool?> isValid(DeckList deck) async => (await browser.call(
        saveDeck,
        SaveDeckRequest(
          name: deck.name,
          leaderId: deck.leaderId,
          mainDeck: deck.mainDeck,
        ),
      )).valueOrNull?.isValid;
      final lights = catalog.starterDecks.first.deck;
      expect(await isValid(lights), isTrue);
      expect(await isValid(buildStarterDeck(.red)), isFalse);

      final (_, other) = await registerTestPlayer(
        server,
        email: 'other@example.com',
        handle: 'Other',
      );
      Future<ApiResult<ActiveMatch>> play(DeckList deck) =>
          server.database.matches.createMatch(
            mode: 'casual',
            p1AccountId: session.accountId,
            p2AccountId: other.accountId,
            p1Deck: lights,
            p2Deck: deck,
          );
      expect((await play(buildStarterDeck(.red))).isOk, isFalse);
      final match = (await play(lights)).valueOrNull!;
      // The match starts at once, with the hand and the life of its rules.
      expect(match.state.pendingPrompt, isNull);
      expect(match.state.p1.life, hasLength(3));
    });

    test('a match and a deck of the game before end with it', () async {
      final databaseName = await postgres.createDatabase();
      final before = await openCorsairServer(
        postgres,
        databaseName: databaseName,
      );
      final ids = <String>[];
      for (final name in ['Anna', 'Bert']) {
        final (browser, session) = await registerTestPlayer(
          before,
          email: '$name@example.com',
          handle: name,
        );
        await saveStarterDeck(browser);
        ids.add(session.accountId);
      }
      await before.database.matches.createMatch(
        mode: 'casual',
        p1AccountId: ids[0],
        p2AccountId: ids[1],
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
      );
      final after = await openCorsairServer(
        postgres,
        databaseName: databaseName,
        cardPack: lanternPack(),
      );
      expect(await after.database.adaptToCards(), 1);
      expect(
        await after.database.matches.findActiveMatchForAccount(ids[0]),
        isNull,
      );
    });

    test('there is none by default', () async {
      final server = await openCorsairServer(postgres);
      final answer = await server.openBrowser().call(
        getCardPack,
        const EmptyPayload(),
      );
      expect(answer.isOk, isTrue, reason: 'guests can play as well');
      expect(answer.valueOrNull?.pack, isNull);
    });

    test('matches end when their cards are gone, and only those', () async {
      final databaseName = await postgres.createDatabase();
      final before = await openCorsairServer(
        postgres,
        databaseName: databaseName,
        cardPack: _pack(),
      );
      final ids = <String>[];
      for (final name in ['Anna', 'Bert', 'Cleo', 'Dora']) {
        final (_, session) = await registerTestPlayer(
          before,
          email: '$name@example.com',
          handle: name,
        );
        ids.add(session.accountId);
      }
      Future<void> play(String p1, String p2, DeckList deck) async {
        final match = await before.database.matches.createMatch(
          mode: 'ranked',
          p1AccountId: p1,
          p2AccountId: p2,
          p1Deck: deck,
          p2Deck: buildStarterDeck(.red),
        );
        expect(match.isOk, isTrue);
      }

      await play(ids[0], ids[1], _deck);
      await play(ids[2], ids[3], buildStarterDeck(.blue));

      // Two more wait for an opponent, in the queue and in a room.
      final waiting = <TestBrowser>[];
      for (final name in ['Egon', 'Fred']) {
        final (browser, _) = await registerTestPlayer(
          before,
          email: '$name@example.com',
          handle: name,
        );
        waiting.add(browser);
      }
      Future<String> save(TestBrowser browser) async => (await browser.call(
        saveDeck,
        SaveDeckRequest(
          name: _deck.name,
          leaderId: _deck.leaderId,
          mainDeck: _deck.mainDeck,
        ),
      )).valueOrNull!.id;
      await waiting[0].call(
        enqueueMatchmaking,
        EnqueueMatchmakingRequest(
          mode: .casual,
          deckId: await save(waiting[0]),
        ),
      );
      await waiting[1].call(
        createRoom,
        CreateRoomRequest(
          title: 'Own',
          visibility: .publicRoom,
          deckId: await save(waiting[1]),
        ),
      );
      expect(await before.database.adaptToCards(), 0);

      final after = await openCorsairServer(
        postgres,
        databaseName: databaseName,
      );
      final matches = after.database.matches;
      expect(await after.database.adaptToCards(), 1);
      final rooms = await after.database.rooms.listRooms(ids[2]);
      expect(rooms.rooms, isEmpty);
      final (guest, _) = await registerTestPlayer(
        after,
        email: 'gina@example.com',
        handle: 'Gina',
      );
      final queued = await guest.call(
        enqueueMatchmaking,
        EnqueueMatchmakingRequest(
          mode: .casual,
          deckId: (await saveStarterDeck(guest)).id,
        ),
      );
      expect(queued.valueOrNull?.inQueue, isTrue);
      expect(await matches.findActiveMatchForAccount(ids[0]), isNull);
      expect(await matches.findActiveMatchForAccount(ids[1]), isNull);
      expect(await matches.findActiveMatchForAccount(ids[2]), isNotNull);
      final replays = await matches.listReplays(ids[0]);
      expect(replays.replays.single.winnerSeat, isNull);
      expect(await after.database.adaptToCards(), 0);
    });

    test('a match ends that other cards would have ended before', () async {
      final databaseName = await postgres.createDatabase();
      final server = await openCorsairServer(
        postgres,
        databaseName: databaseName,
      );
      final ids = [
        for (final name in ['Anna', 'Bert'])
          (await registerTestPlayer(
            server,
            email: '$name@example.com',
            handle: name,
          )).$2.accountId,
      ];
      final match = (await server.database.matches.createMatch(
        mode: 'casual',
        p1AccountId: ids[0],
        p2AccountId: ids[1],
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.red),
      )).valueOrNull!;
      // Its moves end it, but the server had not seen that.
      final pool = openDatabase(postgres.url(databaseName));
      addTearDown(pool.close);
      await MatchRepository(pool).appendAction(
        matchId: match.meta.id,
        seq: 1,
        actor: .p1,
        action: const ConcedeAction(),
        createdAt: DateTime.now(),
      );
      await pool.execute("UPDATE matches SET pack_version = 'before'");
      expect(await server.database.adaptToCards(), 1);
      expect(
        await server.database.matches.findActiveMatchForAccount(ids[0]),
        isNull,
      );
    });
  });
}
