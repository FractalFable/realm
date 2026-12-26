import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:realm_protocol/realm_protocol.dart';

const _passphrase = 'moss-lantern-owl';

void main() {
  late NewVaultKeys vault;
  late NewVaultKeys other;
  setUpAll(() async {
    vault = await VaultKey.create(_passphrase);
    other = await VaultKey.create(_passphrase);
  });

  late FakeVaultRepository server;
  late MemoryStorage disk;
  late MemoryOfflineStorage database;
  late OfflineCopy copy;
  setUp(() async {
    server = FakeVaultRepository()..keys = vault.keys;
    disk = MemoryStorage();
    database = MemoryOfflineStorage();
    copy = OfflineCopy(database);
    await copy.saveKeys(vault.keys);
  });

  void connect({required bool isUp}) => server.error = isUp
      ? null
      : ApiError(code: .networkError, message: 'No connection.');

  /// Opens the notes on this device, or with another [on] on that one.
  Future<EncryptedVaultStore> open({
    OfflineCopy? on,
    bool opensOffline = false,
  }) async => EncryptedVaultStore(
    (await VaultKey.openWithRecoveryKey(vault.keys, vault.recoveryKey))!,
    server,
    Outbox(on == null ? disk : MemoryStorage(), vault.keys.vaultId),
    copy: on ?? copy,
    opensOffline: opensOffline,
  );

  NoteDocument draft(String text) => NoteDocument(
    id: newBlobId(),
    title: text,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  Future<List<String>> titles(LocalVaultStore store) async =>
      [for (final note in await store.listNotes()) note.title]..sort();

  Future<NoteDocument> change(
    LocalVaultStore store,
    NoteDocument note,
    String title,
  ) => store.saveNote(
    note.copyWith(title: title),
    expectedRevision: note.revision,
  );

  test('has the last notes that the server confirmed, encrypted', () async {
    final store = await open();
    await store.listNotes();
    final first = await store.saveNote(draft('Herbs'));
    await change(store, first, 'Better herbs');
    final gone = await store.saveNote(draft('Gone'));
    await store.deleteNote(gone.id);
    await store.close();
    expect('${database.texts}', isNot(contains('erbs')));

    connect(isUp: false);
    for (final opensOffline in [true, false]) {
      final later = await open(opensOffline: opensOffline);
      expect(await titles(later), ['Better herbs']);
      expect(later.isOffline, isTrue);
    }
  });

  test('without a copy, or with half of one, it says that the server cannot '
      'be reached', () async {
    connect(isUp: false);
    await expectLater(
      (await open()).listNotes(),
      throwsA(isA<VaultUnavailableException>()),
    );
    connect(isUp: true);
    // Saved before the notes were loaded for the first time.
    await (await open()).saveNote(draft('Herbs'));
    connect(isUp: false);
    await expectLater(
      (await open(opensOffline: true)).listNotes(),
      throwsA(isA<VaultUnavailableException>()),
    );
  });

  test('an answer of the server counts more than the copy', () async {
    await (await open()).listNotes();
    server.error = ApiError(code: .unauthorized, message: 'Sign in.');
    await expectLater(
      (await open()).listNotes(),
      throwsA(isA<VaultUnavailableException>()),
    );
  });

  test('what was written without a connection is there after the next start '
      'without one, and is sent later', () async {
    var store = await open();
    await store.listNotes();
    final note = await store.saveNote(draft('Herbs'));
    connect(isUp: false);
    await expectLater(
      change(store, note, 'More herbs'),
      throwsA(isA<VaultUnavailableException>()),
    );
    await store.close();

    store = await open(opensOffline: true);
    expect(await titles(store), ['More herbs']);
    expect(store.unsentNoteIds, {note.id});
    connect(isUp: true);
    expect(await store.sendUnsent(), isEmpty);
    await store.refresh();
    expect(store.isOffline, isFalse);
    expect(server.blobs[note.id]!.revision, 1);
    expect(await titles(await open()), ['More herbs']);
  });

  test('keeps both texts if another device changed a note meanwhile', () async {
    var store = await open();
    await store.listNotes();
    final note = await store.saveNote(draft('Herbs'));
    await store.close();
    final phone = await open(on: OfflineCopy(MemoryOfflineStorage()));
    await phone.listNotes();
    await change(phone, note, 'Theirs');

    connect(isUp: false);
    store = await open(opensOffline: true);
    final kept = (await store.listNotes()).single;
    await expectLater(
      change(store, kept, 'Mine'),
      throwsA(isA<VaultUnavailableException>()),
    );
    connect(isUp: true);
    expect(await store.sendUnsent(), hasLength(1));
    expect(await titles(store), ['Mine (copy)', 'Theirs']);
  });

  test('a refresh that gets no answer holds no text back, and an old answer '
      'takes none away', () async {
    final store = await open();
    await store.listNotes();
    final note = await store.saveNote(draft('Herbs'));
    final slow = Completer<void>();
    server.delay = slow.future;
    final refresh = store.refresh();
    server.delay = null;
    final before = server.blobs[note.id]!;
    await change(store, note, 'More herbs');
    // It answers with what it had when it was asked.
    final after = server.blobs[note.id]!;
    server.blobs[note.id] = before;
    slow.complete();
    await slow.future; // The fake server has waited longer, so it is first.
    server.blobs[note.id] = after;
    await refresh;
    expect(await titles(store), ['More herbs']);
  });

  test('a page that is slow brings back nothing that was forgotten', () async {
    final store = await open();
    await store.listNotes();
    await copy.forget();
    await store.saveNote(draft('Herbs'));
    await store.refresh();
    await copy.keys();
    expect(database.texts, isEmpty);
  });

  test('forgets the notes of another vault, and of one that is gone', () async {
    final store = await open();
    await store.saveNote(draft('Herbs'));
    await store.listNotes();
    await copy.saveKeys(other.keys);
    expect(await copy.notes(other.keys.vaultId), isNull);
    expect(database.texts.keys, ['keys']);
    await copy.saveKeys(null);
    expect(database.texts, isEmpty);
  });

  test('a damaged copy is as good as none', () async {
    database.texts['keys'] = '{"vaultId":';
    expect(await copy.keys(), isNull);
  });

  group('VaultCubit', () {
    Future<VaultCubit> start() async {
      final cubit = VaultCubit(server, disk, copy: copy);
      addTearDown(cubit.close);
      await cubit.load();
      return cubit;
    }

    test('opens without a connection with the passphrase, and only with '
        'that', () async {
      await (await open()).listNotes();
      connect(isUp: false);
      final cubit = await start();
      expect((cubit.state as VaultLocked).isOffline, isTrue);
      await cubit.unlock('wrong passphrase');
      expect(
        (cubit.state as VaultLocked).problem,
        VaultProblem.wrongPassphrase,
      );
      await cubit.recover(vault.recoveryKey, 'another-river-52');
      expect((cubit.state as VaultLocked).problem, VaultProblem.unreachable);
      expect((await copy.keys())!.revision, 0);
      await cubit.unlock(_passphrase);
      final store = (cubit.state as VaultOpen).store;
      expect(await store.listNotes(), isEmpty);
      expect(store.isOffline, isTrue);
      expect(
        await cubit.changeKeys(current: _passphrase, newRecoveryKey: true),
        VaultProblem.unreachable,
      );
    });

    test('recovers with the newest notes once the server answers', () async {
      await (await open()).listNotes();
      connect(isUp: false);
      final cubit = await start();
      connect(isUp: true);
      await cubit.recover(vault.recoveryKey, 'another-river-52');
      final store = (cubit.state as VaultOpen).store;
      await store.listNotes();
      expect(store.isOffline, isFalse);
    });

    test('knows a new passphrase the next time without a connection', () async {
      final cubit = await start();
      await cubit.unlock(_passphrase);
      expect(
        await cubit.changeKeys(
          current: _passphrase,
          newPassphrase: 'another-river-52',
        ),
        isNull,
      );
      await (cubit.state as VaultOpen).store.listNotes();
      await cubit.lock();
      connect(isUp: false);
      await cubit.unlock(_passphrase);
      expect(
        (cubit.state as VaultLocked).problem,
        VaultProblem.wrongPassphrase,
      );
      await cubit.unlock('another-river-52');
      expect(cubit.state, isA<VaultOpen>());
    });

    test('does not open the copy for somebody who is signed out', () async {
      server.error = ApiError(code: .unauthorized, message: 'Sign in.');
      expect((await start()).state, isA<VaultFailure>());
    });

    test('forgets the copy once the server has no vault', () async {
      server.keys = null;
      expect((await start()).state, isA<VaultMissing>());
      expect(database.texts, isEmpty);
    });
  });
}
