import 'dart:io';

import 'package:corsair_music/corsair_music.dart';
import 'package:corsair_music/src/open_music.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds the songs in the folder of the player', () async {
    final parent = Directory.systemTemp.createTempSync('corsair_music');
    addTearDown(() => parent.deleteSync(recursive: true));
    final folder = Directory('${parent.path}/songs');
    final files = FolderMusicFiles(folder);
    expect(await files.list(), isEmpty);
    expect(await files.open(const .own('One #1 100%.MP3')), isNull);

    await files.add();
    expect(folder.existsSync(), isTrue);
    for (final name in ['One #1 100%.MP3', 'two.flac', 'cover.jpg']) {
      File('${folder.path}/$name').writeAsBytesSync([1]);
    }
    expect(
      await files.list(),
      unorderedEquals(['One #1 100%.MP3', 'two.flac']),
    );
    expect(
      await files.open(const .own('One #1 100%.MP3')),
      '${folder.path}/One #1 100%.MP3',
    );
  });

  group('the player of the Windows and macOS apps', () {
    late List<String> calls;
    late List<MusicEvent> events;
    late String state;
    late DeviceMusicOutput output;

    void answer(Future<Object?> Function(MethodCall call)? handler) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(DeviceMusicOutput.channel, handler);

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      calls = [];
      events = [];
      state = 'playing';
      output = DeviceMusicOutput()..onEvent = events.add;
      answer((call) async {
        if (call.method == 'state') return state;
        calls.add(call.method);
        return null;
      });
    });
    tearDown(() => answer(null));

    for (final (says, event) in [
      ('ended', MusicEvent.ended),
      ('failed -1', MusicEvent.failed),
    ]) {
      testWidgets('says once that a song has $says', (tester) async {
        output.play('a.mp3', volume: 0.5);
        await tester.pump(const Duration(seconds: 1));
        expect(events, isEmpty);
        state = says;
        await tester.pump(const Duration(seconds: 5));
        expect(events, [event]);
      });
    }

    testWidgets('does not ask while it is paused', (tester) async {
      output
        ..play('a.mp3', volume: 0.5)
        ..pause();
      state = 'ended';
      await tester.pump(const Duration(seconds: 5));
      expect(events, isEmpty);
      output.resume();
      await tester.pump(const Duration(seconds: 1));
      expect(events, [MusicEvent.ended]);
      expect(calls, ['play', 'pause', 'resume', 'stop']);
    });

    testWidgets('an answer about the song before does not count', (
      tester,
    ) async {
      output.play('a.mp3', volume: 0.5);
      state = 'ended';
      output
        ..stop()
        ..play('b.mp3', volume: 0.5);
      state = 'playing';
      await tester.pump(const Duration(seconds: 1));
      expect(events, isEmpty);
      output.stop();
    });

    testWidgets('says that it cannot play', (tester) async {
      answer((_) => throw PlatformException(code: 'not_played'));
      output.play('a.mp3', volume: 0.5);
      await tester.pump();
      expect(events, [MusicEvent.failed]);
      answer((_) => throw MissingPluginException());
      output.play('a.mp3', volume: 0.5);
      await tester.pump();
      expect(events, [MusicEvent.failed, MusicEvent.failed]);
    });
  });
}
