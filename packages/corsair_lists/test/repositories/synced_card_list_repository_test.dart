import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

final _offline = ApiError(code: .networkError, message: 'No connection.');

const _one = CardCounts(toBuy: 1);
const _two = CardCounts(toBuy: 2);

CardStep _buy(String cardId, [int copies = 1]) =>
    CardStep(cardId, toBuy: copies);

void main() {
  late MemoryAppStorage storage;
  late FakeCardLists server;
  String? account;

  setUp(() {
    storage = MemoryAppStorage();
    server = FakeCardLists();
    account = null;
  });

  SyncedCardListRepository open() => SyncedCardListRepository(
    remote: server,
    storage: storage,
    accountId: () => account,
  );

  Future<CardListsCopy> load(CardListRepository lists) async =>
      (await lists.load()).valueOrNull!;

  test('without an account they stay here, and then move there once', () async {
    await open().change([_buy('A', 2), _buy('B')]);
    expect((await load(open())).lists['A'], _two);
    expect(server.sent, isEmpty);

    server.lists = CardLists(const {'A': CardCounts(owned: 3, toBuy: 1)});
    account = 'ana';
    final lists = open();
    await Future.wait([lists.load(), lists.load()]);
    final moved = CardLists(const {
      'A': CardCounts(owned: 3, toBuy: 2),
      'B': _one,
    });
    expect(server.lists, moved);
    expect(await load(open()), CardListsCopy(moved));

    account = null;
    lists.forgetAccount();
    expect((await load(open())).lists, CardLists());
  });

  test('a change without a connection is kept and sent later', () async {
    account = 'ana';
    server.lists = CardLists(const {'A': _one});
    await open().load();
    server.error = _offline;
    final kept = await open().change([_buy('A')]);
    expect(
      kept.valueOrNull,
      CardListsCopy(CardLists(const {'A': _two}), isSynced: false),
    );
    expect(await load(open()), kept.valueOrNull);

    server.error = null;
    expect(await load(open()), CardListsCopy(CardLists(const {'A': _two})));
    expect(server.lists['A'], _two);
  });

  test('adds what is on no list, and only if it knows the lists', () async {
    final backup = CardLists(const {
      'A': CardCounts(owned: 3),
      'B': _one,
      'not a card': _one,
    });
    await open().change([_buy('A')]);
    expect((await open().addMissing(backup)).valueOrNull, 1);
    expect((await load(open())).lists, CardLists(const {'A': _one, 'B': _one}));

    storage = MemoryAppStorage();
    server.lists = CardLists(const {'A': CardCounts(owned: 3)});
    account = 'ana';
    final lists = open();
    server.error = _offline;
    // The account may well have these cards, so they must not go on top.
    expect((await lists.addMissing(backup)).isErr, isTrue);
    server.error = null;
    await lists.load();
    expect(server.lists.counts, hasLength(1));
    expect((await lists.addMissing(backup)).valueOrNull, 1);
    expect(
      server.lists,
      CardLists(const {'A': CardCounts(owned: 3), 'B': _one}),
    );
    server.error = _offline;
    expect((await lists.addMissing(backup)).isErr, isTrue);
    server.error = null;
    expect((await lists.addMissing(backup)).valueOrNull, 0);
  });

  test('a step whose answer got lost counts once', () async {
    account = 'ana';
    final lists = open();
    await lists.load();
    server
      ..error = _offline
      ..losesAnswers = true;
    await lists.change([_buy('A')]);
    server.losesAnswers = false;
    await lists.change([_buy('A')]);
    server.error = null;
    expect((await load(lists)).lists['A'], _two);
    expect(server.lists['A'], _two);
  });

  test('a step goes on top of what another device did', () async {
    account = 'ana';
    server.lists = CardLists(const {'A': _one});
    final lists = open();
    await lists.load();
    server.lists = CardLists(const {'A': CardCounts(owned: 1, toBuy: 5)});
    final result = await lists.change([_buy('A')]);
    expect(
      result.valueOrNull?.lists['A'],
      const CardCounts(owned: 1, toBuy: 6),
    );
    expect(server.lists['A'], const CardCounts(owned: 1, toBuy: 6));
  });

  test('a refused change goes away and blocks nothing', () async {
    account = 'ana';
    final lists = open();
    await lists.load();
    server.error = ApiError(code: .validationFailed, message: 'Too many.');
    final refused = await lists.change([_buy('A')]);
    expect(refused.errorOrNull?.message, 'Too many.');
    server.error = null;
    await lists.change([_buy('B')]);
    expect(server.lists, CardLists(const {'B': _one}));
    expect(await load(lists), CardListsCopy(server.lists));
  });

  test('quick taps while one is on its way all count', () async {
    account = 'ana';
    final lists = open();
    await lists.load();
    final gate = Completer<void>();
    server.delay = gate.future;
    final taps = [
      for (var n = 0; n < 5; n++) lists.change([const CardStep('A', owned: 1)]),
    ];
    gate.complete();
    await Future.wait(taps);
    expect(server.lists['A'].owned, 5);
  });

  test('more changes than fit into one request go in several', () async {
    account = 'ana';
    await open().change([
      for (var n = 0; n < maxCardListChanges + 1; n++) _buy('A-$n'),
    ]);
    expect([for (final request in server.sent) request.steps.length], [200, 1]);
    expect(server.lists.counts, hasLength(maxCardListChanges + 1));
  });

  group('an account that is full', () {
    late _SmallAccount full;

    SyncedCardListRepository open() => SyncedCardListRepository(
      remote: full,
      storage: storage,
      accountId: () => account,
    );

    setUp(() async {
      server.lists = CardLists(const {'B': CardCounts(owned: 5)});
      full = _SmallAccount(server);
      await open().change([_buy('A', 2), const CardStep('B', wanted: 1)]);
      account = 'ana';
    });

    test('leaves the lists on the device, and says why', () async {
      final lists = open();
      final all = CardLists(const {
        'A': _two,
        'B': CardCounts(owned: 5, wanted: 1),
      });
      final refused = CardListsCopy(all, isSynced: false, moveProblem: 'Full.');
      expect(await load(lists), refused);
      expect(await load(lists), refused);

      full.room = 2;
      expect(await load(lists), CardListsCopy(all));
      expect(server.lists, all);
    });

    test('loses no card of the device that is tapped', () async {
      final lists = open();
      await lists.load();
      await lists.change([_buy('A')]);
      expect((await load(open())).lists['A'].toBuy, 3);
      await lists.change([_buy('A', -2), const CardStep('B', owned: 1)]);
      expect((await load(open())).lists['A'], _one);
      expect(server.lists['B'].owned, 6);
    });

    test('loses no copy that goes from one list to another', () async {
      final lists = open();
      await lists.load();
      const got = CardStep('A', owned: 1, toBuy: -1);
      expect((await lists.change([got])).isOk, isTrue);
      expect(
        (await load(open())).lists['A'],
        const CardCounts(owned: 1, toBuy: 1),
      );

      final gate = Completer<void>();
      full.delay = gate.future;
      final moving = lists.load();
      await pumpEventQueue();
      final change = lists.change([got]);
      gate.complete();
      await Future.wait([moving, change]);
      expect((await load(open())).lists['A'], const CardCounts(owned: 2));
    });

    test('keeps a tap from while the move was on its way', () async {
      final lists = open();
      final gate = Completer<void>();
      full.delay = gate.future;
      final moving = lists.load();
      await pumpEventQueue();
      expect(full.requests, 1);
      final taps = lists.change([_buy('A'), const CardStep('B', owned: 1)]);
      gate.complete();
      await Future.wait([moving, taps]);
      expect(
        (await load(open())).lists,
        CardLists(const {
          'A': CardCounts(toBuy: 3),
          'B': CardCounts(owned: 6, wanted: 1),
        }),
      );
      expect(server.lists['B'].owned, 6);
    });

    test('leaves none of its numbers to the next player', () async {
      final lists = open();
      await lists.load();
      lists.forgetAccount();
      account = null;
      expect(
        await load(lists),
        CardListsCopy(CardLists(const {'A': _two, 'B': CardCounts(wanted: 1)})),
      );
    });
  });

  test('without room to remember the move, the cards stay here', () async {
    await open().change([_buy('A', 2)]);
    account = 'ana';
    storage.isFull = true;
    server.error = _offline;
    await open().load();
    server.error = null;
    expect((await load(open())).moveProblem, contains('no room'));
    storage.isFull = false;
    expect((await load(open())).lists['A'], _two);
    expect(server.lists['A'], _two);
  });

  test('a step counts from the higher number, on the device or not', () async {
    await open().change([const CardStep('A', owned: 2, wanted: 9)]);
    account = 'ana';
    server.lists = CardLists(const {
      'A': CardCounts(owned: 3, wanted: 2, toBuy: 1),
    });
    final full = _SmallAccount(server)..refusesAll = true;
    final again = SyncedCardListRepository(
      remote: full,
      storage: storage,
      accountId: () => account,
    );
    await again.load();
    full.refusesAll = false;
    await again.change([const CardStep('A', owned: -2, wanted: -8, toBuy: 1)]);
    expect(server.lists['A'], const CardCounts(owned: 1, wanted: 1, toBuy: 2));
  });

  test(
    'lists from before the sign-in are there while it cannot move',
    () async {
      await open().change([_buy('A', 2), _buy('B')]);
      account = 'ana';
      server
        ..lists = CardLists(const {'A': _one})
        ..error = _offline;
      final lists = open();
      expect(
        (await load(lists)).lists,
        CardLists(const {'A': _two, 'B': _one}),
      );
      // The step counts from what the player sees, also downwards.
      await lists.change([_buy('B', -1), _buy('A')]);
      expect(
        (await load(open())).lists,
        CardLists(const {'A': CardCounts(toBuy: 3)}),
      );
      server.error = null;
      expect((await load(open())).isSynced, isTrue);
      expect(server.lists['B'], const CardCounts());
    },
  );

  test('a tap while the lists move counts once', () async {
    await open().change([_buy('A', 2)]);
    account = 'ana';
    final lists = open();
    final gate = Completer<void>();
    server.delay = gate.future;
    final moving = lists.load();
    await pumpEventQueue();
    server.delay = null;
    final tap = lists.change([_buy('A')]);
    gate.complete();
    await Future.wait([moving, tap]);
    expect(server.lists['A'].toBuy, 3);
    expect(await load(lists), CardListsCopy(server.lists));
  });

  test('a card number that the server refuses is refused at once', () async {
    final refused = await open().change([_buy('A' * 65)]);
    expect(refused.errorOrNull?.code, ApiErrorCode.validationFailed);
    expect(storage.texts, isEmpty);
  });

  test('lists of an earlier player do not come back', () async {
    account = 'ana';
    server.lists = CardLists(const {'A': _one});
    final lists = open();
    await lists.load();
    server.error = _offline;
    account = 'ben';
    await lists.load();
    account = null; // His session ended by itself.
    expect((await load(lists)).lists, CardLists());
  });

  test('nobody gets the lists or changes of somebody else', () async {
    account = 'ana';
    final lists = open();
    server.lists = CardLists(const {'A': _one});
    await lists.load();
    server.error = _offline;
    await lists.change([_buy('B')]);

    // Another player on the same device, also without a connection.
    lists.forgetAccount();
    account = 'ben';
    expect((await load(lists)).lists, CardLists());
    server
      ..error = null
      ..lists = CardLists();
    await lists.load();
    expect(server.lists, CardLists());

    account = 'ana';
    await lists.load();
    expect(server.lists, CardLists(const {'B': _one}));
  });

  test('an answer from before the sign-out keeps nothing', () async {
    account = 'ana';
    server.lists = CardLists(const {'A': _one});
    final lists = open();
    final gate = Completer<void>();
    server.delay = gate.future;
    final late = lists.load();
    await pumpEventQueue();
    lists.forgetAccount();
    account = null;
    gate.complete();
    expect((await late).valueOrNull?.lists, CardLists());
    expect(storage.texts, isEmpty);
  });

  test('the account works in a browser that stores nothing', () async {
    storage.isFull = true;
    expect((await open().change([_buy('A')])).isOk, isFalse);
    account = 'ana';
    final lists = open();
    await lists.load();
    await lists.change([_buy('A')]);
    expect(server.lists['A'], _one);
    expect((await load(lists)).lists['A'], _one);
  });

  test('damaged storage counts as nothing', () async {
    storage.texts['card_lists'] = '{"cards":[{"cardId":1}]}';
    expect((await load(open())).lists, CardLists());
  });
}

/// Has [room] for one card, and refuses a request that needs more.
final class _SmallAccount(final FakeCardLists _server)
    implements RemoteCardLists {
  int room = 1;
  bool refusesAll = false;
  int requests = 0;
  Future<void>? delay;

  @override
  Future<ApiResult<CardLists>> load() => _server.load();

  @override
  Future<ApiResult<CardLists>> change(ChangeCardListsRequest request) async {
    requests++;
    await delay;
    return refusesAll || _server.lists.plus(request.steps).counts.length > room
        ? Err(ApiError(code: .validationFailed, message: 'Full.'))
        : await _server.change(request);
  }
}
