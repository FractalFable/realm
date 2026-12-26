import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';
import 'sample_png.dart';

const _none = EmptyPayload();

SaveBrandingRequest _branding({
  String name = 'Second Venue',
  int color = 0xFF1B5E20,
  String? tagline = 'Since 1900',
}) =>
    SaveBrandingRequest(name: name, primaryColorArgb: color, tagline: tagline);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  setUp(() async => venue = await openVenue(postgres));

  Future<VenueBootstrap> seen() async =>
      (await venue.guest.call(getVenueBootstrap, _none)).valueOrNull!;
  Future<void> upload(Uint8List logo) async => expect(
    (await venue.boss.call(setLogo, SetLogoRequest(logo: logo))).isOk,
    isTrue,
  );
  void expectInvalid(ApiResult<Object?> result, List<String> fields) {
    expect(result.errorOrNull?.code, ApiErrorCode.validationFailed);
    expect(result.errorOrNull!.fieldErrors.keys, fields);
  }

  test('guests see the name and color that an admin saved', () async {
    expect((await seen()).branding.name, 'Example Venue');
    await venue.boss.call(saveBranding, _branding(name: ' Second Venue '));
    expect(
      (await seen()).branding,
      VenueBranding(
        name: 'Second Venue',
        primaryColorArgb: 0xFF1B5E20,
        tagline: 'Since 1900',
      ),
    );
    await venue.boss.call(saveBranding, _branding(tagline: null));
    expect((await seen()).branding.tagline, isNull);
  });

  test('saving keeps the opening hours and the logo', () async {
    final before = readVenueFile(File('example/example_venue.json'));
    final url = Uri.parse('https://example.com/logo.png');
    await venue.database.venue.replace(
      Venue(
        branding: before.branding.copyWith(logoUrl: () => url),
        openingHours: before.openingHours,
      ),
    );
    await venue.boss.call(saveBranding, _branding());
    final after = await venue.database.venue.load();
    expect(after.openingHours, before.openingHours);
    expect(after.branding.name, 'Second Venue');
    expect(after.branding.logoUrl, url);
  });

  test(
    'a home screen shows the name and the square logo of the venue',
    () async {
      Future<Map<String, Object?>> manifest() async {
        final file = await venue.guest.download('/api/v1/staff/manifest.json');
        expect(file.status, 200);
        expect(file.headers.contentType?.mimeType, 'application/manifest+json');
        return jsonDecode(utf8.decode(file.body)) as Map<String, Object?>;
      }

      await venue.boss.call(saveBranding, _branding(name: 'Second "Venue"'));
      final plain = await manifest();
      expect(plain['name'], 'Second "Venue"');
      expect((plain['start_url'], plain['scope']), ('/staff/', '/staff/'));
      expect(plain, isNot(contains('icons')));

      await upload(samplePng());
      expect(await manifest(), isNot(contains('icons')), reason: 'not square');

      await upload(samplePng(width: 256, height: 256));
      expect((await manifest())['icons'], [
        {
          'src': (await seen()).logoPath,
          'sizes': '256x256',
          'type': 'image/png',
        },
      ]);
    },
  );

  test('guests get the logo without anything but the picture', () async {
    expect((await seen()).logoPath, isNull);
    await upload(samplePng(extra: chunk('tEXt', 'secret'.codeUnits)));
    // Also before the venue has a name of its own.
    final path = (await seen()).logoPath!;
    final logo = await venue.guest.download(path);
    expect(logo.status, 200);
    expect(logo.body, samplePng());
    expect(logo.headers.value('content-type'), 'image/png');
    expect(logo.headers.value('x-content-type-options'), 'nosniff');
    expect(logo.headers.value('cache-control'), contains('immutable'));

    await venue.boss.call(saveBranding, _branding());
    expect((await seen()).logoPath, path);

    await upload(samplePng(width: 100));
    final next = (await seen()).logoPath!;
    expect(next, isNot(path));
    expect((await venue.guest.download(next)).body, samplePng(width: 100));
    for (final gone in [path, logoPath("x' OR 1")]) {
      final answer = await venue.guest.download(gone);
      expect(answer.status, 404);
      expect(answer.headers.value('cache-control'), 'no-store');
    }

    await venue.boss.call(deleteLogo, _none);
    expect((await seen()).logoPath, isNull);
    expect((await venue.guest.download(next)).status, 404);
  });

  test('an upload and the address from a file replace each other', () async {
    final url = Uri.parse('https://example.com/logo.png');
    Venue imported({Uri? logoUrl}) => Venue(
      branding: VenueBranding(
        name: 'Example Venue',
        primaryColorArgb: 0xFF6B2D5C,
        logoUrl: logoUrl,
      ),
    );
    final repository = venue.database.venue;
    await repository.replace(imported(logoUrl: url));
    await upload(samplePng());
    expect((await seen()).branding.logoUrl, isNull);
    expect((await seen()).logoPath, isNotNull);

    // Without a logo of its own, the file leaves the uploaded one.
    await repository.replace(imported());
    expect((await seen()).logoPath, isNotNull);
    await repository.replace(imported(logoUrl: url));
    expect((await seen()).logoPath, isNull);
    expect((await seen()).branding.logoUrl, url);

    await venue.boss.call(deleteLogo, _none);
    expect(await repository.load(), imported());
  });

  test('refuses what the apps could not show', () async {
    for (final (request, fields) in [
      (_branding(name: ' '), ['name']),
      (_branding(name: 'a' * 61), ['name']),
      (_branding(tagline: ''), ['tagline']),
      (_branding(color: 0x7F1B5E20), ['primaryColorArgb']),
      (
        _branding(name: 'a\nb', tagline: '\u202e', color: -1),
        ['name', 'tagline', 'primaryColorArgb'],
      ),
    ]) {
      expectInvalid(await venue.boss.call(saveBranding, request), fields);
    }
    for (final logo in [
      Uint8List(0),
      samplePng(width: maxLogoSide + 1),
      samplePng(height: maxLogoSide + 1),
      samplePng(pictureLength: maxLogoBytes),
    ]) {
      expectInvalid(
        await venue.boss.call(setLogo, SetLogoRequest(logo: logo)),
        ['logo'],
      );
    }
    expect(
      await venue.database.venue.load(),
      InMemoryVenueRepository.placeholder,
    );
    // As large as it can be, and so is what is sent.
    final rest = samplePng(pictureLength: 0).length;
    await upload(samplePng(pictureLength: maxLogoBytes - rest));
  });

  test('only admins change it', () async {
    await upload(samplePng());
    final before = await venue.database.venue.load();
    for (final request in <Future<ApiResult<Object?>> Function(Browser)>[
      (who) => who.call(saveBranding, _branding()),
      (who) => who.call(setLogo, SetLogoRequest(logo: samplePng(width: 1))),
      (who) => who.call(deleteLogo, _none),
    ]) {
      expect(
        (await request(venue.waiter)).errorOrNull?.code,
        ApiErrorCode.forbidden,
      );
      expect(
        (await request(venue.guest)).errorOrNull?.code,
        ApiErrorCode.unauthorized,
      );
    }
    expect(await venue.database.venue.load(), before);
  });

  test('an import and uploads at once leave one logo', () async {
    final url = Uri.parse('https://example.com/logo.png');
    final file = Venue(
      branding: VenueBranding(
        name: 'Example Venue',
        primaryColorArgb: 0xFF6B2D5C,
        logoUrl: url,
      ),
    );
    await Future.wait([
      for (var i = 1; i < 5; i++) ...[
        venue.database.venue.replace(file),
        upload(samplePng(width: i)),
      ],
    ]);
    final after = await venue.database.venue.load();
    expect(after.logoId == null, after.branding.logoUrl == url);
  });
}
