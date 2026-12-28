import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:realm_protocol/realm_protocol.dart';

const _first = 'moss-lantern-owl';
const _second = 'another-river-52';

void main() {
  late FakeVaultRepository server;
  late MemoryStorage disk;
  late int signedOut;
  setUp(() {
    server = FakeVaultRepository();
    disk = MemoryStorage();
    signedOut = 0;
  });

  Future<VaultCubit> open() async {
    final cubit = VaultCubit(server, disk, onSignedOut: () => signedOut++);
    addTearDown(cubit.close);
    await cubit.load();
    return cubit;
  }

  Future<(VaultCubit, String recoveryKey)> setUpVault() async {
    final cubit = await open();
    await cubit.create(_first);
    final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
    cubit.confirmRecoveryKey();
    return (cubit, key);
  }

  void fail(ApiErrorCode? code) =>
      server.error = code == null ? null : ApiError(code: code, message: 'No.');

  VaultProblem? problem(VaultCubit cubit) => switch (cubit.state) {
    VaultMissing(:final problem) || VaultLocked(:final problem) => problem,
    _ => null,
  };

  final note = NoteDocument(
    id: newBlobId(),
    title: 'Plan',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  test('sets up a vault, shows its recovery key once, and opens it '
      'again', () async {
    final (cubit, recoveryKey) = await setUpVault();
    expect(recoveryKey, hasLength(39));
    expect('${const VaultRecoveryKeyShown('x')}', isNot(contains('x')));
    await (cubit.state as VaultOpen).store.saveNote(note);
    await cubit.lock();
    expect(cubit.state, isA<VaultLocked>());

    final next = await open();
    expect(next.state, isA<VaultLocked>());
    for (final wrong in ['', 'wrong passphrase']) {
      await next.unlock(wrong);
      expect(problem(next), VaultProblem.wrongPassphrase);
    }
    await next.unlock(_first);
    final notes = await (next.state as VaultOpen).store.listNotes();
    expect(notes.single.title, 'Plan');
  });

  test('nobody reads a setting of this device once the vault is locked, also '
      'while a note is still being saved', () async {
    final (cubit, _) = await setUpVault();
    final VaultOpen(:store, :settings) = cubit.state as VaultOpen;
    await settings.write('ai', 'sk-secret');
    final gate = Completer<void>();
    server.delay = gate.future;
    final saving = store.saveNote(note);
    final locking = cubit.lock();
    await pumpEventQueue();
    expect(cubit.state, isA<VaultLocked>());
    expect(await settings.read('ai'), isNull);
    expect(await settings.write('ai', 'other'), isFalse);
    gate.complete();
    server.delay = null;
    await (saving, locking).wait;

    await cubit.unlock(_first);
    final again = (cubit.state as VaultOpen).settings;
    expect(await again.read('ai'), 'sk-secret');
    await cubit.close();
    expect(await again.read('ai'), isNull);
  });

  test('refuses a weak passphrase before it asks the server', () async {
    final cubit = await open();
    for (final (text, reason) in [
      ('short', VaultProblem.tooShort),
      ('x' * 200, VaultProblem.tooLong),
      ('password1234', VaultProblem.tooCommon),
    ]) {
      await cubit.create(text);
      expect(problem(cubit), reason);
    }
    expect(server.keys, isNull);
  });

  for (final again in [_first, _second]) {
    test('a vault whose answer got lost still shows its recovery key, then '
        'with ${again == _first ? 'the same' : 'another'} '
        'passphrase', () async {
      final cubit = await open();
      server.keySaveFails = .late;
      await cubit.create(_first);
      expect(problem(cubit), VaultProblem.unreachable);
      server.keys = server.late;
      fail(.networkError);
      await cubit.create(again);
      expect(problem(cubit), VaultProblem.unreachable);
      fail(null);
      await cubit.create(again);
      final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
      cubit.confirmRecoveryKey();
      await cubit.lock();
      await cubit.unlock(again);
      expect(cubit.state, isA<VaultOpen>());
      await cubit.lock();
      await cubit.recover(key, 'third-passphrase');
      expect(cubit.state, isA<VaultOpen>());
    });
  }

  test('a vault that arrives late is not lost for another one', () async {
    final cubit = await open();
    server.keySaveFails = .late;
    await cubit.create(_first);
    expect(problem(cubit), VaultProblem.unreachable);
    final gate = Completer<void>();
    server.delay = gate.future;
    final again = cubit.create(_second);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    server.keys = server.late;
    gate.complete();
    await again;
    final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
    cubit.confirmRecoveryKey();
    await cubit.lock();
    await cubit.unlock(_second);
    expect(cubit.state, isA<VaultOpen>());
    await cubit.lock();
    await cubit.recover(key, 'third-passphrase');
    expect(cubit.state, isA<VaultOpen>());
  });

  test('closing while the vault is made stores none', () async {
    final cubit = await open();
    final making = cubit.create(_first);
    await cubit.close();
    await making;
    expect(server.keys, isNull);

    final other = await open();
    server.keySaveFails = .before;
    await other.create(_first);
    final gate = Completer<void>();
    server.delay = gate.future;
    final again = other.create(_first);
    await other.close();
    gate.complete();
    await again;
    expect(server.keys, isNull);
  });

  test('locking waits until a new recovery key was seen', () async {
    final (cubit, _) = await setUpVault();
    final gate = Completer<void>();
    server.delay = gate.future;
    final changing = cubit.changeKeys(current: _first, newRecoveryKey: true);
    final locking = cubit.lock();
    gate.complete();
    expect(await changing, isNull);
    await locking;
    final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
    await cubit.lock();
    expect(cubit.state, isA<VaultRecoveryKeyShown>());
    cubit.confirmRecoveryKey();
    await cubit.lock();
    await cubit.recover(key, _second);
    expect(cubit.state, isA<VaultOpen>());
  });

  test('the recovery works although the answer got lost', () async {
    final (cubit, key) = await setUpVault();
    await cubit.lock();
    server.keySaveFails = .before;
    await cubit.recover(key, _second);
    expect(problem(cubit), VaultProblem.unsure);
    server.keySaveFails = .afterwards;
    await cubit.recover(key, _second);
    expect(cubit.state, isA<VaultOpen>());
  });

  for (final newRecoveryKey in [false, true]) {
    test('the next try finds out that the last change worked, '
        '${newRecoveryKey ? 'with' : 'without'} a recovery key', () async {
      final (cubit, _) = await setUpVault();
      Future<VaultProblem?> change() => cubit.changeKeys(
        current: _first,
        newPassphrase: _second,
        newRecoveryKey: newRecoveryKey,
      );
      server.keySaveFails = .late;
      expect(await change(), VaultProblem.unsure);
      server.keys = server.late;
      expect(await change(), isNull);
      if (newRecoveryKey) {
        final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
        cubit.confirmRecoveryKey();
        await cubit.lock();
        await cubit.recover(key, _second);
      } else {
        await cubit.lock();
        await cubit.unlock(_second);
      }
      expect(cubit.state, isA<VaultOpen>());
    });
  }

  test('a recovery key that arrived without an answer is shown by the next '
      'change of the passphrase', () async {
    final (cubit, _) = await setUpVault();
    server.keySaveFails = .late;
    await cubit.changeKeys(current: _first, newRecoveryKey: true);
    server.keys = server.late;
    expect(
      await cubit.changeKeys(current: _first, newPassphrase: _second),
      isNull,
    );
    final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
    cubit.confirmRecoveryKey();
    await cubit.lock();
    await cubit.recover(key, 'third-passphrase');
    expect(cubit.state, isA<VaultOpen>());
  });

  test('a recovery key that arrived without an answer is shown when the vault '
      'is unlocked', () async {
    final (cubit, _) = await setUpVault();
    server.keySaveFails = .late;
    await cubit.changeKeys(current: _first, newRecoveryKey: true);
    await cubit.lock();
    await cubit.unlock(_first);
    expect(cubit.state, isA<VaultOpen>());
    await cubit.lock();
    server.keys = server.late;
    await cubit.unlock(_first);
    final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
    cubit.confirmRecoveryKey();
    await cubit.lock();
    await cubit.recover(key, _second);
    expect(cubit.state, isA<VaultOpen>());
  });

  test('after a late recovery key was shown, the next one is really '
      'new', () async {
    final (cubit, _) = await setUpVault();
    server.keySaveFails = .late;
    await cubit.changeKeys(current: _first, newRecoveryKey: true);
    server.keys = server.late;
    await cubit.lock();
    await cubit.unlock(_first);
    final late = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
    cubit.confirmRecoveryKey();
    await cubit.changeKeys(current: _first, newRecoveryKey: true);
    expect((cubit.state as VaultRecoveryKeyShown).recoveryKey, isNot(late));
  });

  test('two recovery keys that arrive late are both shown', () async {
    final (cubit, _) = await setUpVault();
    Future<String> arrive(VaultKeysDto? keys) async {
      server.keys = keys;
      await cubit.lock();
      await cubit.unlock(_first);
      final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
      cubit.confirmRecoveryKey();
      return key;
    }

    server.keySaveFails = .late;
    await cubit.changeKeys(current: _first, newRecoveryKey: true);
    final a = server.late;
    server.keySaveFails = .before;
    await cubit.changeKeys(current: _first, newPassphrase: _second);
    server
      ..keys = a
      ..keySaveFails = .late;
    await cubit.changeKeys(current: _first, newRecoveryKey: true);
    final b = server.late;
    final shown = await arrive(a);
    expect(await arrive(b), isNot(shown));
  });

  test('a conflict that nobody can look into does not lose the recovery '
      'key', () async {
    final cubit = await open();
    server.keySaveFails = .late;
    await cubit.create(_first);
    // The next try got as far as the other passphrase, but was not answered.
    final late = server.late!;
    final key = await VaultKey.openWithPassphrase(late, _first);
    server
      ..keys = await key!.withPassphrase(late, _second)
      ..isGoneAfterKeySave = true;
    await cubit.create(_second);
    expect(problem(cubit), VaultProblem.unreachable);
    fail(null);
    await cubit.create(_second);
    expect(cubit.state, isA<VaultRecoveryKeyShown>());
  });

  test('after a change without an answer, another one is possible', () async {
    final (cubit, _) = await setUpVault();
    server.keySaveFails = .before;
    await cubit.changeKeys(current: _first, newPassphrase: _second);
    expect(
      await cubit.changeKeys(
        current: _first,
        newPassphrase: 'third-passphrase',
      ),
      isNull,
    );
    await cubit.lock();
    await cubit.unlock('third-passphrase');
    expect(cubit.state, isA<VaultOpen>());
  });

  test('a second tab does not make a second vault', () async {
    final slow = await open();
    await setUpVault();
    final keys = server.keys;
    await slow.create(_second);
    expect(slow.state, isA<VaultLocked>());
    expect(server.keys, keys);
    await slow.unlock(_first);
    expect(slow.state, isA<VaultOpen>());
  });

  test('the recovery key opens the vault, and sets a new passphrase', () async {
    final (cubit, recoveryKey) = await setUpVault();
    await (cubit.state as VaultOpen).store.saveNote(note);
    await cubit.lock();
    await cubit.recover('0000', _second);
    expect(problem(cubit), VaultProblem.wrongRecoveryKey);
    await cubit.recover(recoveryKey, 'short');
    expect(problem(cubit), VaultProblem.tooShort);
    await cubit.recover(recoveryKey.toLowerCase(), _second);
    final store = (cubit.state as VaultOpen).store;
    expect(await store.listNotes(), hasLength(1));
    await cubit.lock();
    await cubit.unlock(_first);
    expect(problem(cubit), VaultProblem.wrongPassphrase);
    await cubit.unlock(_second);
    expect(cubit.state, isA<VaultOpen>());
  });

  test('changes the passphrase, and only with the current one', () async {
    final (cubit, _) = await setUpVault();
    expect(
      await cubit.changeKeys(current: 'wrong', newPassphrase: _second),
      VaultProblem.wrongPassphrase,
    );
    expect(
      await cubit.changeKeys(current: '', newRecoveryKey: true),
      VaultProblem.wrongPassphrase,
    );
    expect(
      await cubit.changeKeys(current: _first, newPassphrase: _second),
      isNull,
    );
    expect(cubit.state, isA<VaultOpen>());
    await cubit.lock();
    await cubit.unlock(_second);
    expect(cubit.state, isA<VaultOpen>());
  });

  test('a new recovery key replaces the old one', () async {
    final (cubit, old) = await setUpVault();
    expect(
      await cubit.changeKeys(current: _first, newRecoveryKey: true),
      isNull,
    );
    final next = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
    cubit.confirmRecoveryKey();
    await cubit.lock();
    await cubit.recover(old, _second);
    expect(problem(cubit), VaultProblem.wrongRecoveryKey);
    await cubit.recover(next, _second);
    expect(cubit.state, isA<VaultOpen>());
  });

  test('a new recovery key is shown although the answer got lost', () async {
    final (cubit, _) = await setUpVault();
    server.keySaveFails = .afterwards;
    expect(
      await cubit.changeKeys(current: _first, newRecoveryKey: true),
      isNull,
    );
    expect(cubit.state, isA<VaultRecoveryKeyShown>());
  });

  test('says so if nobody knows which keys count', () async {
    final (cubit, _) = await setUpVault();
    server.keySaveFails = .before;
    expect(
      await cubit.changeKeys(current: _first, newRecoveryKey: true),
      VaultProblem.unsure,
    );
    expect(cubit.state, isA<VaultOpen>());
  });

  test('says when somebody else changed the keys meanwhile', () async {
    final (cubit, _) = await setUpVault();
    final gate = Completer<void>();
    final other = await open();
    await other.unlock(_first);
    server.delay = gate.future;
    final results = [
      cubit.changeKeys(current: _first, newPassphrase: _second),
      other.changeKeys(current: _first, newPassphrase: 'third-passphrase'),
    ];
    gate.complete();
    expect(
      await Future.wait(results),
      unorderedEquals([null, VaultProblem.changedElsewhere]),
    );
  });

  test('without the server, nothing opens, and it can be tried '
      'again', () async {
    fail(.networkError);
    final cubit = await open();
    expect(cubit.state, isA<VaultFailure>());
    fail(null);
    await cubit.load();
    expect(cubit.state, isA<VaultMissing>());
    await setUpVault();
    await cubit.load();
    fail(.serviceUnavailable);
    await cubit.unlock(_first);
    expect(problem(cubit), VaultProblem.unreachable);
    fail(.unauthorized);
    await cubit.unlock(_first);
    expect(signedOut, 1);
  });

  test('a vault that the host deleted can be set up anew', () async {
    final (cubit, _) = await setUpVault();
    await cubit.lock();
    server.keys = null;
    await cubit.unlock(_first);
    expect(cubit.state, isA<VaultMissing>());
  });

  test('closing while the vault opens leaves nothing open', () async {
    await setUpVault();
    final cubit = await open();
    final opening = cubit.unlock(_first);
    await cubit.close();
    await opening;
    expect(cubit.state, isNot(isA<VaultOpen>()));
  });
}
