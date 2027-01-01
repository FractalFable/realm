import 'dart:async';

import 'package:corsair_music/corsair_music.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import 'fakes.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_music_$name'));

void main() {
  setUpAll(loadRealmFonts);

  late FakeMusicFiles files;
  late FakeMusicOutput output;
  late MusicPlayer player;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double textScale = 1,
    Brightness brightness = .light,
    int color = 0xFF1565C0,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    player = MusicPlayer(
      MemoryAppStorage(),
      files: files,
      output: output,
      bundled: const [
        MusicTrack(file: 'a.mp3', title: 'Calm', artist: 'Ana'),
        MusicTrack(file: 'b.mp3', title: 'Waves', artist: 'Bor'),
      ],
    );
    addTearDown(player.dispose);
    await player.start();
    await tester.pumpWidget(
      RealmApp(
        title: 'Example',
        branding: AppBranding(name: 'Example', primaryColorArgb: color),
        brightness: brightness,
        finish: .ink,
        home: MusicScope(
          player: player,
          child: Builder(
            builder: (context) => RealmButton(
              onPressed: () => unawaited(
                showMusicDialog(context, MusicScope.maybeOf(context)!),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  String current(WidgetTester tester) =>
      tester.widget<Text>(_key('current')).data!;

  setUp(() {
    files = FakeMusicFiles();
    output = FakeMusicOutput();
  });

  testWidgets('has all controls', (tester) async {
    await open(tester);
    expect(current(tester), 'Calm');
    await tap(tester, 'next');
    expect(current(tester), 'Waves');
    await tap(tester, 'previous');
    expect(current(tester), 'Calm');
    await tap(tester, 'toggle');
    expect(output.calls.last, 'pause');
    await tap(tester, 'song_b.mp3');
    expect(current(tester), 'Waves');
    expect(player.isPlaying, isTrue);
    await tester.tapAt(
      tester.getTopRight(_key('volume')) + const Offset(-2, 20),
    );
    await tester.pumpAndSettle();
    expect(output.calls.last, 'volume 1.00');
    expect(_key('only_own'), findsNothing);
    await tap(tester, 'close');
    expect(player.isPlaying, isTrue);
  });

  testWidgets('adds and removes own songs', (tester) async {
    await open(tester);
    files.picked = (added: ['My Song.mp3'], refused: 2);
    await tap(tester, 'add');
    expect(current(tester), 'My Song');
    expect(find.textContaining('no room for 2'), findsOneWidget);
    await tap(tester, 'only_own');
    expect(_key('song_a.mp3'), findsNothing);
    await tap(tester, 'remove_My Song.mp3');
    expect(current(tester), 'Calm');
    expect(_key('only_own'), findsNothing);
  });

  testWidgets('finds what came into the folder meanwhile', (tester) async {
    files.folder = r'C:\Songs';
    await open(tester);
    expect(find.textContaining(r'C:\Songs'), findsOneWidget);
    files.own = ['New.mp3'];
    <AppLifecycleState>[
      .inactive,
      .resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pumpAndSettle();
    expect(find.text('New'), findsOneWidget);
    // Nobody loses a file here.
    expect(_key('remove_New.mp3'), findsNothing);
  });

  testWidgets('says that a song cannot be played', (tester) async {
    files.missing.addAll(['a.mp3', 'b.mp3']);
    await open(tester);
    expect(find.text('Cannot be played on this device'), findsNWidgets(2));
    expect(current(tester), 'None of the songs can be played');
  });

  for (final (size, scale, brightness, color) in [
    (const Size(1280, 800), 1.0, Brightness.light, 0xFF1565C0),
    (const Size(320, 568), 1.0, Brightness.dark, 0xFFF9A825),
    (const Size(640, 320), 2.0, Brightness.light, 0xFFF9A825),
    (const Size(390, 844), 2.0, Brightness.dark, 0xFF1565C0),
  ]) {
    testWidgets('fits $size at $scale in $brightness', (tester) async {
      final semantics = tester.ensureSemantics();
      files.own = ['A song with a very long name, played live in 2026.mp3'];
      await open(
        tester,
        size: size,
        textScale: scale,
        brightness: brightness,
        color: color,
      );
      expect(tester.takeException(), isNull);
      for (final guideline in [
        textContrastGuideline,
        androidTapTargetGuideline,
        iOSTapTargetGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(guideline));
      }
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      semantics.dispose();
    });
  }
}
