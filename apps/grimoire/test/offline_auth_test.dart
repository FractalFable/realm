import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire/src/offline_auth.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:realm_auth_ui/realm_auth_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';

const _ana = SessionDto(
  accountId: 'a1',
  email: 'ana@example.com',
  role: AccountRole.admin,
  idleMinutes: 30,
  isElevated: true,
);

/// Deletes only once it may.
class _SlowStorage(final Future<void> _gate) implements OfflineStorage {
  @override
  Future<String?> read(String name) async => null;

  @override
  Future<Map<String, String>> readAll(String prefix) async => const {};

  @override
  Future<void> change({
    String? clear,
    Map<String, String> write = const {},
    List<String> remove = const [],
  }) async {
    await _gate;
  }
}

void main() {
  late FakeAuthRepository server;
  late MemoryStorage disk;
  late MemoryOfflineStorage database;
  late OfflineAuthRepository auth;
  setUp(() {
    server = FakeAuthRepository(session: _ana);
    disk = MemoryStorage();
    database = MemoryOfflineStorage()..texts['keys'] = 'somebody';
    auth = OfflineAuthRepository(server, disk, OfflineCopy(database));
  });

  void lose(String method) => server.errors[method] = [
    ApiError(code: .networkError, message: 'No connection.'),
  ];

  test('remembers who signed in, but not their address', () async {
    await auth.resume();
    expect('${disk.texts}', isNot(contains('ana@')));
    lose('resume');
    final session = (await auth.resume()).valueOrNull!;
    expect(session.accountId, 'a1');
    expect(session.isElevated, isFalse);
    final before = server.calls.length;
    expect((await auth.myProfile()).valueOrNull!.accountId, 'a1');
    expect(server.calls, hasLength(before));
  });

  test('without a connection, a stranger is not signed in', () async {
    lose('resume');
    expect((await auth.resume()).isErr, isTrue);
    expect(await auth.needsNoSignIn(), isFalse);
  });

  test('a session that has ended needs a sign-in, unless there is no '
      'connection', () async {
    await auth.resume();
    server.session = null;
    expect((await auth.resume()).valueOrNull, isNull);
    expect(await auth.needsNoSignIn(), isFalse);
    server.session = _ana;
    lose('currentSession');
    expect(await auth.needsNoSignIn(), isTrue);
    lose('resume');
    expect((await auth.resume()).valueOrNull!.accountId, 'a1');
  });

  test('signing out forgets the person and their notes, also if an answer from '
      'before comes late', () async {
    await auth.resume();
    database.texts['keys'] = 'Ana';
    disk.write('grimoire.setting.v1.ai', 'sealed');
    final late = Completer<void>();
    server.delay = late.future;
    final refresh = auth.currentSession();
    server.delay = null;
    lose('signOut');
    await auth.signOut();
    expect(database.texts, isNotEmpty); // Still signed in.
    await auth.signOut();
    server.session = _ana; // As it was when the server answered.
    late.complete();
    await refresh;
    expect(database.texts, isEmpty);
    expect(disk.texts, isEmpty);
  });

  test('nothing is kept that was set while signing out', () async {
    await auth.resume();
    final gate = Completer<void>();
    auth = OfflineAuthRepository(
      server,
      disk,
      OfflineCopy(_SlowStorage(gate.future)),
    );
    final leaving = auth.signOut();
    await pumpEventQueue();
    disk.write('grimoire.setting.v1.ai', 'sealed');
    gate.complete();
    await leaving;
    expect(disk.texts, isEmpty);
  });

  test('a late answer about the last person does not replace the next '
      'one', () async {
    await auth.resume();
    final late = Completer<void>();
    server.delay = late.future;
    final refresh = auth.currentSession();
    server
      ..delay = null
      ..session = _ana.copyWith(accountId: 'b2');
    await auth.signIn(
      const SignInRequest(email: 'bo@example.com', password: 'x'),
    );
    database.texts['keys'] = 'Bo';
    server.session = _ana; // As it was when the server answered.
    late.complete();
    await refresh;
    expect(database.texts, isNotEmpty);
    expect('${disk.texts}', contains('b2'));
  });

  test('the next person does not get the notes of the last one', () async {
    await auth.resume();
    database.texts['keys'] = 'Ana';
    disk.write('grimoire.setting.v1.ai', 'sealed');
    await auth.resume();
    expect(database.texts, isNotEmpty);
    expect(disk.names('grimoire.setting.'), isNotEmpty);
    server.session = _ana.copyWith(accountId: 'b2');
    await auth.signIn(
      const SignInRequest(email: 'bo@example.com', password: 'x'),
    );
    expect(database.texts, isEmpty);
    expect(disk.names('grimoire.setting.'), isEmpty);
  });
}
