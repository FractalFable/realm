import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_$name'));

void main() {
  final catalog = buildDefaultCorsairCatalog();
  late MemoryAppStorage storage;
  late TableCubit cubit;
  late ReplayRecord record;

  setUpAll(() async {
    final bots = TableCubit(catalog: catalog);
    await bots.watchBots(
      p1: BotPlayer(deck: buildStarterDeck(.red)),
      p2: BotPlayer(deck: buildStarterDeck(.blue)),
      p1Handle: 'Red',
      p2Handle: 'Blue',
      seed: 7,
    );
    for (var i = 0; i < 20; i++) {
      bots.stepReplay(1);
    }
    record = (bots.state as TableActive).replayRecord!;
    await bots.close();
  });

  setUp(() async {
    storage = MemoryAppStorage();
    cubit = TableCubit(catalog: catalog, flagStore: ReplayFlagStore(storage));
    addTearDown(cubit.close);
    await cubit.loadReplay(record: record, initialStep: 3);
  });

  TableActive table() => cubit.state as TableActive;

  Future<void> pumpTable(
    WidgetTester tester, {
    Size size = const Size(1920, 1080),
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    double text = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('a flag, back to the start, and play: it pauses there', (
    tester,
  ) async {
    await pumpTable(tester);
    final speed = tester.getRect(_key('replay_speed'));
    await tap(tester, 'replay_flag');
    expect(find.textContaining('The replay pauses at step 3.'), findsOneWidget);
    // Nothing beside it has moved.
    expect(tester.getRect(_key('replay_speed')), speed);
    expect(tester.widget<RealmSlider>(_key('replay_slider')).marks, [3]);
    await tap(tester, 'replay_start');
    await tester.tap(_key('replay_play_pause'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(cubit.replayStepInterval);
    }
    await tester.pumpAndSettle();
    expect(find.text('Step 3 / 20'), findsOneWidget);
    expect(table().replayPlaying, isFalse);
  });

  testWidgets('M sets a flag, and then changes it', (tester) async {
    await pumpTable(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pumpAndSettle();
    expect(table().replayFlags.all, const [ReplayFlag(step: 3)]);
    expect(_key('flag_dialog'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pumpAndSettle();
    await tap(tester, 'flag_wait');
    await tap(tester, 'flag_speed_0.5');
    await tester.enterText(_key('flag_note'), '  Why this one?  ');
    await tap(tester, 'flag_save');
    expect(table().replayFlags.all, const [
      ReplayFlag(step: 3, stop: .wait, speed: 0.5, note: 'Why this one?'),
    ]);
    expect(find.text('0.5x'), findsOneWidget);
    expect(_key('replay_flag_note'), findsOneWidget);
    // Also with only the cards.
    await tap(tester, 'watch_view');
    expect(find.text('Why this one?'), findsOneWidget);
    await tap(tester, 'watch_view_close');
    await tap(tester, 'replay_next');
    expect(_key('replay_flag_note'), findsNothing);
  });

  testWidgets('a change can be left, and a flag removed', (tester) async {
    cubit.setReplayFlag(const ReplayFlag(step: 3, note: 'Old'));
    await pumpTable(tester);
    await tap(tester, 'replay_flag');
    await tester.enterText(_key('flag_note'), 'New');
    await tap(tester, 'flag_cancel');
    expect(table().replayFlags.at(3)!.note, 'Old');
    await tap(tester, 'replay_flag');
    await tap(tester, 'flag_remove');
    expect(table().replayFlags.all, isEmpty);
  });

  testWidgets('says so when the device has no room', (tester) async {
    storage.isFull = true;
    await pumpTable(tester);
    await tap(tester, 'replay_flag');
    expect(find.textContaining('has no room'), findsOneWidget);
    expect(table().replayFlags.all, hasLength(1));
  });

  for (final (size, brightness, seed, text) in const [
    (Size(320, 568), Brightness.light, 0xFF6B2D5C, 1.3),
    (Size(844, 390), Brightness.dark, 0xFF0B6E4F, 2.0),
    (Size(1920, 1080), Brightness.dark, 0xFF6B2D5C, 1.0),
  ]) {
    testWidgets('the list of flags leads to each ($size)', (tester) async {
      final semantics = tester.ensureSemantics();
      cubit
        ..setReplayFlag(ReplayFlag(step: 3, note: 'Long note ' * 20))
        ..setReplayFlag(const ReplayFlag(step: 12, stop: .none, speed: 2));
      await pumpTable(
        tester,
        size: size,
        brightness: brightness,
        seed: seed,
        text: text,
      );
      Future<void> check() async {
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await tap(tester, 'replay_flag');
      await check();
      await tap(tester, 'flag_cancel');
      await tap(tester, 'replay_flags');
      expect(find.text('Play on · then 2x'), findsOneWidget);
      await check();
      await tap(tester, 'flags_12');
      expect(table().replayStep, 12);
      await tap(tester, 'replay_flags');
      await tap(tester, 'flags_remove_all');
      expect(table().replayFlags.all, isEmpty);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }
}
