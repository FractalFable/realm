import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_staff_admin/tavern_staff_admin.dart';

import '../sample_staff.dart';

void main() {
  late FakeStaffRepository repository;
  late StaffListCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeStaffRepository([boss, ana, bor]);
    cubit = StaffListCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  StaffListDto list() => (cubit.state as StaffListReady).list;
  StaffMemberDto person(String id) =>
      list().members.firstWhere((member) => member.accountId == id);

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        const StaffListLoading(),
        StaffListFailure(offline),
        const StaffListLoading(),
        StaffListReady(
          StaffListDto(members: const [boss, ana, bor], idleMinutes: 30),
        ),
      ]),
    );
    await cubit.load();
    await cubit.load();
    await states;
    expect(refusals, 0);
  });

  test('shows every change that the server made', () async {
    await cubit.load();
    final added = await cubit.add(
      const .new(displayName: 'Dan', email: 'dan@example.com', role: .member),
    );
    await pumpEventQueue();
    expect(added.valueOrNull!.token, 'token-1');
    expect(list().members.last.displayName, 'Dan');

    await cubit.update(const .setRole('a1', .admin));
    await cubit.update(const .setDisabled('c1', isDisabled: false));
    await pumpEventQueue();
    expect(person('a1').role, AccountRole.admin);
    expect(person('c1').status, StaffStatus.active);

    await cubit.inviteAgain('a1');
    await cubit.setIdleLimit(45);
    await pumpEventQueue();
    expect(person('a1').status, StaffStatus.invited);
    expect(list().idleMinutes, 45);
  });

  test('fetches the list again if a change was refused', () async {
    await cubit.load();
    repository
      ..members = [boss, bor]
      ..errors.add(ApiError(code: .notFound, message: 'Gone.'));
    final result = await cubit.update(const .rename('a1', 'Ana N.'));
    expect(result.isErr, isTrue);
    await pumpEventQueue();
    expect(list().members, [boss, bor]);
  });

  test('the fake refuses what the server refuses', () async {
    expect(
      (await repository.inviteAgain('c1')).errorOrNull!.code,
      ApiErrorCode.conflict,
    );
    expect(
      (await repository.inviteAgain('x')).errorOrNull!.code,
      ApiErrorCode.notFound,
    );
    final taken = await repository.add(
      const .new(displayName: 'A', email: 'Ana@example.com', role: .member),
    );
    expect(taken.errorOrNull!.fieldErrors, {'email': 'taken'});

    // Someone who never picked a password is still only invited.
    repository.members = [ana.copyWith(status: .invited), bor];
    for (final (id, status) in [
      ('a1', StaffStatus.invited),
      ('c1', StaffStatus.active),
    ]) {
      await repository.update(.setDisabled(id, isDisabled: true));
      final enabled = await repository.update(
        .setDisabled(id, isDisabled: false),
      );
      expect(enabled.valueOrNull!.status, status);
    }
  });

  test('keeps the list if fetching it again fails', () async {
    await cubit.load();
    repository.errors.addAll([offline, offline]);
    await cubit.setIdleLimit(45);
    await pumpEventQueue();
    expect(list().idleMinutes, 30);
  });

  test('says once when the server no longer accepts the admin', () async {
    repository.errors.add(notConfirmed);
    await cubit.load();
    expect(refusals, 1);
    await cubit.load();
    final ended = ApiError(code: .unauthorized, message: 'Ended.');
    repository.errors.addAll([ended, ended]);
    await cubit.setIdleLimit(45);
    await pumpEventQueue();
    expect(refusals, 2);
  });

  test('may be closed by the refusal', () async {
    late final StaffListCubit closing;
    closing = StaffListCubit(
      repository,
      onRefused: () => unawaited(closing.close()),
    );
    repository.errors.add(notConfirmed);
    await expectLater(closing.load(), completes);
    expect(closing.isClosed, isTrue);
  });

  test('an older answer does not replace a newer one', () async {
    final late = Completer<void>();
    repository.delay = late.future;
    final first = cubit.load();
    repository
      ..delay = null
      ..members = [boss];
    await cubit.load();
    repository.members = [boss, ana];
    late.complete();
    await first;
    expect(list().members, [boss]);
  });

  test('a late answer after closing does no harm', () async {
    await cubit.load();
    final late = Completer<void>();
    repository.delay = late.future;
    final change = cubit.setIdleLimit(45);
    await cubit.close();
    late.complete();
    expect((await change).isOk, isTrue);
    await expectLater(cubit.load(), completes);
  });
}
