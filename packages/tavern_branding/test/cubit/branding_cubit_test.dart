import 'dart:typed_data';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_branding/tavern_branding.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final _before = VenueBranding(
  name: 'Example Venue',
  primaryColorArgb: 0xFF6B2D5C,
);
final _after = _before.copyWith(
  name: 'Second Venue',
  tagline: () => 'Since 1900',
);
const _request = SaveBrandingRequest(
  name: 'Second Venue',
  primaryColorArgb: 0xFF6B2D5C,
  tagline: 'Since 1900',
);

void main() {
  late FakeBrandingRepository repository;
  late int changes;
  late int refusals;
  setUp(() {
    repository = FakeBrandingRepository(_before);
    changes = refusals = 0;
  });
  BrandingCubit build() => BrandingCubit(
    repository,
    onChanged: () => changes++,
    onRefused: () => refusals++,
  );
  final offline = ApiError(code: .networkError, message: 'Offline.');
  final forbidden = ApiError(code: .forbidden, message: 'No.');

  blocTest<BrandingCubit, BrandingState>(
    'fails, then recovers on retry',
    setUp: () => repository.errors.add(offline),
    build: build,
    act: (cubit) async {
      await cubit.load();
      await cubit.load();
    },
    expect: () => [
      const BrandingLoading(),
      BrandingFailure(offline),
      const BrandingLoading(),
      BrandingReady(_before),
    ],
  );

  blocTest<BrandingCubit, BrandingState>(
    'tells the app about each change, and has it too',
    build: build,
    act: (cubit) async {
      await cubit.load();
      expect((await cubit.save(_request)).isOk, isTrue);
      expect(
        (await cubit.setLogo(SetLogoRequest(logo: Uint8List(3)))).isOk,
        isTrue,
      );
      expect((await cubit.deleteLogo()).isOk, isTrue);
    },
    skip: 2, // Loading, and what was there.
    expect: () => [
      BrandingReady(_after),
      isA<BrandingReady>().having(
        (state) => state.branding.logoUrl,
        'logoUrl',
        isNotNull,
      ),
      BrandingReady(_after),
    ],
    verify: (_) => expect((changes, refusals), (3, 0)),
  );

  blocTest<BrandingCubit, BrandingState>(
    'keeps the last branding when a change or the answer after it fails',
    build: build,
    act: (cubit) async {
      await cubit.load();
      repository.errors.addAll([offline, offline]);
      expect((await cubit.save(_request)).errorOrNull, offline);
    },
    skip: 2, // Loading, and what was there.
    expect: () => <BrandingState>[],
    verify: (cubit) {
      expect(cubit.state, BrandingReady(_before));
      expect(changes, 1); // It may have worked, so the app has to look.
    },
  );

  test('a refusal and a change count also after closing', () async {
    final cubit = build();
    final saved = cubit.save(_request);
    await cubit.close();
    await saved;
    repository.errors.add(forbidden);
    await cubit.save(_request);
    await cubit.load();
    expect((changes, refusals), (1, 1));
  });
}
