import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  List<PastRound> on(
    ChecklistDto checklist, {
    List<ChecklistTickDto> ticks = const [],
    int hour = 23,
  }) => PastRound.on(
    wednesday,
    ChecklistsDto(checklists: [checklist], ticks: ticks),
    now: DateTime.utc(2026, 6, 17, hour),
  );
  List<(String, bool)> tasksOf(PastRound round) => [
    for (final (task, tick) in round.tasks) (task, tick != null),
  ];

  test('shows every round that has begun, and what nobody did', () {
    final cleaning = sample('Cleaning', ends: '19:00', every: 60);
    final rounds = on(cleaning, ticks: [done(cleaning, 'Till')], hour: 17);
    expect(rounds.map((round) => round.startsAt.hour), [16, 17]);
    expect(tasksOf(rounds.first), [('Lights', false), ('Till', true)]);
    expect(tasksOf(rounds.last), [('Lights', false), ('Till', false)]);
  });

  test('blames nobody for what the list did not have yet', () {
    final changed = sample('Opening', changedAt: DateTime(2026, 6, 17, 16, 1));
    expect(on(changed), isEmpty);
    final [round] = on(changed, ticks: [done(changed, 'Gone')]);
    expect(tasksOf(round), [('Gone', true)]);
  });

  group('the cubit', () {
    late FakeChecklistRepository repository;
    late ChecklistDayCubit cubit;
    late int refusals;
    setUp(() {
      refusals = 0;
      repository = FakeChecklistRepository(checklists: [sample('Opening')]);
      cubit = ChecklistDayCubit(
        repository,
        onRefused: () => refusals++,
        clock: () => DateTime(2026, 6, 18, 12),
      );
      addTearDown(() => unawaited(cubit.close()));
    });

    test('starts with yesterday, and goes no further than today', () async {
      await cubit.show();
      expect(cubit.state.day, wednesday);
      expect((cubit.state as ChecklistDayReady).rounds, hasLength(1));
      expect((cubit.hasPrevious, cubit.hasNext), (true, true));
      await cubit.move(1);
      expect(cubit.hasNext, isFalse);
      await cubit.move(-90);
      expect(cubit.hasPrevious, isFalse);
    });

    test('drops an answer about a day that is no longer shown', () async {
      final answer = Completer<void>();
      repository.delay = answer.future;
      final slow = cubit.show();
      repository.delay = null;
      await cubit.move(-1);
      final shown = cubit.state;
      answer.complete();
      await slow;
      expect(cubit.state, same(shown));
    });

    test('fails, says who is refused, and can try again', () async {
      repository.errors.addAll([
        offline,
        ApiError(code: .unauthorized, message: 'No.'),
      ]);
      await cubit.show();
      expect((cubit.state as ChecklistDayFailure).error, offline);
      await cubit.show();
      expect(refusals, 1);
      await cubit.show();
      expect(cubit.state, isA<ChecklistDayReady>());
    });
  });
}
