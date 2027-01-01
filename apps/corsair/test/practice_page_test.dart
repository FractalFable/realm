import 'dart:async';

import 'package:corsair/src/practice_page.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

class _NoMatches implements PlayedMatches {
  @override
  List<PlayedResult> results() => const [];
  @override
  List<String> get ids => const [];
  @override
  MatchRecord? load(String id) => null;
}

void main() {
  testWidgets('goes on without a match that is gone', (tester) async {
    final table = TableCubit(catalog: buildDefaultCorsairCatalog());
    addTearDown(table.close);
    Moment moment(int step) => Moment(
      match: const PlayedResult(
        id: 'gone',
        mode: PlayedResult.soloMode,
        startedAt: 1,
        deckName: 'Example',
        leaderId: 'EX01-001',
        opponentLeaderId: 'EX01-001',
        wentFirst: true,
        won: false,
      ),
      move: ReviewedMove(
        step: step,
        turn: 1,
        played: 'end the phase',
        kind: .endTurn,
        chance: 0.2,
        better: 'play a card',
        betterKind: .play,
        betterChance: 0.5,
      ),
      isSolved: false,
    );
    Practice? opened;
    var hasLeft = false;
    await tester.pumpWidget(
      RealmApp(
        title: 'Example',
        branding: AppBranding(name: 'Example', primaryColorArgb: 0xFF1565C0),
        home: BlocProvider.value(
          value: table,
          child: PracticePage(
            practice: (moments: [moment(1), moment(2)], index: 0),
            matches: _NoMatches(),
            store: FindingsStore(MemoryAppStorage()),
            openReviewer: (_) => throw StateError('Nobody has to judge.'),
            onOpen: (next) => opened = next,
            onLeave: () => hasLeft = true,
            tableBuilder: (_, _) => throw StateError('There is no table.'),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('corsair_moment_gone')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('corsair_moment_gone_next')));
    expect(opened?.index, 1);
    await tester.tap(find.byKey(const ValueKey('corsair_moment_gone_leave')));
    expect(hasLeft, isTrue);
  });

  testWidgets('judges only what is played from the moment', (tester) async {
    final catalog = buildDefaultCorsairCatalog();
    final storage = MemoryAppStorage();
    final table = TableCubit(
      catalog: catalog,
      localMatches: LocalMatchStore(storage),
      matchLogs: MatchLogStore(storage),
    );
    final asked = <List<ReplayActionEntry>>[];
    await tester.runAsync(() async {
      await table.startGoldfish(playerDeck: buildStarterDeck(.red), seed: 5);
      for (var i = 0; i < 12; i++) {
        await table.submitAction(_next(catalog, table.localReplayRecord!));
      }
      await table.concede();
      final match = table.matchLog()!;
      final steps = [
        for (final (i, entry) in match.record.actions.indexed)
          if (entry.actor == .p1) i,
      ];
      final (earlier, step) = (steps[4], steps[6]);
      const result = PlayedResult(
        id: 'm',
        mode: PlayedResult.soloMode,
        startedAt: 1,
        deckName: 'Example',
        leaderId: 'EX01-001',
        opponentLeaderId: 'EX01-001',
        wentFirst: true,
        won: false,
      );
      await tester.pumpWidget(
        RealmApp(
          title: 'Example',
          branding: AppBranding(name: 'Example', primaryColorArgb: 0xFF1565C0),
          home: BlocProvider.value(
            value: table,
            child: PracticePage(
              practice: (
                moments: [
                  Moment(
                    match: result,
                    move: ReviewedMove(
                      step: step,
                      turn: 1,
                      played: 'end the phase',
                      kind: .endTurn,
                      chance: 0.2,
                      better: 'play a card',
                      betterKind: .play,
                      betterChance: 0.5,
                    ),
                    isSolved: false,
                  ),
                ],
                index: 0,
              ),
              matches: _OneMatch(match),
              store: FindingsStore(storage),
              openReviewer: (_) => (
                review: (record, seat, {steps}) {
                  asked.add(record.actions);
                  return Completer<List<ReviewedMove>>().future;
                },
                close: () {},
              ),
              onOpen: (_) {},
              onLeave: () {},
              tableBuilder: (_, _) => const SizedBox(),
            ),
          ),
        ),
      );
      Future<void> tryFrom(int step) async {
        await table.tryPlayedMatch(match, step);
        await table.submitAction(_next(catalog, table.localReplayRecord!));
        await Future<void>.delayed(Duration.zero);
      }

      await tryFrom(earlier);
      await table.submitAction(_next(catalog, table.localReplayRecord!));
      await table.submitAction(_next(catalog, table.localReplayRecord!));
      await Future<void>.delayed(Duration.zero);
      expect(table.localReplayRecord!.actions.length, greaterThan(step));
      expect(asked, isEmpty);

      await tryFrom(step);
      expect(asked, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      await table.close();
    });
  });
}

GameAction _next(CardCatalog catalog, ReplayRecord record) => SoloBot(catalog)
    .chooseAction(
      replayToStep(catalog, record, record.actions.length).valueOrNull!,
      .p1,
    );

class const _OneMatch(final MatchRecord match) implements PlayedMatches {
  @override
  List<PlayedResult> results() => const [];
  @override
  List<String> get ids => const ['m'];
  @override
  MatchRecord? load(String id) => match;
}
