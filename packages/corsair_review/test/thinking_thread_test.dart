import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_review/src/thread/think.dart';
import 'package:corsair_review/src/thread/thinking_thread.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_web_worker/background.dart';

import 'support.dart';

void main() {
  final record = playedMatch(actions: 12);
  final state = replayToStep(catalog, record, 12).valueOrNull!;
  final seat = state.waitsFor!;
  final expected = MatchCoach(catalog).adviseIn(record, seat)!.toJson();
  final broken = ReplayRecord(
    matchId: 'm',
    packVersion: '1',
    seed: 5,
    p1Deck: record.p1Deck,
    p2Deck: record.p2Deck,
    actions: const [
      ReplayActionEntry(
        seq: 1,
        actor: .p1,
        action: PlayCardAction(handInstanceId: 'nothing'),
      ),
    ],
  );

  BackgroundThread thread(OpenWire open, {Duration? patience}) =>
      BackgroundThread(open, start: const ['cards'], patience: patience);

  test('another thread says the same, and goes on after a failure', () async {
    final coach = openCoach(catalog);
    addTearDown(coach.close);
    // Asked before the thread is there, and answered in this order.
    final answers = [
      coach.advise(record, seat),
      coach.advise(broken, .p1),
      coach.advise(record, seat),
    ];
    unawaited(expectLater(answers[1], throwsStateError));
    expect((await answers[0])!.toJson(), expected);
    expect((await answers[2])!.toJson(), expected);
    // The other player has nothing to choose.
    expect(await coach.advise(record, seat.opponent), isNull);
  });

  group('a bot', () {
    const kind = (difficulty: BotDifficulty.planning, style: BotStyle.balanced);
    final move = MatchBot(catalog).decideIn(record, seat, kind).toJson();
    final longer = MatchBot(
      catalog,
      effort: ThreadThinker.botEffort,
    ).decideIn(record, seat, kind).toJson();

    test('thinks longer on another thread', () async {
      final bot = openBotThinker(catalog);
      addTearDown(bot.close);
      final wrong = bot.decide(broken, .p1, kind);
      unawaited(expectLater(wrong, throwsStateError));
      expect((await bot.decide(record, seat, kind)).toJson(), longer);
      expect(longer, isNot(move));
    });

    test('starts its thread at once, and does without if it must', () async {
      late void Function(String reason) lose;
      final sent = <String>[];
      final bot = ThreadBot(
        catalog,
        () => thread(({required onText, required onLost}) {
          lose = onLost;
          return (send: sent.add, close: () {});
        }),
      );
      addTearDown(bot.close);
      lose('gone');
      expect((await bot.decide(record, seat, kind)).toJson(), move);
      expect(sent, isEmpty);
      final none = ThreadBot(catalog, () => thread(_none));
      addTearDown(none.close);
      expect((await none.decide(record, seat, kind)).toJson(), move);
    });

    test('a question keeps all that it asks', () {
      final question = ThreadQuestion(
        record: record,
        seat: .p2,
        kind: (difficulty: .planning, style: .aggressive),
      ).toJson();
      final read = ThreadQuestion.fromJson(question);
      expect(read.toJson(), question);
      expect(read.kind, (
        difficulty: BotDifficulty.planning,
        style: BotStyle.aggressive,
      ));
    });
  });

  test('does the work of a lost thread itself', () async {
    late void Function(String reason) lose;
    var (opened, closed) = (0, 0);
    final coach = ThreadCoach(
      catalog,
      () => thread(({required onText, required onLost}) {
        opened++;
        lose = onLost;
        return (send: (_) {}, close: () => closed++);
      }),
    );
    addTearDown(coach.close);
    final open = coach.advise(record, seat);
    lose('gone');
    lose('gone');
    expect((await open)!.toJson(), expected);
    expect((await coach.advise(record, seat))!.toJson(), expected);
    expect((opened, closed), (1, 1));
  });

  test('does it also if the thread cannot start or stays silent', () async {
    final none = ThreadCoach(catalog, () => thread(_none));
    addTearDown(none.close);
    expect((await none.advise(record, seat))!.toJson(), expected);
    final silent = ThreadCoach(
      catalog,
      () => thread(_silent, patience: const Duration(milliseconds: 10)),
    );
    addTearDown(silent.close);
    expect((await silent.advise(record, seat))!.toJson(), expected);
  });

  test('more questions do not hide that it is silent', () async {
    final coach = ThreadCoach(
      catalog,
      () => thread(_silent, patience: const Duration(milliseconds: 60)),
    );
    addTearDown(coach.close);
    var hasAnswer = false;
    unawaited(coach.advise(record, seat).then((_) => hasAnswer = true));
    for (var i = 0; i < 12 && !hasAnswer; i++) {
      // Those that still wait at the end fail when the coach is closed.
      coach.advise(record, seat).ignore();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    expect(hasAnswer, isTrue);
  });

  test('says nothing more once it is closed', () async {
    late void Function(String text) say;
    late void Function(String reason) lose;
    final coach = ThreadCoach(
      catalog,
      () => thread(({required onText, required onLost}) {
        (say, lose) = (onText, onLost);
        return (send: (_) {}, close: () {});
      }),
    );
    var hasAnswer = false;
    unawaited(coach.advise(record, seat).whenComplete(() => hasAnswer = true));
    coach.close();
    say(
      jsonEncode({
        'answer': {'advice': expected},
      }),
    );
    lose('gone');
    await pumpEventQueue();
    expect(hasAnswer, isFalse);
    expect(() => coach.advise(record, seat), throwsStateError);
  });
}

Wire _none({
  required void Function(String text) onText,
  required void Function(String reason) onLost,
}) => throw UnsupportedError('no');

Wire _silent({
  required void Function(String text) onText,
  required void Function(String reason) onLost,
}) => (send: (_) {}, close: () {});
