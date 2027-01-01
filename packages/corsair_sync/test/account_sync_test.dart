import 'dart:async';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_sync/corsair_sync.dart';
import 'package:fake_async/fake_async.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:test/test.dart';

import 'device.dart';

final _offline = ApiError(code: .networkError, message: 'Offline.');

void main() {
  late FakeRemoteSaves remote;
  setUp(() => remote = FakeRemoteSaves());

  /// Two devices that both know `a`.
  Future<(Device, Device)> twoDevices() async {
    final browser = Device(remote)..['voyage'] = 'a';
    final windows = Device(remote);
    await browser.sync.sync();
    await windows.sync.sync();
    expect(windows['voyage'], 'a');
    return (browser, windows);
  }

  String? inAccount(String name) => remote.saves[name]?.data;

  test('what one device has, the other one gets', () async {
    final (browser, windows) = await twoDevices();
    expect(windows.came, [
      {'voyage'},
    ]);
    expect(browser.came, isEmpty);
    expect(windows.statuses.map((s) => s.runtimeType), [
      SyncStarting,
      SyncDone,
    ]);
    windows['voyage'] = 'b';
    await windows.sync.sync();
    await browser.sync.sync();
    expect(browser['voyage'], 'b');
    // Without a change, nothing is sent.
    final sent = remote.puts.length;
    await windows.sync.sync();
    await browser.sync.sync();
    expect(remote.puts, hasLength(sent));
  });

  test('what was on both devices before the account is joined', () async {
    final browser = Device(remote)..['voyage'] = 'chrome';
    final windows = Device(remote)..['voyage'] = 'windows';
    await browser.sync.sync();
    await windows.sync.sync();
    await browser.sync.sync();
    for (final text in [browser['voyage'], windows['voyage']]) {
      expect(text, 'chrome windows');
    }
  });

  test('changes on both sides are joined, also at the same time', () async {
    final (browser, windows) = await twoDevices();
    browser['voyage'] = 'a b';
    windows['voyage'] = 'a c';
    await Future.wait([browser.sync.sync(), windows.sync.sync()]);
    await browser.sync.sync();
    await windows.sync.sync();
    expect(browser['voyage'], 'a b c');
    expect(windows['voyage'], 'a b c');
    expect(inAccount('voyage'), 'a b c');
  });

  test('what is deleted on one device goes on the other', () async {
    final (browser, windows) = await twoDevices();
    browser['voyage'] = null;
    await browser.sync.sync();
    await windows.sync.sync();
    expect(windows['voyage'], isNull);
    expect(inAccount('voyage'), isNull);
    // It can come again.
    windows['voyage'] = 'z';
    await windows.sync.sync();
    await browser.sync.sync();
    expect(browser['voyage'], 'z');
  });

  test('a deletion takes no change along', () async {
    final (browser, windows) = await twoDevices();
    browser['voyage'] = null;
    windows['voyage'] = 'b';
    await browser.sync.sync();
    await windows.sync.sync();
    await browser.sync.sync();
    expect(browser['voyage'], 'b');

    windows['voyage'] = null;
    browser['voyage'] = 'c';
    await browser.sync.sync();
    await windows.sync.sync();
    expect(windows['voyage'], 'c');
  });

  test('a server that has lost something gets it back', () async {
    final (browser, windows) = await twoDevices();
    windows['voyage'] = 'a b';
    await windows.sync.sync();
    final old = {...remote.saves};
    remote.goBackTo(const {});
    await browser.sync.sync();
    expect(browser['voyage'], 'a');
    expect(inAccount('voyage'), 'a');
    await windows.sync.sync();
    expect(windows['voyage'], 'a b', reason: 'nothing is lost');

    // And one from an old backup does not win.
    windows['voyage'] = 'a b c';
    await windows.sync.sync();
    remote.goBackTo(old);
    await windows.sync.sync();
    expect(windows['voyage'], 'a b c');
    expect(inAccount('voyage'), 'a b c');
  });

  test(
    'without a connection it waits, and a lost answer counts once',
    () async {
      final (browser, windows) = await twoDevices();
      remote.error = _offline;
      windows['voyage'] = 'b';
      await windows.sync.sync();
      expect(windows.statuses.last, isA<SyncWaiting>());
      expect(windows['voyage'], 'b');
      remote
        ..error = null
        // The change arrives, and its answer does not.
        ..beforeAnswer = (request) async {
          if (request == 'put voyage') {
            remote.beforeAnswer = null;
            await remote.put(
              PutSaveRequest(
                name: 'voyage',
                base: remote.saves['voyage']!.revision,
                format: 1,
                data: 'b',
              ),
            );
            remote.error = _offline;
          }
        };
      await windows.sync.sync();
      expect(windows.statuses.last, isA<SyncWaiting>());
      remote.error = null;
      final sent = remote.puts.length;
      await windows.sync.sync();
      await browser.sync.sync();
      expect(browser['voyage'], 'b');
      expect(remote.puts, hasLength(sent));
      expect(windows.statuses.last, isA<SyncDone>());
    },
  );

  test('a change while the answer is on its way is not lost', () async {
    final (browser, windows) = await twoDevices();
    browser['voyage'] = 'a b';
    remote.beforeAnswer = (request) async {
      if (request == 'put voyage') {
        remote.beforeAnswer = null;
        browser['voyage'] = 'a b c';
      }
    };
    await browser.sync.sync();
    expect(inAccount('voyage'), 'a b');
    await browser.sync.sync();
    await windows.sync.sync();
    expect(windows['voyage'], 'a b c');

    // The same while the text of the other device comes.
    windows['voyage'] = 'a b c d';
    await windows.sync.sync();
    remote.beforeAnswer = (request) async {
      if (request == 'get') {
        remote.beforeAnswer = null;
        browser['voyage'] = 'a b c e';
      }
    };
    await browser.sync.sync();
    expect(browser['voyage'], 'a b c d e');
  });

  test('nothing changes under an open match', () async {
    final (browser, windows) = await twoDevices();
    windows
      ..['voyage'] = 'b'
      ..['arena'] = 'won';
    await windows.sync.sync();
    browser.isPlaying = true;
    await browser.sync.sync();
    expect(browser['voyage'], 'a');
    expect(browser['arena'], isNull);
    browser
      ..['voyage'] = 'a match'
      ..['arena'] = 'lost';
    await browser.sync.sync();
    expect(inAccount('voyage'), 'b', reason: 'the other one was faster');
    expect(inAccount('arena'), 'won');
    browser.isPlaying = false;
    await browser.sync.sync();
    expect(inAccount('voyage'), 'a b match');
    expect(browser['arena'], 'lost won');
  });

  test('a match goes to the account while it is played', () async {
    final (browser, windows) = await twoDevices();
    browser
      ..isPlaying = true
      ..['voyage'] = 'a match'
      ..['arena'] = 'later';
    await browser.sync.sync();
    await windows.sync.sync();
    expect(windows['voyage'], 'a match');
    expect(windows['arena'], isNull);
  });

  test('an older app leaves alone what it does not know', () async {
    final newer = Device(remote, format: 2)..['voyage'] = 'a';
    await newer.sync.sync();
    final older = Device(remote)
      ..['voyage'] = 'b'
      ..['arena'] = 'x';
    await older.sync.sync();
    expect(older['voyage'], 'b');
    expect(inAccount('voyage'), 'a');
    expect(inAccount('arena'), 'x');
    expect(
      older.statuses.last,
      isA<SyncIncomplete>().having((s) => s.isTooOld, 'isTooOld', isTrue),
    );

    // The same if it only finds out from the text.
    final strange = Device(remote, format: 2)..['voyage'] = 'new';
    await strange.sync.sync();
    await newer.sync.sync();
    expect(newer['voyage'], 'a');
    expect(newer.statuses.last, isA<SyncIncomplete>());
  });

  test('what is damaged here stays as it is, on both sides', () async {
    final (browser, _) = await twoDevices();
    browser
      ..['voyage'] = 'damaged'
      ..['arena'] = 'x';
    await browser.sync.sync();
    expect(browser['voyage'], 'damaged');
    expect(inAccount('voyage'), 'a');
    expect(inAccount('arena'), 'x');
  });

  test(
    'a full device says so, and tries again once something changes',
    () async {
      final (browser, windows) = await twoDevices();
      browser['voyage'] = 'b';
      await browser.sync.sync();
      windows.voyage.hasRoom = false;
      await windows.sync.sync();
      expect(windows['voyage'], 'a');
      expect(
        windows.statuses.last,
        isA<SyncIncomplete>().having((s) => s.isDeviceFull, 'full', isTrue),
      );
      windows.voyage.hasRoom = true;
      // It can be large, so it is not fetched each time.
      final requests = <String>[];
      remote.beforeAnswer = (request) async => requests.add(request);
      await windows.sync.sync();
      expect(requests, ['list']);
      expect(windows.statuses.last, isA<SyncIncomplete>());
      windows['voyage'] = 'c';
      await windows.sync.sync();
      expect(windows['voyage'], 'b c');
      expect(inAccount('voyage'), 'b c');
    },
  );

  test('what the server refuses stays here, and the rest goes on', () async {
    final device = Device(remote)
      ..['voyage'] = 'a'
      ..['arena'] = 'x';
    remote.beforeAnswer = (request) async =>
        remote.error = request == 'put voyage'
        ? ApiError(code: .validationFailed, message: 'Too long.')
        : null;
    await device.sync.sync();
    expect(inAccount('arena'), 'x');
    expect(
      device.statuses.last,
      isA<SyncIncomplete>().having((s) => s.refusal, 'refusal', 'Too long.'),
    );

    // Not again before it changes.
    final requests = <String>[];
    remote
      ..error = null
      ..beforeAnswer = (request) async => requests.add(request);
    await device.sync.sync();
    expect(requests, ['list']);
    expect(device.statuses.last, isA<SyncIncomplete>());
    device['voyage'] = 'b';
    await device.sync.sync();
    expect(inAccount('voyage'), 'b');
  });

  group('accounts', () {
    test('somebody else gets nothing of the player before', () async {
      final device = Device(remote)..['voyage'] = 'mine';
      await device.sync.sync();
      // Made while the session had ended, so the account does not have it.
      device
        ..account = null
        ..['arena'] = 'late';
      await device.sync.sync();
      expect(device.statuses.last, isA<SyncSignedOut>());

      final theirs = FakeRemoteSaves();
      final asOther = Device(theirs, account: 'other');
      asOther.storage.texts.addAll(device.storage.texts);
      await asOther.sync.sync();
      expect(asOther['voyage'], isNull);
      expect(asOther['arena'], isNull);
      expect(theirs.saves, isEmpty);
      asOther['voyage'] = 'theirs';
      await asOther.sync.sync();

      // The first player comes back to this device.
      final back = Device(remote);
      back.storage.texts.addAll(asOther.storage.texts);
      await back.sync.sync();
      expect(back['voyage'], 'mine');
      expect(back['arena'], 'late');
      expect(inAccount('arena'), 'late');
      expect(inAccount('voyage'), 'mine');
      expect(theirs.saves['voyage']?.data, 'theirs');
    });

    test('what belongs to the device stays for the next player', () async {
      final device = Device(remote)..['look'] = 'dark';
      await device.sync.sync();
      await device.sync.beforeSignOut();
      await device.sync.signedOut();
      final sent = remote.puts.length;
      await device.sync.sync();
      expect(remote.puts, hasLength(sent));

      final theirs = FakeRemoteSaves();
      final asOther = Device(theirs, account: 'other');
      asOther.storage.texts.addAll(device.storage.texts);
      await asOther.sync.sync();
      expect(asOther['look'], 'dark');
      expect(theirs.saves['look']?.data, 'dark');
    });

    test('nobody gets in the way of what has no room to wait', () async {
      final device = Device(remote)..['voyage'] = 'mine';
      await device.sync.sync();
      device['voyage'] = 'mine late';
      final theirs = FakeRemoteSaves();
      final asOther = Device(theirs, account: 'other');
      asOther.storage.texts.addAll(device.storage.texts);
      asOther.storage.isFull = true;
      await asOther.sync.sync();
      expect(asOther['voyage'], 'mine late');
      expect(theirs.saves, isEmpty);
      expect(
        asOther.statuses.last,
        isA<SyncIncomplete>().having((s) => s.isDeviceFull, 'full', isTrue),
      );
      expect(await asOther.sync.makeWayFor('other'), isFalse);

      asOther.storage.isFull = false;
      await asOther.sync.sync();
      expect(asOther['voyage'], isNull);
      expect(asOther.statuses.last, isA<SyncDone>());
    });

    test(
      'what the app forgets while an answer is late is not deleted',
      () async {
        final device = Device(remote)..['voyage'] = 'a';
        await device.sync.sync();
        device['arena'] = 'x';
        final answer = Completer<void>();
        remote.beforeAnswer = (request) => answer.future;
        await device.sync.beforeSignOut(patience: Duration.zero);
        device
          ..['voyage'] = null
          ..['arena'] = null;
        answer.complete();
        await pumpEventQueue();
        remote.beforeAnswer = null;
        await device.sync.signedOut();
        await device.sync.sync();
        expect(inAccount('voyage'), 'a');
        expect(device['voyage'], 'a');
        expect(device['arena'], 'x');
      },
    );

    test('a failed sign-out brings nothing old back', () async {
      final device = Device(remote)..['voyage'] = 'a';
      remote.error = _offline;
      await device.sync.beforeSignOut();
      device.sync.staysSignedIn();
      device['voyage'] = 'b';
      remote.error = null;
      await device.sync.sync();
      expect(inAccount('voyage'), 'b');
      device.sync.close();
    });

    test('a deletion elsewhere counts after signing in again', () async {
      final device = Device(remote)..['voyage'] = 'a';
      await device.sync.sync();
      await device.sync.beforeSignOut();
      await device.sync.signedOut();
      final other = Device(remote);
      await other.sync.sync();
      other['voyage'] = null;
      await other.sync.sync();
      await device.sync.sync();
      expect(device['voyage'], isNull);
      expect(inAccount('voyage'), isNull);
    });

    test('what waits without room asks the server no more often', () {
      fakeAsync((async) {
        final device = Device(remote);
        device.storage.texts['sync.state'] = '{"owner":"me","seen":{}}';
        device.storage.texts['sync.left.me'] = '{"unknown":"x"}';
        var requests = 0;
        remote.beforeAnswer = (_) async => requests++;
        device.watched.write('voyage', 'a');
        async.elapse(const Duration(minutes: 1));
        expect(requests, lessThan(4));
        expect(device['sync.left.me'], contains('unknown'));
        device.sync.close();
      });
    });

    test('signing out deletes nothing from the account', () async {
      final (browser, _) = await twoDevices();
      browser['arena'] = 'last';
      await browser.sync.beforeSignOut();
      expect(inAccount('arena'), 'last');
      browser
        ..account = null
        ..['arena'] = null;
      await browser.sync.signedOut();
      await browser.sync.sync();
      browser.account = 'me';
      await browser.sync.sync();
      expect(browser['arena'], 'last');
      expect(browser['voyage'], 'a');
    });

    test('what did not get there before signing out waits here', () async {
      final (browser, _) = await twoDevices();
      browser['arena'] = 'last';
      remote.error = _offline;
      await browser.sync.beforeSignOut();
      remote.error = null;
      browser
        ..account = null
        ..['arena'] = null;
      await browser.sync.signedOut();
      browser.account = 'me';
      await browser.sync.sync();
      expect(browser['arena'], 'last');
      expect(inAccount('arena'), 'last');
      expect(browser.storage.texts.keys, isNot(contains('sync.left.me')));
    });

    test('an answer after signing out changes nothing', () async {
      final (browser, windows) = await twoDevices();
      windows['voyage'] = 'b';
      await windows.sync.sync();
      remote.beforeAnswer = (request) async {
        if (request == 'get') browser.account = null;
      };
      await browser.sync.sync();
      expect(browser['voyage'], 'a');
      expect(browser.statuses.last, isA<SyncSignedOut>());
    });
  });

  group('many of one kind', () {
    test('come and go on every device', () async {
      final a = Device(remote)
        ..['log:1'] = 'one'
        ..['log:2'] = 'two';
      final b = Device(remote)..['log:3'] = 'three';
      await a.sync.sync();
      await b.sync.sync();
      await a.sync.sync();
      expect(a['log:3'], 'three');
      b['log:1'] = null;
      await b.sync.sync();
      await a.sync.sync();
      expect(a['log:1'], isNull);
      expect(b['log:2'], 'two');
    });

    test('more than one answer can have', () async {
      final a = Device(remote);
      for (var n = 0; n < 45; n++) {
        a['log:$n'] = '$n';
      }
      await a.sync.sync();
      final b = Device(remote);
      await b.sync.sync();
      expect(
        [for (var n = 0; n < 45; n++) b['log:$n']],
        [for (var n = 0; n < 45; n++) '$n'],
      );
    });

    test(
      'those here go to the account before others take their place',
      () async {
        final a = Device(remote)..['log:1'] = 'one';
        await a.sync.sync();
        final b = Device(remote)..['log:2'] = 'two';
        var hasPut = false;
        remote.beforeAnswer = (request) async {
          if (request != 'put log:2') return;
          hasPut = true;
          expect(b['log:1'], isNull);
        };
        await b.sync.sync();
        expect(hasPut, isTrue);
        expect(b['log:1'], 'one');
      },
    );

    test('a smaller device deletes nothing, and the oldest go', () async {
      final a = Device(remote, mostInAccount: 2, keepsLogs: true)
        ..['log:1'] = 'one'
        ..['log:2'] = 'two';
      await a.sync.sync();
      a['log:1'] = null;
      await a.sync.sync();
      expect(inAccount('log:1'), 'one');
      expect(a['log:1'], isNull, reason: 'it does not come back');

      a['log:3'] = 'three';
      await a.sync.sync();
      await a.sync.sync();
      expect(inAccount('log:1'), isNull);
      expect(inAccount('log:2'), 'two');
      expect(inAccount('log:3'), 'three');
      // They stay on the device, and are not sent again.
      a['log:4'] = 'four';
      await a.sync.sync();
      final sent = remote.puts.length;
      await a.sync.sync();
      expect(a['log:2'], 'two');
      expect(remote.puts, hasLength(sent));
    });
  });

  test('a change goes out after a pause, and none after the end', () {
    fakeAsync((async) {
      final device = Device(remote);
      device.watched.write('voyage', 'a');
      async.elapse(const Duration(seconds: 1));
      device.watched.write('voyage', 'b');
      expect(remote.puts, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(remote.puts, ['voyage']);
      expect(inAccount('voyage'), 'b');

      remote.error = _offline;
      device.watched.write('voyage', 'c');
      async.elapse(const Duration(seconds: 3));
      remote.error = null;
      async.elapse(const Duration(minutes: 1));
      expect(inAccount('voyage'), 'c');

      device.watched.remove('voyage');
      device.sync.close();
      async.elapse(const Duration(minutes: 5));
      expect(inAccount('voyage'), 'c');
      expect(async.pendingTimers, isEmpty);
    });
  });
}
