import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_staff_admin/src/cubit/add_staff_cubit.dart';

import '../sample_staff.dart';

void main() {
  const request = AddStaffRequest(
    displayName: 'Dan',
    email: 'dan@example.com',
    role: AccountRole.member,
  );
  final invite = StaffInviteDto(
    accountId: 'd1',
    token: 'token',
    expiresAt: DateTime.utc(2030),
  );

  test('adds one person, however often the button is tapped', () async {
    var sent = 0;
    final answer = Completer<ApiResult<StaffInviteDto>>();
    final cubit = AddStaffCubit((_) {
      sent++;
      return answer.future;
    });
    addTearDown(cubit.close);
    final first = cubit.submit(request);
    await cubit.submit(request);
    answer.complete(Ok(invite));
    await first;
    await cubit.submit(request);
    expect(sent, 1);
    expect((cubit.state as AddStaffDone).invite, same(invite));
  });

  test('can try again after a refusal', () async {
    final answers = <ApiResult<StaffInviteDto>>[Err(emailTaken), Ok(invite)];
    final cubit = AddStaffCubit((_) async => answers.removeAt(0));
    addTearDown(cubit.close);
    await cubit.submit(request);
    expect(cubit.state, AddStaffRefused(emailTaken));
    cubit.edit();
    expect(cubit.state, isA<AddStaffEditing>());
    await cubit.submit(request);
    expect(cubit.state, isA<AddStaffDone>());
  });

  test('a late answer after closing does no harm', () async {
    final answer = Completer<ApiResult<StaffInviteDto>>();
    final cubit = AddStaffCubit((_) => answer.future);
    final submit = cubit.submit(request);
    await cubit.close();
    answer.complete(Err(offline));
    await expectLater(submit, completes);
    await expectLater(cubit.submit(request), completes);

    final refused = AddStaffCubit((_) async => Err(offline));
    await refused.submit(request);
    await refused.close();
    expect(refused.edit, returnsNormally);
  });
}
