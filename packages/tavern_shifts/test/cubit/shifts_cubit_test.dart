import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_shifts/tavern_shifts.dart';

import '../sample_shifts.dart';

void main() {
  late FakeShiftRepository repository;
  late ShiftsCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = sampleRepository();
    cubit = ShiftsCubit(repository, today: today, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  List<String> ids() => [
    for (final shift in (cubit.state as ShiftsReady).schedule.shifts) shift.id,
  ];

  test('loads this week, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        ShiftsLoading(monday),
        ShiftsFailure(monday, offline),
        ShiftsLoading(monday),
        isA<ShiftsReady>().having((s) => s.monday, 'monday', monday),
      ]),
    );
    await cubit.load();
    await cubit.load();
    await states;
    expect(ids(), ['s1', 's2', 's3']);
    expect(refusals, 0);
  });

  test('shows the week of a day, and drops the answer for another', () async {
    final slow = Completer<void>();
    repository.delay = slow.future;
    final first = cubit.load();
    repository.delay = null;
    final nextWeek = DateTime.utc(2027, 1, 4);
    await cubit.show(DateTime.utc(2027, 1, 6));
    expect(cubit.state.monday, nextWeek);
    expect(ids(), ['later']);
    slow.complete();
    await first;
    expect(cubit.state.monday, nextWeek);
    expect(ids(), ['later']);
  });

  test('a failed refresh keeps the week', () async {
    await cubit.load();
    repository.errors.add(offline);
    expect(await cubit.refresh(), offline);
    expect(ids(), hasLength(3));
  });

  test('has the change, also when the server refused it', () async {
    await cubit.load();
    await cubit.change((shifts) => shifts.delete('s1'));
    expect(ids(), ['s2', 's3']);
    repository
      ..shifts = [shift('other')]
      ..errors.add(overlap);
    final result = await cubit.change((shifts) => shifts.delete('s2'));
    expect(result.errorOrNull, overlap);
    expect(ids(), ['other']);
  });

  test('forgets the week if it is unknown after a change', () async {
    await cubit.load();
    await cubit.change((shifts) async {
      final result = await shifts.delete('s1');
      repository.errors.add(offline);
      return result;
    });
    expect(cubit.state, ShiftsFailure(monday, offline));
  });

  test('says so when the server refuses the person, also late', () async {
    await cubit.load();
    final refusal = ApiError(code: .forbidden, message: 'No.');
    repository.errors.add(refusal);
    await cubit.refresh();
    expect(refusals, 1);
    final late = Completer<void>();
    repository
      ..errors.add(refusal)
      ..delay = late.future;
    final change = cubit.change((shifts) => shifts.delete('s1'));
    await cubit.close();
    late.complete();
    await change;
    expect(refusals, 2);
    await cubit.load(); // Does nothing any more.
  });

  test('states that differ are not equal', () async {
    await cubit.load();
    final ready = cubit.state as ShiftsReady;
    expect(ready, ShiftsReady(ready.schedule));
    expect(
      ready,
      isNot(
        ShiftsReady(
          ScheduleDto(
            firstDay: monday,
            people: const [],
            types: const [],
            shifts: const [],
          ),
        ),
      ),
    );
    expect(ShiftsLoading(monday), isNot(ShiftsLoading(DateTime.utc(2027))));
  });
}
