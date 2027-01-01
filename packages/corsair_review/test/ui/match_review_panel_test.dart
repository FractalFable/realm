import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_review/corsair_review.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../support.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  final record = playedMatch();

  Future<List<int>> pumpPanel(
    WidgetTester tester, {
    required List<ReviewedMove> moves,
    int step = 0,
    bool isCompact = false,
    Error? error,
    VoidCallback? onPlayFromHere,
    VoidCallback? onPlayBothSides,
    bool isGoldfish = false,
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
    bool isYou = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final seeks = <int>[];
    await tester.pumpWidget(
      RealmApp(
        title: 'Example',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        brightness: brightness,
        home: BlocProvider(
          create: (_) => MatchReviewCubit(
            open: (_, _, _) async* {
              for (final move in moves) {
                yield ReviewNews(total: moves.length, move: move);
              }
              if (error != null) throw error;
            },
          ),
          child: Align(
            alignment: .topLeft,
            child: SizedBox(
              width: 320,
              child: MatchReviewPanel(
                catalog: catalog,
                record: record,
                seat: .p1,
                name: 'Ann',
                isYou: isYou,
                step: step,
                onSeek: seeks.add,
                onPlayFromHere: onPlayFromHere,
                onPlayBothSides: onPlayBothSides,
                isGoldfish: isGoldfish,
                isCompact: isCompact,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return seeks;
  }

  final moves = [
    decision(5),
    decision(10, loss: 0.2),
    decision(20, loss: 0.5, winMissed: 0.9),
    decision(30),
  ];

  for (final (brightness, color) in const [
    (Brightness.light, 0xFF6B2D5C),
    (Brightness.dark, 0xFF0B6E4F),
  ]) {
    testWidgets('lists the moments and goes to them ($brightness)', (
      tester,
    ) async {
      final seeks = await pumpPanel(
        tester,
        moves: moves,
        step: 10,
        brightness: brightness,
        color: color,
      );
      expect(find.text('Match review: Ann'), findsOneWidget);
      expect(find.text('Turn 3'), findsOneWidget);
      expect(find.text('Turn 5 · missed win'), findsOneWidget);
      // Both moves of a moment, each with its own chance.
      final tile = _key('corsair_review_moment_20');
      for (final (text, chance) in [
        ('Ann: End the phase', '40%'),
        ('Bot: Play Deckhand (EX01-003)', '90%'),
      ]) {
        final line = find.ancestor(
          of: find.descendant(of: tile, matching: find.text(text)),
          matching: find.byType(Row),
        );
        expect(
          find.descendant(of: line.first, matching: find.text(chance)),
          findsOneWidget,
        );
      }
      expect(
        find.text('In 2 of 4 decisions the bot found nothing clearly better.'),
        findsOneWidget,
      );
      // What the table shows.
      expect(
        find.descendant(
          of: _key('corsair_review_verdict'),
          matching: find.textContaining('Deckhand (EX01-003)'),
        ),
        findsOneWidget,
      );

      await tester.tap(_key('corsair_review_moment_20'));
      await tester.tap(_key('corsair_review_next'));
      await tester.tap(_key('corsair_review_previous'), warnIfMissed: false);
      expect(seeks, [20, 20]);
      expect(tester.takeException(), isNull);
    });
  }

  for (final isCompact in const [false, true]) {
    testWidgets('lets the player go on from here ($isCompact)', (tester) async {
      var (taps, both) = (0, 0);
      await pumpPanel(
        tester,
        moves: moves,
        step: 10,
        isCompact: isCompact,
        onPlayFromHere: () => taps++,
        onPlayBothSides: () => both++,
      );
      expect(find.text('Vs Bot'), findsOneWidget);
      await tester.tap(_key('corsair_review_play_from_here'));
      expect((taps, both), (1, 0));
      await tester.tap(_key('corsair_review_play_both_sides'));
      expect((taps, both), (1, 1));

      await pumpPanel(tester, moves: moves, step: 30, isCompact: isCompact);
      await tester.tap(
        _key('corsair_review_play_from_here'),
        warnIfMissed: false,
      );
      await tester.tap(
        _key('corsair_review_play_both_sides'),
        warnIfMissed: false,
      );
      expect((taps, both), (1, 1));

      await pumpPanel(
        tester,
        moves: moves,
        isCompact: isCompact,
        isGoldfish: true,
      );
      expect(find.text('Vs Goldfish'), findsOneWidget);
    });
  }

  testWidgets('says you to the player whose moves these are', (tester) async {
    await pumpPanel(tester, moves: moves, step: 10, isYou: true);
    expect(find.text('You: End the phase'), findsNWidgets(3));
    expect(find.textContaining('Ann: '), findsNothing);
  });

  testWidgets('a tap on the chart goes to the decision there', (tester) async {
    final seeks = await pumpPanel(tester, moves: moves);
    final chart = tester.getRect(_key('corsair_review_chart'));
    await tester.tapAt(Offset(chart.right - 2, chart.center.dy));
    await tester.tapAt(Offset(chart.left + 2, chart.center.dy));
    expect(seeks, [30, 5]);
  });

  testWidgets('says so when there is nothing better', (tester) async {
    await pumpPanel(tester, moves: [decision(5), decision(9)], step: 5);
    expect(
      find.textContaining('nothing clearly better in 2 decisions'),
      findsOneWidget,
    );
    expect(find.text('What cost the most'), findsNothing);
  });

  for (final isCompact in const [false, true]) {
    testWidgets('has no empty chart without decisions ($isCompact)', (
      tester,
    ) async {
      await pumpPanel(tester, moves: [], isCompact: isCompact);
      expect(find.textContaining('nothing to decide'), findsOneWidget);
      expect(find.textContaining('nothing clearly better'), findsNothing);
      expect(_key('corsair_review_chart'), findsNothing);
    });
  }

  for (final isCompact in const [false, true]) {
    testWidgets('does not look on after an early failure ($isCompact)', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        moves: [],
        error: StateError('broken'),
        isCompact: isCompact,
      );
      expect(_key('corsair_review_failed'), findsOneWidget);
      expect(find.text('Looking for better moves'), findsNothing);
      expect(_key('corsair_review_chart'), findsNothing);
    });
  }

  testWidgets('counts one decision as one', (tester) async {
    await pumpPanel(tester, moves: [decision(5)]);
    expect(find.textContaining('better in 1 decision.'), findsOneWidget);
  });

  testWidgets('says when the review failed', (tester) async {
    await pumpPanel(tester, moves: moves, error: StateError('broken'));
    expect(_key('corsair_review_failed'), findsOneWidget);
    expect(_key('corsair_review_moment_10'), findsOneWidget);
    await tester.tap(_key('corsair_review_again'));
    await tester.pumpAndSettle();
    expect(_key('corsair_review_moment_10'), findsOneWidget);
  });

  testWidgets('has a short form for phones', (tester) async {
    final seeks = await pumpPanel(tester, moves: moves, isCompact: true);
    expect(find.text('2 moments to look at'), findsOneWidget);
    expect(_key('corsair_review_chart'), findsNothing);
    await tester.tap(_key('corsair_review_next'));
    expect(seeks, [10]);
  });
}
