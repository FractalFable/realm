import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_auth_ui/src/cubit/auth_form_cubit.dart';

import '../sample_session.dart';

void main() {
  blocTest<AuthFormCubit, AuthFormState>(
    'can be sent again after a refusal',
    build: AuthFormCubit.new,
    act: (cubit) async {
      await cubit.submit(() async => Err(offline));
      cubit.edit();
      await cubit.submit(() async => const Ok(ana));
    },
    expect: () => [
      const AuthFormSending(),
      AuthFormRefused(offline),
      const AuthFormEditing(),
      const AuthFormSending(),
      const AuthFormDone(ana),
    ],
  );

  test('is sent once, however often the button is tapped', () async {
    final cubit = AuthFormCubit();
    addTearDown(cubit.close);
    final answer = Completer<ApiResult<SessionDto>>();
    var sent = 0;
    Future<void> tap() => cubit.submit(() {
      sent++;
      return answer.future;
    });
    final first = tap();
    await tap();
    cubit.edit(); // Has no effect while it is on its way.
    answer.complete(const Ok(ana));
    await first;
    await tap();
    expect(sent, 1);
  });

  test('a late answer after closing does no harm', () async {
    final cubit = AuthFormCubit();
    final answer = Completer<ApiResult<SessionDto>>();
    final submit = cubit.submit(() => answer.future);
    await cubit.close();
    answer.complete(Err(offline));
    await expectLater(submit, completes);
  });
}
