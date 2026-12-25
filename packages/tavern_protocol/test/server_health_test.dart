import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _failing = ServiceHealthDto(
  service: .payments,
  isOn: true,
  workedAt: DateTime.utc(2026, 6, 17, 11),
  failedAt: DateTime.utc(2026, 6, 17, 11, 59),
  problem: .unavailable,
  detail: 'The service did not answer in time.',
);

ServerHealthDto _health({DateTime? lastBackupAt}) => ServerHealthDto(
  checkedAt: DateTime.utc(2026, 6, 17, 12),
  startedAt: DateTime.utc(2026, 6, 2),
  databaseDelay: const Duration(microseconds: 1234),
  databaseBytes: 12345678,
  lastBackupAt: lastBackupAt,
  services: [
    _failing,
    ServiceHealthDto(service: .weather, isOn: false),
  ],
);

Matcher _refuses(String name) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', name));

void main() {
  test('the health of a server survives the trip', () {
    for (final health in [
      _health(),
      _health(lastBackupAt: DateTime.utc(2026, 6, 17, 4)),
    ]) {
      final json = jsonDecode(
        jsonEncode(getServerHealth.encodeResponse(health)),
      );
      final decoded = getServerHealth.decodeResponse(
        json as Map<String, Object?>,
      );
      expect(decoded, health);
      expect(decoded.hashCode, health.hashCode);
    }
    expect(_health(), isNot(_health(lastBackupAt: DateTime.utc(2026))));
    expect(getServerHealth.requiresAuth, isTrue);
  });

  test('refuses bad fields by name', () {
    for (final (key, value) in <(String, Object?)>[
      ('checkedAt', null),
      ('startedAt', 'yesterday'),
      ('startedAt', '2026-06-17T12:00:00'), // In no time zone.
      ('databaseMicroseconds', -1),
      ('databaseBytes', '7'),
      ('lastBackupAt', 7),
      ('services', null),
    ]) {
      expect(
        () => ServerHealthDto.fromJson({..._health().toJson(), key: value}),
        _refuses(key),
      );
    }
    for (final (key, value) in <(String, Object?)>[
      ('service', 'fax'),
      ('isOn', 'yes'),
      ('isOn', false), // But it has worked.
      ('workedAt', 'now'),
      ('problem', 'ghosts'),
      ('detail', 7),
    ]) {
      expect(
        () => ServiceHealthDto.fromJson({..._failing.toJson(), key: value}),
        _refuses(key),
      );
    }
    expect(
      () => ServiceHealthDto(service: .till, isOn: true, detail: 'Hm.'),
      _refuses('detail'),
    );
  });

  test('knows every service', () {
    for (final service in OutsideService.values) {
      final health = ServiceHealthDto(service: service, isOn: true);
      expect(ServiceHealthDto.fromJson(health.toJson()), health);
    }
  });
}
