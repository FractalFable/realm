import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../support.dart';

void main() {
  Finder key(String name) => find.byKey(ValueKey('corsair_moment_$name'));
  final match = playedMatch.record;
  final before = match.actions.take(30).toList();

  Future<(MomentCubit, FakeReviewer, List<String>)> pump(
    WidgetTester tester, {
    Size size = const Size(1920, 1080),
    double textScale = 1,
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
    bool isLast = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final reviewer = FakeReviewer();
    final calls = <String>[];
    final cubit = MomentCubit(
      moment: WeakSpots(
        [result('m')],
        {
          'm': findings([move(30)]),
        },
      ).moments.single,
      match: match,
      reviewer: reviewer.open(catalog),
      store: FindingsStore(MemoryAppStorage()),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: Align(
            alignment: .topCenter,
            child: BlocProvider.value(
              value: cubit,
              child: MomentBar(
                place: '3 of 12',
                words: catalog.words,
                onAgain: () => calls.add('again'),
                onNext: isLast ? null : () => calls.add('next'),
                onLeave: () => calls.add('leave'),
              ),
            ),
          ),
        ),
      ),
    );
    return (cubit, reviewer, calls);
  }

  /// The player does something, and the bot says what it thinks.
  Future<void> judge(
    WidgetTester tester,
    MomentCubit cubit,
    FakeReviewer reviewer,
    GameAction action,
    ReviewedMove verdict,
  ) async {
    unawaited(
      cubit.played([
        ...before,
        ReplayActionEntry(seq: 31, actor: .p1, action: action),
      ]),
    );
    await tester.pump();
    if (reviewer.answers.length == 1) {
      expect(find.text('The bot looks at your move'), findsOneWidget);
      reviewer.answers.last.complete([move(30)]);
      await tester.pump();
    }
    reviewer.answers.last.complete([verdict]);
    await tester.pumpAndSettle();
  }

  testWidgets('has words for giving up with little left to win', (
    tester,
  ) async {
    final (cubit, reviewer, _) = await pump(tester);
    await judge(
      tester,
      cubit,
      reviewer,
      const ConcedeAction(),
      move(30, loss: 0, kind: .giveUp),
    );
    expect(find.textContaining('Well found'), findsNothing);
    // They gave up in the match, too.
    expect(find.text('The same as in the match: 30% to win'), findsOneWidget);
    expect(find.textContaining('It was 30% in the match.'), findsOneWidget);
  });

  testWidgets('tells the idea of the bot only if asked', (tester) async {
    final (cubit, reviewer, calls) = await pump(tester);
    expect(find.text('Find a better move'), findsOneWidget);
    expect(find.textContaining('attack Example'), findsNothing);
    await tester.tap(key('again'));
    expect(calls, isEmpty, reason: 'there is nothing to take back');

    await judge(
      tester,
      cubit,
      reviewer,
      const EndMainPhaseAction(),
      move(30, loss: 0.3),
    );
    expect(find.text('Not better yet: 30% to win'), findsOneWidget);
    expect(find.textContaining('attack Example'), findsNothing);
    await tester.tap(key('idea'));
    await tester.pump();
    expect(key('idea_text'), findsOneWidget);
    await tester.tap(key('again'));
    await tester.tap(key('next'));
    await tester.tap(key('leave'));
    expect(calls, ['again', 'next', 'leave']);
  });

  testWidgets('praises a move that is as good', (tester) async {
    final (cubit, reviewer, calls) = await pump(tester, isLast: true);
    await judge(
      tester,
      cubit,
      reviewer,
      const EndMainPhaseAction(),
      move(30, loss: 0),
    );
    expect(find.text('Well found: 30% to win'), findsOneWidget);
    await tester.tap(find.text('To the List'));
    expect(calls, ['leave']);
  });

  testWidgets('says when it is the old move', (tester) async {
    final (cubit, reviewer, _) = await pump(tester);
    await judge(tester, cubit, reviewer, match.actions[30].action, move(30));
    expect(find.text('The same as in the match: 30% to win'), findsOneWidget);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(667, 375), 2.0),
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
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  }
}
