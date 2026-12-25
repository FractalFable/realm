import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_songs/tavern_songs.dart';

final _offline = ApiError(code: .networkError, message: 'Offline.');
final _gone = ApiError(code: .notFound, message: 'Gone.');
final _table = TableCode.random();

MySongDto _song(String title, SongRequestStatus status, {String? artist}) =>
    MySongDto(
      song: SongDto(title: title, artist: artist),
      status: status,
    );

void main() {
  late FakeSongRepository repository;
  SongsCubit open({String? tableCode, bool needsVenueCode = false}) {
    final cubit = SongsCubit(
      repository,
      tableCode: tableCode ?? _table.value,
      needsVenueCode: needsVenueCode,
    );
    addTearDown(() => unawaited(cubit.close()));
    return cubit;
  }

  setUp(() => repository = FakeSongRepository());

  test('asks for a song as it is stored', () async {
    final cubit = open();
    await cubit.refresh();
    expect(cubit.state, SongsReady());
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        SongsReady(isSending: true),
        SongsReady(songs: [_song('First', .waiting, artist: 'Ana')]),
      ]),
    );
    expect(await cubit.ask(title: ' First ', artist: 'Ana'), isTrue);
    await states;
    final sent = repository.sent.single;
    expect((sent.tableCode, sent.venueCode), (_table, null));
  });

  test('sends nothing that is not right yet', () async {
    final cubit = open(needsVenueCode: true);
    await cubit.refresh();
    cubit.venueCode = '7kq4';
    expect(await cubit.ask(title: ' ', artist: 'Ana'), isFalse);
    expect(await cubit.ask(title: 'A', artist: 'x' * 81), isFalse);
    cubit.venueCode = '7k';
    expect(await cubit.ask(title: 'A', artist: ''), isFalse);
    expect(repository.sent, isEmpty);
    cubit.venueCode = '7kq4';
    expect(await cubit.ask(title: 'A', artist: ' '), isTrue);
    expect(repository.sent.single.venueCode, VenueCode('7KQ4'));
  });

  test('sends one song at a time', () async {
    final cubit = open();
    await cubit.refresh();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final first = cubit.ask(title: 'A', artist: '');
    expect(await cubit.ask(title: 'A', artist: ''), isFalse);
    slow.complete();
    expect(await first, isTrue);
    expect(repository.sent, hasLength(1));
  });

  test('says why a song did not get there, until the next one', () async {
    final cubit = open();
    await cubit.refresh();
    repository.errors.add(_offline);
    expect(await cubit.ask(title: 'A', artist: ''), isFalse);
    expect(cubit.state, SongsReady(refusal: _offline));
    expect(await cubit.ask(title: 'A', artist: ''), isTrue);
    expect(cubit.state, SongsReady(songs: [_song('A', .waiting)]));
  });

  test(
    'shows a song that arrived, also if the next answer gets lost',
    () async {
      final cubit = open();
      await cubit.refresh();
      final slow = Completer<void>();
      expect(
        await (() {
          final asking = cubit.ask(title: 'A', artist: '');
          repository
            ..delay = slow.future
            ..errors.add(_offline);
          return asking;
        })(),
        isTrue, // Without waiting for the list.
      );
      expect(cubit.state, SongsReady(songs: [_song('A', .waiting)]));
      slow.complete();
      await pumpEventQueue();
      expect(cubit.state, SongsReady(songs: [_song('A', .waiting)]));
    },
  );

  test('shows a song once that waits already', () async {
    repository.songs.add(_song('A', .waiting));
    final cubit = open();
    await cubit.refresh();
    final asking = cubit.ask(title: 'a', artist: '');
    repository.errors.add(_offline); // For the list after it.
    expect(await asking, isTrue);
    await pumpEventQueue();
    expect(repository.fetches, 2);
    expect(cubit.state, SongsReady(songs: [_song('A', .waiting)]));
  });

  test('forgets an old refusal', () async {
    final cubit = open();
    await cubit.refresh();
    repository.errors.add(_offline);
    await cubit.ask(title: 'A', artist: '');
    cubit.forgetRefusal();
    expect(cubit.state, SongsReady());
  });

  test('learns from the server that it needs the code', () async {
    final cubit = open();
    await cubit.refresh();
    repository.errors.add(
      ApiError(
        code: .forbidden,
        message: 'No.',
        fieldErrors: const {'venueCode': 'missing'},
      ),
    );
    await cubit.ask(title: 'A', artist: '');
    expect(cubit.needsVenueCode, isTrue);
  });

  test('a code without a table asks for nothing', () async {
    final damaged = open(tableCode: '?');
    await damaged.refresh();
    expect(damaged.state, const SongsNoTable());
    expect(repository.fetches, 0);
    final old = open();
    repository.errors.add(_gone);
    await old.refresh();
    expect(old.state, const SongsNoTable());
    repository.errors.add(_offline);
    await old.refresh();
    expect(old.state, const SongsNoTable());
    expect(await old.ask(title: 'A', artist: ''), isFalse);
    expect(repository.sent, isEmpty);
  });

  test('a table that is gone when the song arrives stays gone', () async {
    final cubit = open();
    await cubit.refresh();
    repository.errors.add(_gone);
    expect(await cubit.ask(title: 'A', artist: ''), isFalse);
    expect(cubit.state, const SongsNoTable());
    expect(repository.fetches, 1);
  });

  test('an older list does not bring back a table that is gone', () async {
    repository.songs.add(_song('A', .waiting));
    final cubit = open();
    await cubit.refresh();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final refreshing = cubit.refresh();
    repository
      ..delay = null
      ..errors.add(_gone);
    expect(await cubit.ask(title: 'B', artist: ''), isFalse);
    slow.complete();
    await refreshing;
    expect(cubit.state, const SongsNoTable());
  });

  test('a table that goes while a song is on its way stays gone', () async {
    final cubit = open();
    await cubit.refresh();
    final slow = Completer<void>();
    repository
      ..delay = slow.future
      ..errors.add(_offline);
    final asking = cubit.ask(title: 'A', artist: '');
    repository
      ..delay = null
      ..errors.add(_gone);
    await cubit.refresh();
    expect(cubit.state, const SongsNoTable());
    slow.complete();
    expect(await asking, isFalse);
    expect(cubit.state, const SongsNoTable());
  });

  test('without the server, the guest can still try', () async {
    final cubit = open();
    repository.errors.add(_offline);
    await cubit.refresh();
    expect(cubit.state, SongsReady());
  });

  testWidgets('looks what became of a song while it waits', (tester) async {
    repository.songs.add(_song('A', .waiting));
    final cubit = open();
    await cubit.refresh();
    repository.songs[0] = _song('A', .played);
    await tester.pump(cubit.interval);
    expect(cubit.state, SongsReady(songs: [_song('A', .played)]));
    await tester.pump(cubit.interval * 3);
    expect(repository.fetches, 2);
  });
}
