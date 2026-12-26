import 'package:corsair_server/corsair_server.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  test('the operator chooses the name and the color', () {
    const read = CorsairServerConfig.fromEnvironment;
    for (final unset in [
      const <String, String>{},
      {'CORSAIR_NAME': '', 'CORSAIR_COLOR': ' '},
    ]) {
      expect(read(unset).branding, const CorsairServerConfig().branding);
    }
    final own = read({'CORSAIR_NAME': ' Example ', 'CORSAIR_COLOR': '#0a0B0c'});
    expect(own.branding.name, 'Example');
    expect(own.branding.primaryColorArgb, 0xFF0A0B0C);
    for (final wrong in [
      {'CORSAIR_COLOR': 'blue'},
      {'CORSAIR_COLOR': '80FFFFFF'},
      {'CORSAIR_NAME': 'a' * 61},
      {'CORSAIR_NAME': 'two\nlines'},
    ]) {
      expect(() => read(wrong), throwsStateError, reason: '$wrong');
    }
  });

  test('players and their home screens see them', () async {
    final postgres = await TestPostgres.start();
    addTearDown(postgres.stop);
    final server = await openCorsairServer(
      postgres,
      name: 'Example',
      primaryColorArgb: 0xFF0A0B0C,
    );
    final browser = server.openBrowser();
    final (_, bootstrap) = await browser.getJson('/api/v1/bootstrap');
    expect(bootstrap['branding'], containsPair('name', 'Example'));
    expect(bootstrap['branding'], containsPair('primaryColorArgb', 0xFF0A0B0C));
    final (status, manifest) = await browser.getJson('/api/v1/manifest.json');
    expect(status, 200);
    expect(manifest['name'], 'Example');
    expect((manifest['start_url'], manifest['scope']), ('/', '/'));
  });
}
