import 'dart:async';

import 'package:corsair_music/corsair_music.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

import 'fakes.dart';

const _a = MusicTrack(file: 'a.mp3', title: 'Calm', artist: 'Ana');
const _b = MusicTrack(file: 'b.mp3', title: 'Waves', artist: 'Bor');

void main() {
  late MemoryAppStorage storage;
  late FakeMusicFiles files;
  late FakeMusicOutput output;

  setUp(() {
    storage = MemoryAppStorage();
    files = FakeMusicFiles();
    output = FakeMusicOutput();
  });

  MusicPlayer open({List<MusicTrack> bundled = const [_a, _b]}) {
    final player = MusicPlayer(
      storage,
      files: files,
      output: output = FakeMusicOutput(),
      bundled: bundled,
    );
    addTearDown(player.dispose);
    return player;
  }

  Future<MusicPlayer> start({List<MusicTrack> bundled = const [_a, _b]}) async {
    final player = open(bundled: bundled);
    await player.start();
    await pumpEventQueue();
    return player;
  }

  List<String> plays() => [
    for (final call in output.calls)
      if (call.startsWith('play ')) call.split(' ')[1],
  ];

  test('plays one song after the other, and then from the start', () async {
    final player = await start();
    expect(output.calls, ['play a.mp3 0.16']);
    for (final file in ['b.mp3', 'a.mp3']) {
      output.onEvent!(.ended);
      await pumpEventQueue();
      expect(plays().last, file);
      expect(player.current?.file, file);
      expect(files.opened, [file]);
    }
  });

  test('one song alone repeats', () async {
    await start(bundled: [_a]);
    output.onEvent!(.ended);
    await pumpEventQueue();
    expect(plays(), ['a.mp3', 'a.mp3']);
  });

  test('pauses, goes on, and remembers it', () async {
    final player = await start();
    player.toggle();
    expect(player.isPlaying, isFalse);
    expect(output.calls.last, 'pause');
    player.toggle();
    expect(output.calls.last, 'resume');

    player
      ..next()
      ..toggle()
      ..volume = 10;
    await pumpEventQueue();
    final again = await start();
    expect(again.isPlaying, isFalse);
    expect(again.current, _b);
    expect(again.volume, 10);
    expect(output.calls, isEmpty);
    again.toggle();
    await pumpEventQueue();
    expect(output.calls, ['play b.mp3 1.00']);
  });

  test('a paused player stays paused at the next song, not at a chosen '
      'one', () async {
    final player = await start();
    player
      ..toggle()
      ..previous();
    await pumpEventQueue();
    expect(player.current, _b);
    expect(plays(), ['a.mp3']);
    player.choose(_a);
    await pumpEventQueue();
    expect(player.isPlaying, isTrue);
    expect(plays(), ['a.mp3', 'a.mp3']);
  });

  test('a song that comes late is not heard any more', () async {
    final slow = Completer<void>();
    files.delay = slow.future;
    final player = await start();
    player.choose(_b);
    slow.complete();
    await pumpEventQueue();
    expect(plays(), ['b.mp3']);
    expect(files.opened, ['b.mp3']);

    final other = Completer<void>();
    files.delay = other.future;
    player
      ..next()
      ..toggle();
    other.complete();
    await pumpEventQueue();
    expect(plays(), ['b.mp3']);
    expect(files.opened, isEmpty);
  });

  test('skips what cannot be played, and stops if nothing can', () async {
    files.missing.add('a.mp3');
    final player = await start();
    expect(plays(), ['b.mp3']);
    expect(player.isBroken(_a), isTrue);

    output.onEvent!(.failed);
    await pumpEventQueue();
    expect(player.isStuck, isTrue);
    expect(player.isPlaying, isFalse);
    expect(plays(), ['b.mp3']);

    // The connection is back, for example.
    files.missing.clear();
    player.toggle();
    await pumpEventQueue();
    expect(player.isPlaying, isTrue);
    expect(plays().length, 2);
    // The next start tries again, too.
    expect(storage.read('music.off'), isNull);
  });

  test('follows the keys of the keyboard for music', () async {
    final player = await start();
    output.onEvent!(.paused);
    expect(player.isPlaying, isFalse);
    output.onEvent!(.resumed);
    expect(player.isPlaying, isTrue);
    expect(output.calls, hasLength(1));
  });

  test('plays own songs, also only those', () async {
    final player = await start();
    files.picked = (added: ['My Song.mp3', 'an other.m4a'], refused: 1);
    expect((await player.add()).refused, 1);
    await pumpEventQueue();
    expect(player.current?.label, 'an other');
    expect(player.queue.map((song) => song.label), [
      'Calm',
      'Waves',
      'an other',
      'My Song',
    ]);

    // What plays goes on.
    player.onlyOwn = true;
    expect(plays(), ['a.mp3', 'own/an']);
    player
      ..next()
      ..next();
    await pumpEventQueue();
    expect(player.current?.label, 'an other');

    // It is remembered, with the song.
    final again = await start();
    expect(again.onlyOwn, isTrue);
    expect(again.current?.label, 'an other');

    await again.remove(again.current!);
    await pumpEventQueue();
    expect(again.current?.label, 'My Song');
    await again.remove(again.current!);
    await pumpEventQueue();
    expect(again.onlyOwn, isFalse);
    expect(plays().last, 'a.mp3');
  });

  test('starts with the first song that comes into an empty folder', () async {
    final player = await start(bundled: []);
    files.own = ['m.mp3'];
    await player.refresh();
    await pumpEventQueue();
    expect(output.calls, ['play own/m.mp3 0.16']);

    // One that comes before it in the list does not cut it off.
    files.own = ['a.mp3', 'm.mp3'];
    await player.refresh();
    await pumpEventQueue();
    expect(output.calls, hasLength(1));
    expect(player.current?.file, 'm.mp3');
  });

  test('goes on once there is a song that can be played', () async {
    files
      ..own = ['bad.mp3']
      ..missing.add('bad.mp3');
    final player = await start(bundled: []);
    expect(player.isStuck, isTrue);
    files.own = ['bad.mp3', 'good.mp3'];
    await player.refresh();
    await pumpEventQueue();
    expect(plays(), ['own/good.mp3']);
    expect(player.isPlaying, isTrue);
  });

  test(
    'goes back to the songs of the app if no own one can be played',
    () async {
      files
        ..own = ['bad.mp3']
        ..missing.add('bad.mp3');
      storage.write('music.onlyOwn', 'true');
      final player = await start();
      expect(player.isStuck, isTrue);
      player.onlyOwn = false;
      await pumpEventQueue();
      expect(plays(), ['a.mp3']);
    },
  );

  test('a paused player stays silent when songs come', () async {
    storage.write('music.off', 'true');
    final player = await start(bundled: []);
    files.own = ['m.mp3'];
    await player.refresh();
    await pumpEventQueue();
    expect(output.calls, isEmpty);
  });

  test('without any song, nothing happens', () async {
    final player = await start(bundled: []);
    player
      ..next()
      ..previous()
      ..toggle();
    await pumpEventQueue();
    expect(player.isPlaying, isFalse);
    expect(output.calls, isEmpty);
  });

  test('is silent once it is closed', () async {
    final slow = Completer<void>();
    files.delay = slow.future;
    final player = MusicPlayer(
      storage,
      files: files,
      output: output,
      bundled: const [_a],
    );
    await player.start();
    player.dispose();
    slow.complete();
    await pumpEventQueue();
    expect(plays(), isEmpty);
    expect(files.opened, isEmpty);
  });
}
