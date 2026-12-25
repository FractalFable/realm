import 'dart:convert';
import 'dart:typed_data';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) =>
    endpoint.decodeRequest(_wire(endpoint.encodeRequest(body)));

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('requests survive the trip', () {
    for (final tagline in ['Good food', null]) {
      final sent = _send(
        saveBranding,
        SaveBrandingRequest(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
          tagline: tagline,
        ),
      );
      expect(sent.name, 'Example Venue');
      expect(sent.primaryColorArgb, 0xFF6B2D5C);
      expect(sent.tagline, tagline);
    }
    final logo = Uint8List.fromList([0, 1, 255]);
    expect(_send(setLogo, SetLogoRequest(logo: logo)).logo, logo);
  });

  test('names the bad field', () {
    const good = {'name': 'Example Venue', 'primaryColorArgb': 0xFF6B2D5C};
    for (final field in ['name', 'primaryColorArgb', 'tagline']) {
      expect(
        () => SaveBrandingRequest.fromJson({...good, field: 1.5}),
        _refuses(field),
      );
    }
    for (final bad in [null, 1, 'not Base64!']) {
      expect(() => SetLogoRequest.fromJson({'logo': bad}), _refuses('logo'));
    }
  });

  test('a logo has a path of its own', () {
    expect(logoPath('a1'), '/api/v1/branding/logo/a1');
    expect(logoPath('../a'), '/api/v1/branding/logo/..%2Fa');
  });
}
