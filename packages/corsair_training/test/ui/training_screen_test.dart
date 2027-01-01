import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import '../support.dart';

void main() {
  Finder key(String name) => find.byKey(ValueKey('corsair_training_$name'));

  final several = {
    'a': findings([
      move(1),
      move(2, loss: 0.5, kind: .attack, betterKind: .attack),
    ]),
    'b': findings([move(3), move(4, kind: .endTurn)], solved: {4}),
    'c': findings([move(5)]),
  };
  final results = [
    result('a'),
    result('b'),
    result('c', opponent: 2, won: true),
  ];

  Future<void> pump(
    WidgetTester tester, {
    Map<String, MatchFindings>? known,
    List<PlayedResult>? played,
    Map<String, MatchRecord>? logs,
    FakeReviewer? reviewer,
    Size size = const Size(1920, 1080),
    double textScale = 1,
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
    void Function(List<Moment> moments, int index)? onOpen,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final store = FindingsStore(MemoryAppStorage())..save(known ?? several);
    final cubit = TrainingCubit(
      catalog: catalog,
      matches: FakeMatches(
        logs ?? {for (final id in (known ?? several).keys) id: playedMatch},
        played ?? results,
      ),
      store: store,
      openReviewer: (reviewer ?? FakeReviewer()).open,
    );
    addTearDown(cubit.close);
    unawaited(cubit.look());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: TrainingScreen(
              catalog: catalog,
              onOpen: onOpen ?? (_, _) {},
              onBack: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('shows what cost the most, and opens a moment', (tester) async {
    (List<String>, int)? opened;
    await pump(
      tester,
      onOpen: (moments, index) =>
          opened = ([for (final m in moments) m.name], index),
    );
    expect(find.textContaining('3 matches and 60 decisions'), findsOneWidget);
    expect(find.textContaining('can be luck'), findsOneWidget);
    expect(key('habit_played'), findsOneWidget);
    expect(find.textContaining('Too few matches'), findsNWidgets(2));
    expect(find.text('Can still be luck. More matches will tell.'), findsOne);
    // The player is to find it, and has only solved the last one.
    Finder botIn(String moment) => find.descendant(
      of: key('moment_$moment'),
      matching: find.text('Bot: attack Example with Deckhand (EX01-003)'),
    );
    expect(botIn('a_2'), findsNothing);

    await tester.tap(key('start'));
    expect(opened!.$1, ['a_2', 'a_1', 'b_3', 'c_5', 'b_4']);
    expect(opened!.$2, 0);

    await tester.tap(key('habit_endedTurn'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 1 solved'), findsOneWidget);
    expect(botIn('b_4'), findsOneWidget);
    await tester.tap(key('moment_b_4'));
    expect(opened!.$1, ['b_4']);
    await tester.tap(key('all_moments'));
    await tester.pumpAndSettle();
    await tester.tap(key('moment_c_5'));
    expect(opened!.$2, 3);
  });

  testWidgets('shows what is there while the bot still looks', (tester) async {
    final reviewer = FakeReviewer();
    await pump(
      tester,
      reviewer: reviewer,
      logs: {for (final id in 'abcd'.split('')) id: playedMatch},
      played: [...results, result('d')],
    );
    expect(find.textContaining('3 of 4 done'), findsOneWidget);
    expect(key('habit_played'), findsOneWidget);
    reviewer.answers.single.complete([move(1, loss: 0)]);
    await tester.pumpAndSettle();
    expect(key('working'), findsNothing);
    expect(find.textContaining('4 matches'), findsOneWidget);
  });

  testWidgets('says why there is nothing', (tester) async {
    await pump(tester, known: const {}, played: const []);
    expect(key('empty'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, known: {'a': findings(const [])}, played: [result('a')]);
    expect(key('nothing'), findsOneWidget);
    expect(key('even'), findsOneWidget);
    expect(key('start'), findsNothing);
    expect(find.textContaining('Against this'), findsNothing);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(667, 375), 2.0),
    (Size(1280, 800), 1.0),
    (Size(1920, 1080), 1.0),
  ]) {
    for (final (brightness, seed) in const [
      (Brightness.light, 0xFF1565C0),
      (Brightness.dark, 0xFFB71C1C),
    ]) {
      testWidgets('fits and is accessible: $size, ×$scale, $brightness', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pump(
          tester,
          size: size,
          textScale: scale,
          brightness: brightness,
          seed: seed,
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
        handle.dispose();
      });
    }
  }
}
