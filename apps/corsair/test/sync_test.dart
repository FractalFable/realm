import 'dart:convert';

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair/src/kept_runs.dart';
import 'package:corsair/src/sync_parts.dart';
import 'package:corsair/src/sync_shelves.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_sync/corsair_sync.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'device.dart';

/// A [Device] that belongs to an account.
extension on Device {
  AccountSync open(FakeRemoteSaves remote, {String account = 'me'}) =>
      AccountSync(
        remote: remote,
        storage: storage,
        accountId: () => account,
        parts: corsairSyncParts(storage, packId: learningPackOf(catalog)),
        shelves: [
          MatchLogShelf(storage),
          LookPictureShelf(looks),
          CardPictureShelf(cardPictures),
        ],
        onChanged: (names) {
          if (names.any((name) => name.startsWith('look'))) looks.reload();
        },
      );

  Future<void> sync(FakeRemoteSaves remote) async {
    final sync = open(remote);
    await sync.sync();
    sync.close();
  }

  KeptRuns get voyageRuns => .voyage(storage);

  /// Everything that the account has, as JSON or text.
  Map<String, String?> get shared => {
    for (final part in corsairSyncParts(
      storage,
      packId: learningPackOf(catalog),
    ))
      part.name: part.read() as String?,
  };
}

/// Has no room for anything new under names that begin with [_name].
final class _FullFor(
  final MemoryAppStorage _storage,
  final String _name,
  final Map<String, String> _first,
) implements AppStorage {
  @override
  String? read(String name) => _storage.read(name);

  @override
  bool write(String name, String text) =>
      (text == _first[name] || !name.startsWith(_name)) &&
      _storage.write(name, text);

  @override
  void remove(String name) => _storage.remove(name);
}

void main() {
  late FakeRemoteSaves remote;
  setUp(() => remote = FakeRemoteSaves());

  test('a new device gets everything', () async {
    final old = Device();
    await old.fill();
    old.storage
      ..write('coach', 'true')
      ..write('sharing.off', 'true');
    await old.sync(remote);
    final fresh = Device();
    await fresh.sync(remote);

    expect(fresh.shared, old.shared);
    expect(fresh.logs.ids, old.logs.ids);
    expect(fresh.looks.look, old.looks.look);
    expect(fresh.looks.pictures, old.looks.pictures);
    expect(fresh.looks.bytesOf('sea'), old.looks.bytesOf('sea'));
    expect(fresh.cardPictures.numbers, old.cardPictures.numbers);
    expect(fresh.shared.values.nonNulls, hasLength(greaterThan(9)));
    expect(
      old.storage.texts.keys.toSet().difference({...fresh.storage.texts.keys}),
      everyElement(
        anyOf(
          // These have endpoints of their own in the account.
          equals('decks'),
          startsWith('card_lists'),
        ),
      ),
      reason: 'Something is kept that does not carry over.',
    );
  });

  test('a run goes on where the other device left it', () async {
    final chrome = Device();
    final run = chrome.sail(5);
    await chrome.play('fight', slot: 'voyage');
    await chrome.sync(remote);
    final windows = Device();
    await windows.sync(remote);
    expect(jsonEncode(windows.voyages.load()), jsonEncode(run));
    expect(windows.voyageFights.load(.soloBot)!.record.matchId, 'fight');

    windows.voyages.clear();
    windows.voyageFights.forgetAll();
    await windows.sync(remote);
    await chrome.sync(remote);
    expect(chrome.voyages.load(), isNull);
    expect(chrome.voyageFights.load(.soloBot), isNull);
  });

  test('two runs from before both stay', () async {
    final chrome = Device()..sail(5);
    final windows = Device()..sail(6);
    final [first, second] = [
      for (final device in [chrome, windows]) device.voyageRuns.current!.id,
    ];
    await chrome.sync(remote);
    await windows.sync(remote);
    expect(windows.voyageRuns.current!.id, second);
    expect(windows.voyageRuns.others.single.id, first);

    // Chrome has changed nothing since, so it follows.
    await chrome.sync(remote);
    expect(chrome.voyageRuns.current!.id, second);
    expect(chrome.voyageRuns.others.single.id, first);

    expect(chrome.voyageRuns.switchTo(first), isTrue);
    expect(chrome.voyageRuns.current!.id, first);
    expect(chrome.voyageRuns.others.single.id, second);
    chrome.voyageRuns.drop(second);
    await chrome.sync(remote);
    await windows.sync(remote);
    expect(windows.voyageRuns.current!.id, first);
    expect(windows.voyageRuns.others, isEmpty);
  });

  test('of one run, the one that is further stays', () async {
    final chrome = Device()..draft(5);
    await chrome.play('bout', slot: 'arena');
    await chrome.sync(remote);
    final windows = Device()..draft(5);
    await windows.sync(remote);
    expect(windows.shared['arena'], chrome.shared['arena']);
    expect(
      LocalMatchStore(windows.storage, slot: 'arena').load(.soloBot),
      isNotNull,
    );
  });

  test('a match that ended here does not come back', () async {
    final chrome = Device();
    await chrome.play('open');
    await chrome.sync(remote);
    final runs = KeptRuns.matches(chrome.storage, .soloBot);
    final text = runs.read()!;
    await chrome.giveUpKept();
    expect(runs.join(null, text, isFirst: true), isNull);
  });

  test('what both reached counts together', () async {
    final chrome = Device();
    final windows = Device();
    chrome.voyages.saveProgress(VoyageProgress(won: 1, leaders: const {'A'}));
    windows.voyages.saveProgress(VoyageProgress(won: 2, leaders: const {'B'}));
    chrome.arena.saveBest(5);
    windows.arena.saveBest(3);
    await chrome.play('one', givesUp: true);
    await windows.play('two', givesUp: true);
    await chrome.sync(remote);
    await windows.sync(remote);
    await chrome.sync(remote);
    for (final device in [chrome, windows]) {
      final progress = device.voyages.loadProgress();
      expect(progress.won, 2);
      expect(progress.leaders, {'A', 'B'});
      expect(device.arena.loadBest(), 5);
      expect(jsonDecode(device.shared['results']!), hasLength(2));
    }
  });

  test('the last choice of Bot Decks counts', () async {
    const name = 'bot_decks_off';
    final chrome = Device()..storage.write(name, '{"a":""}');
    final windows = Device()..storage.write(name, '{"b":""}');
    await chrome.sync(remote);
    await windows.sync(remote);
    await chrome.sync(remote);
    expect(jsonDecode(chrome.storage.read(name)!), {'a': '', 'b': ''});

    chrome.storage.write(name, '{"a":""}');
    windows.storage.remove(name);
    await chrome.sync(remote);
    await windows.sync(remote);
    await chrome.sync(remote);
    expect(chrome.storage.read(name), isNull);
  });

  test('signing out gives the account the match first', () async {
    final device = Device();
    await device.play('open');
    final session = CorsairSessionStatus()..accountId = 'me';
    final sync = device.open(remote);
    session.sync = sync;
    final auth = OfflineFallbackAuthRepository(
      remote: FakePlayerAuthRepository(),
      localMatches: LocalMatchStore(device.storage),
      sessionStatus: session,
    );
    expect((await auth.signOut()).isOk, isTrue);
    expect(LocalMatchStore(device.storage).load(.soloBot), isNull);

    // Not "deleted here" at the next sign-in.
    await sync.sync();
    sync.close();
    expect(LocalMatchStore(device.storage).load(.soloBot), isNotNull);
  });

  test(
    'pictures that are removed are gone everywhere, and lost ones not',
    () async {
      final old = Device();
      await old.fill();
      await old.sync(remote);
      final fresh = Device();
      await fresh.sync(remote);
      fresh.looks.remove('sea');
      fresh.cardFiles.pictures.clear(); // As if the browser had lost them.
      await fresh.sync(remote);
      await old.sync(remote);
      expect(old.looks.pictures, isEmpty);
      expect(old.looks.look.ownPictures, isEmpty);
      expect(old.cardPictures.numbers, ['EX01-001']);

      await old.cardPictures.remove('EX01-001');
      await old.sync(remote);
      final third = Device();
      await third.sync(remote);
      expect(third.cardPictures.numbers, isEmpty);
    },
  );

  test(
    'the look stays when somebody else signs in, and matches do not',
    () async {
      final device = Device();
      await device.fill();
      await device.sync(remote);
      final look = device.looks.look;
      final other = FakeRemoteSaves();
      final sync = device.open(other, account: 'other');
      await sync.sync();
      sync.close();
      expect(device.looks.look, look);
      expect(device.cardPictures.numbers, ['EX01-001']);
      expect(other.saves.keys, contains('cardPicture:EX01-001'));
      expect(other.saves['voyage']?.data, isNull);
    },
  );

  test('no room changes nothing, and loses none of two runs', () async {
    final device = Device()..sail(5);
    await device.play('fight', slot: 'voyage');
    final there = Device()..sail(6);
    await there.play('other', slot: 'voyage');
    final joined = there.voyageRuns.join(
      there.voyageRuns.read(),
      device.voyageRuns.read()!,
      isFirst: true,
    );
    for (final name in ['others.voyage', 'voyage_run', 'local_match.voyage']) {
      final before = {...device.storage.texts};
      final runs = KeptRuns.voyage(_FullFor(device.storage, name, before));
      expect(runs.write(joined), isFalse, reason: name);
      expect(device.storage.texts, before, reason: name);
    }
    expect(device.voyageRuns.write(joined), isTrue);
    final waiting = device.voyageRuns.others.single.id;
    final before = {...device.storage.texts};
    final tight = _FullFor(device.storage, 'local_match.voyage', before);
    expect(KeptRuns.voyage(tight).switchTo(waiting), isFalse);
    expect(device.storage.texts, before);
  });

  test('a match from a newer version is not taken for none', () async {
    final device = Device();
    await device.play('open');
    await device.sync(remote);
    final there = remote.saves['match.soloBot']!.data;
    device.storage.write('local_match.soloBot', '{"mode":"later"}');
    await device.sync(remote);
    expect(remote.saves['match.soloBot']!.data, there);
    expect(device.storage.read('local_match.soloBot'), '{"mode":"later"}');
  });

  test('without room, a match outlives signing out', () async {
    final device = Device();
    await device.play('open');
    final remote = FakeRemoteSaves()
      ..error = ApiError(code: .networkError, message: 'Offline.');
    final session = CorsairSessionStatus()..accountId = 'me';
    final tight = _FullFor(device.storage, 'sync.left', const {});
    final sync = session.sync = AccountSync(
      remote: remote,
      storage: tight,
      accountId: () => session.accountId,
      parts: corsairSyncParts(tight, packId: null),
      onChanged: (_) {},
    );
    final auth = OfflineFallbackAuthRepository(
      remote: FakePlayerAuthRepository(),
      localMatches: LocalMatchStore(device.storage),
      matchLogs: device.logs,
      sessionStatus: session,
    );
    expect((await auth.signOut()).isOk, isTrue);
    expect(LocalMatchStore(device.storage).load(.soloBot), isNotNull);

    remote.error = null;
    await sync.sync();
    sync.close();
    expect(remote.saves['match.soloBot']?.data, isNotNull);
  });

  test('without room, a match outlives another player', () async {
    final device = Device();
    await device.sync(remote);
    await device.play('open');
    final session = CorsairSessionStatus();
    final tight = _FullFor(device.storage, 'sync.left', const {});
    final sync = session.sync = AccountSync(
      remote: FakeRemoteSaves(),
      storage: tight,
      accountId: () => session.accountId,
      parts: corsairSyncParts(tight, packId: null),
      onChanged: (_) {},
    );
    final auth = OfflineFallbackAuthRepository(
      remote: FakePlayerAuthRepository(
        session: const SessionDto(
          accountId: 'other',
          email: 'other@example.com',
          role: .member,
          idleMinutes: 60,
        ),
      ),
      accountDecks: AccountDeckCopy(device.storage)..save('me', const []),
      localMatches: LocalMatchStore(device.storage),
      matchLogs: device.logs,
      sessionStatus: session,
    );
    final answer = await auth.signIn(
      email: 'other@example.com',
      password: 'seven calm harbors',
    );
    session.accountId = answer.valueOrNull!.accountId;
    expect(session.accountId, isNot('me'));
    await sync.sync();
    expect((await auth.signOut()).isOk, isTrue);
    sync.close();
    expect(LocalMatchStore(device.storage).load(.soloBot), isNotNull);
    expect(device.logs.ids, hasLength(1));
  });

  test(
    'another player finds no match, and the first one gets theirs back',
    () async {
      final device = Device()..sail(5);
      await device.sync(remote);
      await device.play('open');
      await device.play('fight', slot: 'voyage');
      final auth = FakePlayerAuthRepository(
        session: const SessionDto(
          accountId: 'other',
          email: 'other@example.com',
          role: .member,
          idleMinutes: 60,
        ),
      );
      // The session of the first one has ended without signing out.
      final session = CorsairSessionStatus();
      final theirs = FakeRemoteSaves();
      final sync = session.sync = device.open(theirs, account: 'other');
      await OfflineFallbackAuthRepository(
        remote: auth,
        accountDecks: AccountDeckCopy(device.storage)..save('me', const []),
        localMatches: LocalMatchStore(device.storage),
        modeMatches: [device.voyageFights],
        matchLogs: device.logs,
        sessionStatus: session,
      ).signIn(email: 'other@example.com', password: 'seven calm harbors');
      await sync.sync();
      sync.close();
      expect(theirs.saves.values.where((save) => save.data != null), isEmpty);
      expect(device.logs.ids, isEmpty);
      expect(device.voyages.load(), isNull);

      await device.sync(remote);
      expect(device.voyageFights.load(.soloBot), isNotNull);
      expect(LocalMatchStore(device.storage).load(.soloBot), isNotNull);
      expect(device.logs.ids, hasLength(2));
    },
  );

  test('a run from a newer version stays in the account', () async {
    final chrome = Device()..sail(5);
    await chrome.sync(remote);
    final save = remote.saves['voyage']!;
    remote.saves['voyage'] = .new(
      name: 'voyage',
      revision: save.revision + 1,
      format: save.format,
      data: '{"current":{"run":{"new":1}}}',
    );
    final text = remote.saves['voyage']!.data;
    final here = chrome.voyageRuns.current!.id;
    await chrome.sync(remote);
    expect(chrome.voyageRuns.current!.id, here);
    expect(remote.saves['voyage']!.data, text);
  });

  group('in the app', () {
    Finder byName(String name) => find.byKey(ValueKey(name));

    Future<void> tap(WidgetTester tester, String name) async {
      await tester.ensureVisible(byName(name));
      await tester.pumpAndSettle();
      await tester.tap(byName(name));
      await tester.pumpAndSettle();
    }

    /// Opens the app on [device], signed in.
    Future<void> open(WidgetTester tester, Device device, {String? at}) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final session = CorsairSessionStatus();
      await tester.pumpWidget(
        CorsairApp(
          key: UniqueKey(),
          dependencies: CorsairDependencies.offline(
            storage: WatchedAppStorage(device.storage),
            authRepository: FakePlayerAuthRepository(
              session: const SessionDto(
                accountId: 'me',
                email: 'captain@example.com',
                role: .member,
                idleMinutes: 60,
              ),
            ),
            sessionStatus: session,
            saves: remote,
          ),
          initialLocation: at,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a voyage carries over, and another one waits', (tester) async {
      final chrome = Device()..sail(5);
      await chrome.sync(remote);
      final first = chrome.voyageRuns.current!.id;

      final windows = Device()..sail(6);
      await open(tester, windows, at: CorsairRoutes.voyage);
      expect(byName('corsair_waiting_voyage_0'), findsOneWidget);
      final leader = chrome.catalog
          .require(chrome.voyages.load()!.leaderId)
          .nameWithId;
      expect(find.textContaining('with 0 wins, as $leader.'), findsOneWidget);
      await tap(tester, 'corsair_waiting_voyage_0_switch');
      expect(windows.voyageRuns.current!.id, first);
      await tester.pump(const Duration(seconds: 3));
      await chrome.sync(remote);
      expect(chrome.voyageRuns.others, hasLength(1));

      await tap(tester, 'corsair_waiting_voyage_0_delete');
      await tap(tester, 'corsair_waiting_confirm_delete');
      expect(byName('corsair_waiting_voyage_0'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await chrome.sync(remote);
      expect(chrome.voyageRuns.others, isEmpty);
    });
  });
}
