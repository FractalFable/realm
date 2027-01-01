import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

import '../support.dart';

void main() {
  test('says what a move is an example of', () {
    for (final (kind, betterKind, winMissed, habit)
        in <(MoveKind, MoveKind, double?, Habit)>[
          (.attack, .attack, null, .attackedOther),
          (.attack, .play, null, .attackedEarly),
          (.attack, .attack, 0.9, .missedWin),
          (.endTurn, .attack, null, .endedTurn),
          (.letThrough, .counter, null, .letThrough),
          (.counter, .letThrough, null, .defended),
          (.block, .counter, null, .defended),
          (.giveUp, .play, null, .gaveUp),
          (.hand, .hand, null, .hand),
        ]) {
      expect(
        Habit.of(
          move(1, kind: kind, betterKind: betterKind, winMissed: winMissed),
        ),
        habit,
      );
    }
    // None without a text, and no two alike.
    expect(
      {for (final habit in Habit.values) habit.title(catalog.words)}.length,
      Habit.values.length,
    );
  });

  test('adds up what moves cost, the most expensive first', () {
    final spots = WeakSpots(
      [result('a'), result('b', won: true), result('c'), result('old')],
      {
        'a': findings([move(1), move(5, loss: 0.5, kind: .endTurn)]),
        'b': findings([move(2, loss: 0.1)], solved: {2}),
        'c': findings([move(3, loss: 0.1)]),
      },
    );
    expect(
      [for (final cost in spots.habits) (cost.habit, cost.count, cost.matches)],
      [(Habit.endedTurn, 1, 1), (Habit.played, 3, 3)],
    );
    expect(spots.habits.last.wins, closeTo(0.4, 1e-9));
    expect([for (final cost in spots.habits) cost.isHabit], [false, true]);
    expect(
      [for (final moment in spots.moments) (moment.name, moment.isSolved)],
      [('a_5', false), ('a_1', false), ('b_2', true), ('c_3', false)],
    );
  });

  test('never counts more than one win for a match', () {
    final spots = WeakSpots(
      [result('a'), result('b')],
      {
        // The chance came back twice, because the bot made mistakes, too.
        'a': findings([
          for (final step in [1, 2, 3]) move(step, loss: 0.5),
          move(4, loss: 0.5, kind: .endTurn),
        ]),
        'b': findings([move(1, loss: 0.5)]),
      },
    );
    expect(
      {for (final cost in spots.habits) cost.habit: cost.wins},
      {Habit.played: closeTo(1.25, 1e-9), Habit.endedTurn: closeTo(0.25, 1e-9)},
    );
  });

  test('finds the matchups that go worse than the others', () {
    WeakSpots spots(int wins, int losses) => WeakSpots([
      for (var i = 0; i < wins; i++) result('w$i', won: true, opponent: 2),
      for (var i = 0; i < losses; i++) result('l$i'),
    ], const {});
    final few = spots(2, 2).matchups.single;
    expect(few.leaderId, normalizeBaseCardId(leaders[1]));
    expect(few.extraLosses, closeTo(1, 1e-9));
    // 1 of the 6 ways to lose 2 of 4 matches.
    expect(few.luck, closeTo(1 / 6, 1e-9));
    expect(few.isClear, isFalse);
    expect(spots(8, 8).matchups.single.isClear, isTrue);
    // Nothing to compare it with.
    expect(spots(0, 9).matchups, isEmpty);
    expect(WeakSpots(const [], const {}).matchups, isEmpty);
  });

  test('works out luck exactly', () {
    WinCount won(int wins, int matches) => .new(wins: wins, matches: matches);
    // (C(5,0)·C(5,3) + C(5,1)·C(5,2)) / C(10,3)
    expect(chanceOfSoFew(won(1, 3), won(5, 10)), closeTo(60 / 120, 1e-9));
    expect(chanceOfSoFew(won(3, 3), won(5, 10)), closeTo(1, 1e-9));
    expect(chanceOfSoFew(won(4, 1000), won(500, 1000)), 0);
    expect(chanceOfSoFew(won(500, 1000), won(500, 1000)), closeTo(1, 1e-6));
  });

  group('the store', () {
    final storage = MemoryAppStorage();
    final store = FindingsStore(storage);
    setUp(storage.texts.clear);

    test('keeps findings, and what was solved since', () {
      store.save({
        'a': findings([move(1), move(4, winMissed: 0.8)]),
      });
      final moment = WeakSpots([result('a')], store.load()).moments.first;
      store
        ..solve(moment)
        ..solve(moment);
      final kept = store.load()['a']!;
      expect(kept.moves, [move(1), move(4, winMissed: 0.8)]);
      expect(kept.solved, {moment.move.step});
      // The match is gone.
      store
        ..save(const {})
        ..solve(moment);
      expect(store.load(), isEmpty);
    });

    test('begins again with what it cannot read', () {
      for (final text in ['', '[]', '{"a": {}}', '{"a": 1}']) {
        storage.write('match_findings', text);
        expect(store.load(), isEmpty, reason: text);
      }
    });

    test('keeps the others if it cannot read one', () {
      store.save({
        'a': findings([move(1)], solved: {1}),
        'b': findings([move(2)]),
      });
      final text = storage.read('match_findings')!;
      final all = (jsonDecode(text) as Map).cast<String, Object?>();
      storage.write('match_findings', jsonEncode({...all, 'b': 'damaged'}));
      expect(store.load().keys, ['a']);
      expect(store.load()['a']!.solved, {1});
    });

    test('looks again at what an older review found', () {
      store.save({
        'a': findings([move(1)]),
      });
      final text = storage.read('match_findings')!;
      expect(text, contains('"review":2'));
      for (final older in ['"review":1', '"before":0']) {
        storage.write('match_findings', text.replaceFirst('"review":2', older));
        expect(store.load(), isEmpty, reason: older);
      }
    });

    test('forgets all', () {
      store
        ..save({'a': findings(const [])})
        ..forgetAll();
      expect(storage.texts, isEmpty);
    });
  });
}
