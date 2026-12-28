import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:realm_protocol/realm_protocol.dart';

void main() {
  late NewVaultKeys vault;
  setUpAll(() async => vault = await VaultKey.create('moss-lantern-owl'));

  late FakeVaultRepository server;
  late MemoryStorage disk;
  late int signedOut;
  setUp(() {
    server = FakeVaultRepository();
    disk = MemoryStorage();
    signedOut = 0;
  });

  /// Another page or device. Without [storage] it is another device.
  Future<EncryptedVaultStore> open({MemoryStorage? storage}) async {
    final key = await VaultKey.openWithRecoveryKey(
      vault.keys,
      vault.recoveryKey,
    );
    return EncryptedVaultStore(
      key!,
      server,
      Outbox(storage ?? MemoryStorage(), vault.keys.vaultId),
      onSignedOut: () => signedOut++,
    );
  }

  NoteDocument draft(String text, {String? id, int revision = 0}) =>
      NoteDocument(
        id: id ?? newBlobId(),
        title: 'Plan',
        blocks: [RichTextBlock(id: 'b1', text: text)],
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        revision: revision,
      );

  String textOf(NoteDocument? note) =>
      (note!.blocks.single as RichTextBlock).text;

  NoteDocument edit(NoteDocument note, String text) => note.copyWith(
    blocks: [RichTextBlock(id: 'b1', text: text)],
  );

  /// What a new device finds, by text.
  Future<List<String>> kept() async =>
      [for (final note in await (await open()).listNotes()) textOf(note)]
        ..sort();

  void fail(ApiErrorCode? code) =>
      server.error = code == null ? null : ApiError(code: code, message: 'No.');

  int used() => [
    for (final MapEntry(:key, :value) in disk.texts.entries)
      key.length + value.length,
  ].fold(0, (a, b) => a + b);

  final isUnavailable = isA<VaultUnavailableException>();
  final isConflict = isA<VaultRevisionConflictException>();

  test('another device finds what this one saved, changed, and '
      'deleted', () async {
    final store = await open();
    expect(await store.listNotes(), isEmpty);
    final first = await store.saveNote(draft('one'));
    await store.saveNote(draft('two'));
    final changed = await store.saveNote(
      edit(first, 'one, better'),
      expectedRevision: first.revision,
    );
    expect(changed.revision, 1);
    expect(await kept(), ['one, better', 'two']);
    expect(await store.deleteNote(first.id), isTrue);
    expect(await store.deleteNote(first.id), isFalse);
    expect(await kept(), ['two']);
    expect(store.unsentNoteIds, isEmpty);
  });

  test('who may read a note does not change when it was written', () async {
    NoteDocument close(NoteDocument note, {bool isClosed = true}) =>
        note.copyWith(excludeFromCloudAi: isClosed);
    final here = await open();
    final there = await open();
    final note = await here.saveNote(draft('one'));
    await there.listNotes();
    final closed = await here.saveNote(close(note), expectedRevision: 0);
    expect(closed.revision, 1);
    expect(closed.excludeFromCloudAi, isTrue);
    expect(closed.updatedAt, note.updatedAt);

    // The other device does not know that yet, and still hears of it.
    await expectLater(
      there.saveNote(edit(note, 'two'), expectedRevision: 0),
      throwsA(isConflict),
    );
    expect((await there.getNote(note.id))!.excludeFromCloudAi, isTrue);
    expect(await kept(), ['one', 'two']);

    final changed = await here.saveNote(
      edit(close(closed, isClosed: false), 'three'),
      expectedRevision: 1,
    );
    expect(changed.updatedAt.isAfter(note.updatedAt), isTrue);
  });

  test('a note that one device has closed to cloud AI is closed after a clash, '
      'and so is the copy', () async {
    NoteDocument close(NoteDocument note) =>
        note.copyWith(excludeFromCloudAi: true);
    Future<Map<String, bool>> closed() async => {
      for (final note in await (await open()).listNotes())
        textOf(note): note.excludeFromCloudAi,
    };
    final there = await open();
    final note = await there.saveNote(draft('one'));

    // Closed here without a connection. Then the page closes.
    final here = await open(storage: disk);
    await here.listNotes();
    fail(.networkError);
    await expectLater(
      here.saveNote(close(note), expectedRevision: 0),
      throwsA(isUnavailable),
    );
    fail(null);
    await there.saveNote(edit(note, 'two'), expectedRevision: 0);
    final later = await open(storage: disk);
    final notes = await later.listNotes();
    expect(
      {for (final note in notes) textOf(note): note.excludeFromCloudAi},
      {'one': true, 'two': true},
    );
    expect(await later.sendUnsent(), isEmpty);
    expect(later.unsentNoteIds, isEmpty);
    expect(await closed(), {'one': true, 'two': true});

    // The other way round: closed there, written here.
    final other = await there.saveNote(draft('three'));
    await later.refresh();
    await there.saveNote(close(other), expectedRevision: 0);
    await expectLater(
      later.saveNote(edit(other, 'four'), expectedRevision: 0),
      throwsA(isConflict),
    );
    expect(await closed(), {
      'one': true,
      'two': true,
      'three': true,
      'four': true,
    });
  });

  group('closing a note that somebody else is writing', () {
    late EncryptedVaultStore there;
    late EncryptedVaultStore here;
    late NoteDocument note;

    Future<void> writeThere(String text) async {
      await there.refresh();
      final now = (await there.getNote(note.id))!;
      await there.saveNote(
        edit(now, text).copyWith(excludeFromCloudAi: false),
        expectedRevision: now.revision,
      );
    }

    // It clashes, and again before the server hears of it. So it waits.
    setUp(() async {
      there = await open();
      note = await there.saveNote(draft('one'));
      here = await open(storage: disk);
      await here.listNotes();
      await writeThere('two');
      server.afterSave = () async {
        if (server.blobs.length < 2) {
          return; // The copy of the text here comes first.
        }
        server.afterSave = null;
        await writeThere('three');
      };
      await expectLater(
        here.saveNote(
          note.copyWith(excludeFromCloudAi: true),
          expectedRevision: 0,
        ),
        throwsA(isConflict),
      );
      expect(here.unsentNoteIds, {note.id});
      expect(textOf(await here.getNote(note.id)), 'three');
      expect((await here.getNote(note.id))!.excludeFromCloudAi, isTrue);
    });

    test('takes their next text without another copy', () async {
      await writeThere('four');
      final conflicts = await here.sendUnsent();
      expect(conflicts.single.copyId, isNull);
      expect(here.unsentNoteIds, isEmpty);
      final found = await (await open()).listNotes();
      expect(
        {for (final n in found) textOf(n): n.excludeFromCloudAi},
        {'one': true, 'four': true},
      );
    });

    test('also after a restart', () async {
      await writeThere('four');
      final later = await open(storage: disk);
      await later.listNotes();
      expect(later.unsentNoteIds, isEmpty);
      expect(await kept(), ['four', 'one']);
      expect((await later.getNote(note.id))!.excludeFromCloudAi, isTrue);
    });

    test('does not bring back what they delete', () async {
      await there.refresh();
      await there.deleteNote(note.id);
      expect((await here.sendUnsent()).single.copyId, isNull);
      expect(await here.getNote(note.id), isNull);
      expect(here.unsentNoteIds, isEmpty);
      expect(await kept(), ['one']);
    });

    test('keeps what is written here on top', () async {
      final now = (await here.getNote(note.id))!;
      await writeThere('four');
      await expectLater(
        here.saveNote(edit(now, 'mine'), expectedRevision: now.revision),
        throwsA(isConflict),
      );
      expect(await kept(), ['four', 'mine', 'one']);
    });
  });

  test('two pages that have left the same note, one of them closed', () async {
    final note = await (await open()).saveNote(draft('one'));
    final pages = [await open(storage: disk), await open(storage: disk)];
    for (final page in pages) {
      await page.listNotes();
    }
    fail(.networkError);
    for (final (page, change) in [
      (pages.first, edit(note, 'two')),
      (pages.last, note.copyWith(excludeFromCloudAi: true)),
    ]) {
      await expectLater(
        page.saveNote(change, expectedRevision: 0),
        throwsA(isUnavailable),
      );
    }
    fail(null);
    final later = await open(storage: disk);
    await later.listNotes();
    await later.sendUnsent();
    final found = await (await open()).listNotes();
    expect(found.map(textOf), containsAll(['one', 'two']));
    expect(found.every((note) => note.excludeFromCloudAi), isTrue);
  });

  test('a note that was put in the trash without a connection arrives there '
      'later, and keeps what another device wrote', () async {
    final here = await open(storage: disk);
    final there = await open();
    final note = await here.saveNote(draft('one'));
    final other = await here.saveNote(draft('two'));
    await there.listNotes();
    fail(.networkError);
    for (final gone in [note, other]) {
      await expectLater(
        here.saveNote(
          gone.movedToTrash(DateTime.utc(2027)),
          expectedRevision: gone.revision,
        ),
        throwsA(isUnavailable),
      );
    }
    fail(null);
    await there.saveNote(edit(note, 'one, better'), expectedRevision: 0);
    expect(await here.sendUnsent(), hasLength(1));

    final found = await (await open()).listNotes();
    expect(
      {for (final n in found) (textOf(n), n.isInTrash)},
      {('one, better', false), ('one', true), ('two', true)},
    );
  });

  test('a delete spares a newer version that nobody has seen', () async {
    final here = await open();
    final there = await open();
    final note = await here.saveNote(draft('one'));
    await there.listNotes();
    await there.saveNote(edit(note, 'one, better'), expectedRevision: 0);
    await here.refresh(); // Nobody has looked at the result.
    await expectLater(
      here.deleteNote(note.id, seen: note),
      throwsA(isConflict),
    );
    expect(await kept(), ['one, better']);
    final seen = await here.getNote(note.id);
    expect(await here.deleteNote(note.id, seen: seen), isTrue);
    expect(await kept(), isEmpty);
  });

  test('another device reads the earlier versions, and the server cannot pass '
      'one off as another', () async {
    final here = await open();
    final first = await here.saveNote(draft('one'));
    final second = await here.saveNote(edit(first, 'two'), expectedRevision: 0);
    await here.saveNote(edit(second, 'three'), expectedRevision: 1);
    final other = await here.saveNote(draft('other'));

    final there = await open();
    final found = await there.listVersions(first.id);
    expect(found.map((v) => v.revision), [1, 0]);
    expect(textOf(await there.getVersion(first.id, 0)), 'one');
    expect(await there.getVersion(first.id, 7), isNull);

    final versions = server.versions[first.id]!;
    versions[0] = versions[1]!; // Another revision.
    expect(await there.getVersion(first.id, 0), isNull);
    versions[0] = EncryptedBlobEnvelope.fromJson({
      ...versions[1]!.toJson(),
      'revision': 0,
    });
    expect(await there.getVersion(first.id, 0), isNull);
    versions[0] = server.blobs[other.id]!; // Another note.
    expect(await there.getVersion(first.id, 0), isNull);
  });

  test('promises to keep a version only if the server has it', () async {
    final here = await open();
    final there = await open();
    final note = await here.saveNote(draft('one'));
    await there.listNotes();
    await here.keepVersion(note);
    expect(await here.listVersions(note.id), isEmpty, reason: 'it is now');

    fail(.networkError);
    await expectLater(here.keepVersion(note), throwsA(isUnavailable));
    await expectLater(here.listVersions(note.id), throwsA(isUnavailable));
    await expectLater(here.getVersion(note.id, 0), throwsA(isUnavailable));
    await expectLater(
      here.saveNote(edit(note, 'two'), expectedRevision: 0),
      throwsA(isUnavailable),
    );
    fail(null);
    await expectLater(here.keepVersion(note), throwsA(isUnavailable));
    await here.sendUnsent();
    await here.keepVersion((await here.getNote(note.id))!);
    await expectLater(there.keepVersion(note), throwsA(isUnavailable));
  });

  test('text is safe on the device while a version is being kept', () async {
    final store = await open(storage: disk);
    final note = await store.saveNote(draft('one'));
    final gate = Completer<void>();
    server.delay = gate.future;
    final keeping = store.keepVersion(note);
    final saving = store.saveNote(edit(note, 'two'), expectedRevision: 0);
    await pumpEventQueue();
    expect(disk.texts, isNotEmpty);
    gate.complete();
    await Future.wait([keeping, saving]);
    expect(await kept(), ['two']);
  });

  test('a version that arrives after the vault was locked stays '
      'closed', () async {
    final store = await open();
    final note = await store.saveNote(draft('one'));
    await store.saveNote(edit(note, 'two'), expectedRevision: 0);
    final gate = Completer<void>();
    server.delay = gate.future;
    final version = expectLater(
      store.getVersion(note.id, 0),
      throwsA(isUnavailable),
    );
    await store.close();
    gate.complete();
    await version;
  });

  test('a save whose answer got lost is not stored twice, and no '
      'conflict', () async {
    final store = await open(storage: disk);
    await store.listNotes();
    server.losesNextAnswer = true;
    final note = draft('one');
    await expectLater(store.saveNote(note), throwsA(isUnavailable));
    expect(store.unsentNoteIds, {note.id});
    expect(textOf(await store.getNote(note.id)), 'one');

    // The person goes on writing, with the revision that they know.
    await store.saveNote(edit(note, 'one two'), expectedRevision: 0);
    expect(store.unsentNoteIds, isEmpty);
    expect(disk.texts, isEmpty);
    expect(await kept(), ['one two']);
  });

  test('changes while the server is away are sent later, the last text '
      'last', () async {
    final store = await open();
    final note = await store.saveNote(draft('one'));
    fail(.networkError);
    for (final text in ['two', 'three', 'four']) {
      await expectLater(
        store.saveNote(edit(note, text), expectedRevision: note.revision),
        throwsA(isUnavailable),
      );
    }
    await expectLater(store.sendUnsent(), throwsA(isUnavailable));
    fail(null);
    await store.sendUnsent();
    expect(store.unsentNoteIds, isEmpty);
    expect(await kept(), ['four']);
  });

  test('after the page was closed, the next one sends what was left', () async {
    final store = await open(storage: disk);
    final note = await store.saveNote(draft('one'));
    server.losesNextAnswer = true;
    await expectLater(
      store.saveNote(edit(note, 'two')),
      throwsA(isUnavailable),
    );
    fail(.unauthorized);
    await expectLater(
      store.saveNote(edit(note, 'three')),
      throwsA(isUnavailable),
    );
    expect(signedOut, 1);
    expect(disk.texts.values.join(), isNot(contains('three')));

    fail(null);
    final next = await open(storage: disk);
    expect(textOf((await next.listNotes()).single), 'three');
    expect(await kept(), ['three']);
    expect(disk.texts, isEmpty);
  });

  test('what is left behind waits on if the server is still away', () async {
    fail(.networkError);
    final store = await open(storage: disk);
    await expectLater(store.saveNote(draft('one')), throwsA(isUnavailable));
    final next = await open(storage: disk);
    fail(.networkError);
    await expectLater(next.listNotes(), throwsA(isUnavailable));
    expect(disk.texts, hasLength(1));
    fail(null);
    await next.listNotes();
    expect(await kept(), ['one']);
    expect(disk.texts, isEmpty);
  });

  test('of two devices, both texts are kept', () async {
    final here = await open(storage: disk);
    final there = await open();
    final note = await here.saveNote(draft('one'));
    await there.listNotes();
    await there.saveNote(edit(note, 'from there'), expectedRevision: 0);

    final error = await here
        .saveNote(edit(note, 'from here'), expectedRevision: 0)
        .then<Object?>((_) => null, onError: (Object e) => e);
    expect(error, isConflict);
    final copyId = (error! as VaultRevisionConflictException).copyId!;
    expect(textOf(await here.getNote(note.id)), 'from there');
    expect(textOf(await here.getNote(copyId)), 'from here');
    expect((await here.getNote(copyId))!.title, 'Plan (copy)');
    expect(await kept(), ['from here', 'from there']);
    expect(here.unsentNoteIds, isEmpty);
    expect(disk.texts, isEmpty);

    // The next change here builds on the text from there.
    final now = (await here.getNote(note.id))!;
    await here.saveNote(edit(now, 'both'), expectedRevision: now.revision);
    expect(await kept(), ['both', 'from here']);
  });

  test('a caller with an old revision does not overwrite', () async {
    final store = await open();
    final note = await store.saveNote(draft('one'));
    await store.saveNote(edit(note, 'two'), expectedRevision: 0);
    await expectLater(
      store.saveNote(edit(note, 'old'), expectedRevision: 0),
      throwsA(isConflict),
    );
    expect(await kept(), ['old', 'two']);
  });

  test('a note that was deleted elsewhere while it was changed here is '
      'kept', () async {
    final here = await open();
    final note = await here.saveNote(draft('one'));
    final there = await open();
    await there.listNotes();
    await there.deleteNote(note.id);
    await expectLater(
      here.saveNote(edit(note, 'still needed'), expectedRevision: 0),
      throwsA(isConflict),
    );
    expect(await here.getNote(note.id), isNull);
    expect(await kept(), ['still needed']);
  });

  test('a conflict whose copy cannot be sent keeps it on the device', () async {
    final here = await open(storage: disk);
    final note = await here.saveNote(draft('one'));
    final there = await open();
    await there.listNotes();
    await there.saveNote(edit(note, 'from there'), expectedRevision: 0);
    // The connection fails right after the conflict.
    server.afterSave = () async => server.savesFail = true;
    await expectLater(
      here.saveNote(edit(note, 'from here'), expectedRevision: 0),
      throwsA(isConflict),
    );
    expect(here.unsentNoteIds, hasLength(1));
    server
      ..afterSave = null
      ..savesFail = false;
    expect(await kept(), ['from there']);
    await here.sendUnsent();
    expect(await kept(), ['from here', 'from there']);
  });

  test('two pages of one browser lose no text', () async {
    final first = await open(storage: disk);
    final note = await first.saveNote(draft('one'));
    final second = await open(storage: disk);
    await second.listNotes();
    fail(.networkError);
    for (final (page, text) in [(first, 'first'), (second, 'second')]) {
      await expectLater(
        page.saveNote(edit(note, text), expectedRevision: 0),
        throwsA(isUnavailable),
      );
    }
    fail(null);
    final next = await open(storage: disk);
    await next.listNotes();
    expect(await kept(), ['first', 'second']);
    expect(disk.texts, isEmpty);
  });

  test('a refused change can be shortened, or deleted', () async {
    final store = await open(storage: disk);
    final note = await store.saveNote(draft('one'));
    fail(.badRequest);
    Future<void> refuse(NoteDocument note) => expectLater(
      store.saveNote(note),
      throwsA(isUnavailable.having((e) => e.canRetry, 'canRetry', isFalse)),
    );
    await refuse(edit(note, 'far too long'));
    fail(null);
    await store.saveNote(edit(note, 'short'), expectedRevision: note.revision);
    expect(await kept(), ['short']);

    fail(.badRequest);
    final fresh = draft('never sent');
    await refuse(edit(note, 'too long again'));
    await refuse(fresh);
    fail(null);
    // Others are still sent.
    server.losesNextAnswer = true;
    await expectLater(store.saveNote(draft('two')), throwsA(isUnavailable));
    await store.sendUnsent();
    expect(await kept(), ['short', 'two']);
    expect(await store.deleteNote(note.id), isTrue);
    expect(await store.deleteNote(fresh.id), isTrue);
    expect(await kept(), ['two']);
    expect(disk.texts, isEmpty);
  });

  test('deleting waits for a save on its way, so the note stays '
      'deleted', () async {
    final store = await open();
    final note = draft('one');
    fail(.networkError);
    await expectLater(store.saveNote(note), throwsA(isUnavailable));
    await expectLater(store.deleteNote(note.id), throwsA(isUnavailable));
    expect(await store.getNote(note.id), isNotNull);
    fail(null);
    expect(await store.deleteNote(note.id), isTrue);
    expect(server.deleted, {note.id});
    expect(await kept(), isEmpty);
  });

  test('does not delete a text that this device has not shown', () async {
    final here = await open();
    final note = await here.saveNote(draft('one'));
    final there = await open();
    await there.listNotes();
    await there.saveNote(edit(note, 'newer'), expectedRevision: 0);
    await expectLater(here.deleteNote(note.id), throwsA(isConflict));
    expect(textOf(await here.getNote(note.id)), 'newer');
    expect(await kept(), ['newer']);
  });

  test('refresh brings what others changed, and keeps what is '
      'unsent', () async {
    final here = await open();
    final mine = await here.saveNote(draft('mine'));
    final there = await open();
    await there.listNotes();
    await there.saveNote(draft('theirs'));
    fail(.networkError);
    await expectLater(
      here.saveNote(edit(mine, 'mine, unsent')),
      throwsA(isUnavailable),
    );
    fail(null);
    await here.refresh();
    expect((await here.listNotes()).map(textOf), {'mine, unsent', 'theirs'});
  });

  test('a note that cannot be read is counted, and stays', () async {
    final other = await VaultKey.create('another-passphrase');
    final foreign = await other.key.sealNote(draft('?'), revision: 0);
    server.blobs[foreign.blobId] = foreign;
    final store = await open();
    expect(await store.listNotes(), isEmpty);
    expect(store.unreadableCount, 1);
    expect(server.blobs, hasLength(1));
  });

  test('locking lets a save finish, and then ends everything', () async {
    final store = await open();
    final gate = Completer<void>();
    server.delay = gate.future;
    final save = store.saveNote(draft('last words'));
    final closed = store.close();
    gate.complete();
    await save;
    await closed;
    server.delay = null;
    await expectLater(store.listNotes(), throwsA(isUnavailable));
    await expectLater(store.saveNote(draft('no')), throwsA(isUnavailable));
    expect(await kept(), ['last words']);
  });

  test('a text that is too long for the server is still there after the page '
      'was closed', () async {
    final store = await open(storage: disk);
    final note = await store.saveNote(draft('one'));
    final long = 'x' * 1100000;
    await expectLater(
      store.saveNote(edit(note, long), expectedRevision: 0),
      throwsA(isUnavailable.having((e) => e.canRetry, 'canRetry', isFalse)),
    );
    final next = await open(storage: disk);
    expect(textOf((await next.listNotes()).single), long);
    expect(next.unsentNoteIds, {note.id});
    final now = (await next.getNote(note.id))!;
    await next.saveNote(edit(now, 'short'), expectedRevision: now.revision);
    expect(await kept(), ['short']);
    expect(disk.texts, isEmpty);
  });

  test('what was refused because the vault is full is sent once there is '
      'room', () async {
    server.mostBlobs = 1;
    final store = await open();
    final old = await store.saveNote(draft('old'));
    await expectLater(store.saveNote(draft('new')), throwsA(isUnavailable));
    await store.sendUnsent();
    expect(await kept(), ['old']);
    await store.deleteNote(old.id);
    await store.sendUnsent();
    expect(await kept(), ['new']);
  });

  test('a page that is still open keeps the newer text that it wrote '
      'meanwhile', () async {
    final live = await open(storage: disk);
    final notes = [
      for (final text in ['a', 'b']) await live.saveNote(draft(text)),
    ];
    fail(.networkError);
    for (final note in notes) {
      await expectLater(
        live.saveNote(edit(note, '${textOf(note)}1')),
        throwsA(isUnavailable),
      );
    }
    fail(null);
    // Another page takes over, while the first goes on writing.
    final gate = Completer<void>();
    final other = await open(storage: disk);
    server.afterSave = () {
      server.afterSave = null;
      fail(.networkError);
      return Future.wait([
        for (final note in notes)
          live
              .saveNote(edit(note, '${textOf(note)}2'))
              .then<void>((_) {}, onError: (_) {}),
      ]).whenComplete(() => fail(null)).whenComplete(gate.complete);
    };
    await other.listNotes();
    await gate.future;
    // The first page is closed now, without a connection.
    await (await open(storage: disk)).listNotes();
    expect(await kept(), containsAll(['a2', 'b2']));
  });

  test('a full storage loses nothing that was in it, and says so', () async {
    fail(.networkError);
    final store = await open(storage: disk);
    await expectLater(store.saveNote(draft('one')), throwsA(isUnavailable));
    expect(store.unstoredNoteIds, isEmpty);
    disk.room = used();
    final next = await open(storage: disk);
    server
      ..error = null
      ..savesFail = true;
    await next.listNotes();
    expect(next.unstoredNoteIds, hasLength(1));
    expect(disk.texts, hasLength(1), reason: 'the only copy on this device');
    server.savesFail = false;
    await next.sendUnsent();
    expect(next.unstoredNoteIds, isEmpty);
    // Nothing is doubled by what is still there.
    await (await open(storage: disk)).listNotes();
    expect(await kept(), ['one']);
    expect(disk.texts, isEmpty);
  });

  for (final spare in [0, 200]) {
    test('a conflict in a full storage, with $spare characters to spare, '
        'loses nothing', () async {
      final here = await open(storage: disk);
      final note = await here.saveNote(draft('one'));
      final there = await open();
      await there.listNotes();
      fail(.networkError);
      await expectLater(
        here.saveNote(edit(note, 'here')),
        throwsA(isUnavailable),
      );
      disk.room = used() + spare;
      fail(null);
      await there.saveNote(edit(note, 'there'));
      // The connection fails again right after the conflict.
      server.afterSave = () async => server.savesFail = true;
      expect(await here.sendUnsent(), hasLength(1));
      expect(here.unstoredNoteIds, isEmpty);
      expect(disk.texts, hasLength(1));

      // The page is closed, and another one opened.
      server
        ..afterSave = null
        ..savesFail = false;
      final next = await open(storage: disk);
      await next.listNotes();
      expect(await kept(), ['here', 'there']);
      expect(disk.texts, isEmpty);
    });
  }

  test('a note that never fit does not take the room of one that '
      'did', () async {
    final here = await open(storage: disk);
    final note = await here.saveNote(draft('a' * 90));
    final there = await open();
    await there.listNotes();
    fail(.networkError);
    await expectLater(
      here.saveNote(edit(note, 'b' * 90)),
      throwsA(isUnavailable),
    );
    disk.room = used();
    final small = draft('small');
    await expectLater(here.saveNote(small), throwsA(isUnavailable));
    fail(null);
    await there.saveNote(edit(note, 'there'));
    server.afterSave = () async => server.savesFail = true;
    expect(await here.sendUnsent(), hasLength(1));
    expect(here.unstoredNoteIds, {small.id});

    server
      ..afterSave = null
      ..savesFail = false;
    await (await open(storage: disk)).listNotes();
    expect(await kept(), ['b' * 90, 'there']);
  });

  test('what did not fit is stored once there is room', () async {
    final store = await open(storage: disk);
    disk.room = 1500;
    fail(.networkError);
    final notes = [draft('one'), draft('x' * 200)];
    for (final note in notes) {
      await expectLater(store.saveNote(note), throwsA(isUnavailable));
    }
    expect(store.unstoredNoteIds, {notes.last.id});
    fail(null);
    server.afterSave = () async => server.savesFail = true;
    await expectLater(store.sendUnsent(), throwsA(isUnavailable));
    expect(store.unsentNoteIds, {notes.last.id});
    expect(store.unstoredNoteIds, isEmpty);
  });

  test('nobody conflicts with their own save that got no answer', () async {
    final store = await open();
    final note = draft('one');
    server.losesNextAnswer = true;
    await expectLater(store.saveNote(note), throwsA(isUnavailable));
    server.savesFail = true;
    await expectLater(
      store.saveNote(edit(note, 'two'), expectedRevision: 0),
      throwsA(isUnavailable),
    );
    server.savesFail = false;
    expect(await store.sendUnsent(), isEmpty);
    // The page still has the note as it was before the first try.
    await store.saveNote(edit(note, 'three'), expectedRevision: 0);
    expect(await kept(), ['three']);
    // Now it has an answer, so the old version is old.
    await expectLater(
      store.saveNote(edit(note, 'stale'), expectedRevision: 0),
      throwsA(isConflict),
    );
  });

  test('an own save without an answer does not hide a newer text from '
      'elsewhere', () async {
    final store = await open();
    final note = draft('one');
    server.losesNextAnswer = true;
    await expectLater(store.saveNote(note), throwsA(isUnavailable));
    await store.sendUnsent();
    final there = await open();
    final seen = (await there.listNotes()).single;
    await there.saveNote(edit(seen, 'there'), expectedRevision: 0);
    await store.refresh();
    await expectLater(
      store.saveNote(edit(note, 'here'), expectedRevision: 0),
      throwsA(isConflict),
    );
    expect(await kept(), ['here', 'there']);
  });

  test('a text with the same revision from another device is not '
      'overwritten', () async {
    final here = await open();
    final notes = [
      for (final text in ['a', 'b']) await here.saveNote(draft(text)),
    ];
    final there = await open();
    await there.listNotes();
    server.savesFail = true;
    for (final note in notes) {
      await expectLater(
        here.saveNote(edit(note, '${textOf(note)} here')),
        throwsA(isUnavailable),
      );
    }
    // What a page shows, with a revision that the server has not confirmed.
    final shown = (await here.getNote(notes.last.id))!;
    expect(shown.revision, 1);
    server.savesFail = false;
    for (final note in notes) {
      await there.saveNote(edit(note, '${textOf(note)} there'));
    }
    final sending = here.sendUnsent();
    final typed = expectLater(
      here.saveNote(edit(shown, 'b here, more'), expectedRevision: 1),
      throwsA(isConflict),
    );
    expect((await sending).map((c) => c.noteId), notes.map((n) => n.id));
    await typed;
    expect(await kept(), [
      'a here',
      'a there',
      'b here',
      'b here, more',
      'b there',
    ]);
  });

  test('a proxy without the server behind it makes no copies', () async {
    final store = await open();
    final note = await store.saveNote(draft('one'));
    fail(.notFound);
    for (var i = 0; i < 3; i++) {
      await expectLater(
        store.saveNote(edit(note, 'two')),
        throwsA(isUnavailable),
      );
    }
    fail(null);
    await store.sendUnsent();
    expect(await kept(), ['two']);
  });

  test('nor if only saving is lost', () async {
    final store = await open();
    final note = await store.saveNote(draft('one'));
    server
      ..savesFail = true
      ..saveError = .notFound;
    await expectLater(store.saveNote(edit(note, 'two')), throwsA(isConflict));
    expect(store.unsentNoteIds, hasLength(1));
    await store.sendUnsent();
    expect(store.unsentNoteIds, hasLength(1));
    server.savesFail = false;
    await store.sendUnsent();
    expect(await kept(), ['one', 'two']);
  });

  test('locking waits for the text that was typed during a save', () async {
    final store = await open();
    final note = await store.saveNote(draft('one'));
    final gate = Completer<void>();
    server.delay = gate.future;
    final typing = store
        .saveNote(edit(note, 'two'), expectedRevision: 0)
        .then(
          (saved) => store.saveNote(
            edit(saved, 'three'),
            expectedRevision: saved.revision,
          ),
        );
    final closed = store.close();
    gate.complete();
    await closed;
    await typing;
    expect(await kept(), ['three']);
  });

  test('a storage with broken text in it does no harm', () async {
    disk.texts['grimoire.outbox.${vault.keys.vaultId}.x.y'] = '{"sent":1}';
    final store = await open(storage: disk);
    expect(await store.listNotes(), isEmpty);
    expect(store.unreadableCount, 1);
    expect(disk.texts, hasLength(1));
  });

  test('a change from a newer version of the app stays, and is '
      'counted', () async {
    final other = await VaultKey.create('another-passphrase');
    final id = vault.keys.vaultId;
    Outbox(disk, id)[newBlobId()] = (
      sent: await other.key.sealNote(draft('?'), revision: 0),
      next: null,
      onlyCloses: false,
    );
    final store = await open(storage: disk);
    await store.listNotes();
    await store.refresh();
    expect(store.unreadableCount, 1);
    expect(disk.texts, hasLength(1));
  });
}
