import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_venue/tavern_venue.dart';

VenueBootstrap _bootstrap(String name) => VenueBootstrap(
  branding: VenueBranding(name: name, primaryColorArgb: 0xFF6B2D5C),
);

void main() {
  final offline = ApiError(code: .networkError, message: 'Offline.');
  final first = _bootstrap('Example Venue');
  final second = _bootstrap('Second Venue');

  blocTest<VenueCubit, VenueState>(
    'fails, then recovers on retry',
    build: () => VenueCubit(
      FakeVenueRepository(
        bootstraps: [Future.value(Err(offline)), Future.value(Ok(first))],
      ),
    ),
    act: (cubit) async {
      await cubit.load();
      await cubit.load();
    },
    expect: () => [
      const VenueLoading(),
      VenueFailure(offline),
      const VenueLoading(),
      VenueReady(first),
    ],
  );

  final slow = Completer<ApiResult<VenueBootstrap>>();
  blocTest<VenueCubit, VenueState>(
    'ignores an older answer that arrives late',
    build: () => VenueCubit(
      FakeVenueRepository(bootstraps: [slow.future, Future.value(Ok(second))]),
    ),
    act: (cubit) async {
      final older = cubit.load();
      await cubit.load();
      slow.complete(Ok(first));
      await older;
    },
    expect: () => [const VenueLoading(), VenueReady(second)],
  );

  test('closing during a load is harmless', () async {
    final answer = Completer<ApiResult<VenueBootstrap>>();
    final cubit = VenueCubit(FakeVenueRepository(bootstraps: [answer.future]));
    final load = cubit.load();
    await cubit.close();
    answer.complete(Ok(first));
    await load;
    expect(cubit.state, const VenueLoading());
  });
}
