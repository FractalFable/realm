import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_venue/tavern_venue.dart';

VenueBootstrap _bootstrap(String name) => VenueBootstrap(
  branding: VenueBranding(name: name, primaryColorArgb: 0xFF6B2D5C),
);

void main() {
  final offline = ApiError(code: .networkError, message: 'Offline.');
  final first = _bootstrap('Example Venue');
  final second = _bootstrap('Second Venue');
  final hours = OpeningHoursDto();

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

  blocTest<VenueCubit, VenueState>(
    'refreshes without a pause, and keeps the venue if that fails',
    build: () => VenueCubit(
      FakeVenueRepository(
        bootstraps: [
          Future.value(Ok(first)),
          Future.value(Err(offline)),
          Future.value(Ok(second)),
        ],
      ),
    ),
    act: (cubit) async {
      await cubit.load();
      await cubit.refresh();
      expect(cubit.state, VenueReady(first));
      await cubit.refresh();
    },
    expect: () => [const VenueLoading(), VenueReady(first), VenueReady(second)],
  );

  blocTest<VenueCubit, VenueState>(
    'a refresh that fails before there is a venue says so',
    build: () => VenueCubit(
      FakeVenueRepository(bootstraps: [Future.value(Err(offline))]),
    ),
    act: (cubit) => cubit.refresh(),
    expect: () => [VenueFailure(offline)],
  );

  for (final (name, result, expected)
      in <(String, ApiResult<OpeningHoursDto>, OpeningHoursState)>[
        ('loads the hours', Ok(hours), OpeningHoursReady(hours)),
        ('reports a failure', Err(offline), OpeningHoursFailure(offline)),
      ]) {
    blocTest<OpeningHoursCubit, OpeningHoursState>(
      name,
      build: () => OpeningHoursCubit(
        FakeVenueRepository(openingHours: [Future.value(result)]),
      ),
      act: (cubit) => cubit.load(),
      expect: () => [expected],
    );
  }

  test('asks for the hours again after a failure', () async {
    final cubit = OpeningHoursCubit(
      FakeVenueRepository(
        openingHours: [
          Future.value(Err(offline)),
          Future.value(Err(offline)),
          Future.value(Ok(hours)),
        ],
      ),
      retryAfter: Duration.zero,
    );
    addTearDown(cubit.close);
    final states = cubit.stream.take(2).toList();
    await cubit.load();
    expect(await states, [
      OpeningHoursFailure(offline),
      OpeningHoursReady(hours),
    ]);
  });

  test('closing during a load is harmless', () async {
    final venue = Completer<ApiResult<VenueBootstrap>>();
    final open = Completer<ApiResult<OpeningHoursDto>>();
    final repository = FakeVenueRepository(
      bootstraps: [venue.future],
      openingHours: [open.future],
    );
    final cubits = (VenueCubit(repository), OpeningHoursCubit(repository));
    final loads = [cubits.$1.load(), cubits.$1.refresh(), cubits.$2.load()];
    await cubits.$1.close();
    await cubits.$2.close();
    venue.complete(Ok(first));
    open.complete(Ok(hours));
    await Future.wait(loads);
    expect(cubits.$1.state, const VenueLoading());
  });
}
