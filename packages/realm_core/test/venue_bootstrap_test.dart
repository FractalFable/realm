import 'package:realm_core/realm_core.dart';
import 'package:test/test.dart';

void main() {
  group('VenueCapabilities', () {
    test('defaults all capabilities to false', () {
      const capabilities = VenueCapabilities();

      expect(capabilities.aiAssistantEnabled, isFalse);
      expect(capabilities.eventsEnabled, isFalse);
      expect(capabilities.onlineOrderingEnabled, isFalse);
      expect(capabilities.paymentsEnabled, isFalse);
      expect(capabilities.itemOptionsEnabled, isFalse);
      expect(capabilities.takeawayEnabled, isFalse);
      expect(capabilities.songRequestsEnabled, isFalse);
      expect(capabilities.reservationsEnabled, isFalse);
      expect(capabilities.venueCodeEnabled, isFalse);
      expect(capabilities.weatherEnabled, isFalse);
      expect(capabilities.triviaEnabled, isFalse);
    });

    test('round-trips JSON and validates field types', () {
      const capabilities = VenueCapabilities(
        aiAssistantEnabled: true,
        paymentsEnabled: true,
        itemOptionsEnabled: true,
      );

      final decoded = VenueCapabilities.fromJson(capabilities.toJson());
      expect(decoded, equals(capabilities));

      final updated = capabilities.copyWith(onlineOrderingEnabled: true);
      expect(updated.onlineOrderingEnabled, isTrue);
      expect(updated, isNot(equals(capabilities)));

      final withEvents = capabilities.copyWith(eventsEnabled: true);
      expect(VenueCapabilities.fromJson(withEvents.toJson()), withEvents);
      expect(withEvents, isNot(equals(capabilities)));

      final withTakeaway = capabilities.copyWith(takeawayEnabled: true);
      expect(VenueCapabilities.fromJson(withTakeaway.toJson()), withTakeaway);
      expect(withTakeaway, isNot(equals(capabilities)));

      final withSongs = capabilities.copyWith(songRequestsEnabled: true);
      expect(VenueCapabilities.fromJson(withSongs.toJson()), withSongs);
      expect(withSongs, isNot(equals(capabilities)));

      final withTables = capabilities.copyWith(reservationsEnabled: true);
      expect(VenueCapabilities.fromJson(withTables.toJson()), withTables);
      expect(withTables, isNot(equals(capabilities)));

      final withCode = capabilities.copyWith(venueCodeEnabled: true);
      expect(VenueCapabilities.fromJson(withCode.toJson()), withCode);
      expect(withCode, isNot(equals(capabilities)));

      final withWeather = capabilities.copyWith(weatherEnabled: true);
      expect(VenueCapabilities.fromJson(withWeather.toJson()), withWeather);
      expect(withWeather, isNot(equals(capabilities)));

      final withTrivia = capabilities.copyWith(triviaEnabled: true);
      expect(VenueCapabilities.fromJson(withTrivia.toJson()), withTrivia);
      expect(withTrivia, isNot(equals(capabilities)));

      expect(
        () => VenueCapabilities.fromJson({'aiAssistantEnabled': 'yes'}),
        throwsArgumentError,
      );
    });
  });

  group('VenueBootstrap', () {
    test('round-trips JSON with defaults and full values', () {
      final branding = VenueBranding(
        name: 'Example Venue',
        primaryColorArgb: 0xFF6B2D5C,
      );
      final bootstrap = VenueBootstrap(
        branding: branding,
        capabilities: const VenueCapabilities(
          aiAssistantEnabled: true,
          onlineOrderingEnabled: true,
        ),
        hostingMode: .managed,
      );

      final decoded = VenueBootstrap.fromJson(bootstrap.toJson());
      expect(decoded, equals(bootstrap));
      expect(decoded.hostingMode, HostingMode.managed);
      expect(decoded.capabilities.aiAssistantEnabled, isTrue);

      final minimal = VenueBootstrap.fromJson({'branding': branding.toJson()});
      expect(minimal.capabilities, equals(const VenueCapabilities()));
      expect(minimal.hostingMode, HostingMode.selfHosted);

      final updated = minimal.copyWith(
        hostingMode: .managed,
        capabilities: const VenueCapabilities(paymentsEnabled: true),
      );
      expect(updated.hostingMode, HostingMode.managed);
      expect(updated.capabilities.paymentsEnabled, isTrue);
      expect(updated, isNot(equals(minimal)));
    });

    test('knows where the uploaded logo is', () {
      final branding = VenueBranding(
        name: 'Example Venue',
        primaryColorArgb: 0xFF6B2D5C,
        logoUrl: Uri.parse('https://example.com/old.png'),
      );
      Uri endpoint(String path) => Uri.parse('https://example.com$path');
      final plain = VenueBootstrap(branding: branding);
      expect(plain.brandingAt(endpoint), branding);

      final uploaded = plain.copyWith(logoPath: () => '/api/logo/1');
      expect(uploaded, isNot(plain));
      expect(VenueBootstrap.fromJson(uploaded.toJson()), uploaded);
      expect(
        uploaded.brandingAt(endpoint).logoUrl,
        Uri.parse('https://example.com/api/logo/1'),
      );
      expect(uploaded.copyWith(logoPath: () => null), plain);

      for (final bad in [
        1,
        '',
        'logo.png',
        '//example.org/logo.png',
        'https://example.org/logo.png',
      ]) {
        expect(
          () => VenueBootstrap.fromJson({...plain.toJson(), 'logoPath': bad}),
          throwsArgumentError,
          reason: '$bad',
        );
      }
    });

    test('rejects invalid branding, capabilities, or hostingMode in JSON', () {
      expect(
        () => VenueBootstrap.fromJson({'branding': 'not-a-map'}),
        throwsArgumentError,
      );
      expect(
        () => VenueBootstrap.fromJson({
          'branding': {'name': 'Example Venue', 'primaryColorArgb': 0xFF6B2D5C},
          'capabilities': 'not-a-map',
        }),
        throwsArgumentError,
      );
      expect(
        () => VenueBootstrap.fromJson({
          'branding': {'name': 'Example Venue', 'primaryColorArgb': 0xFF6B2D5C},
          'hostingMode': 'unknown',
        }),
        throwsArgumentError,
      );
    });
  });
}
