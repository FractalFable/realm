import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// When the samples were checked.
final now = DateTime.utc(2026, 6, 17, 12);

/// A server that cannot be reached.
final offline = ApiError(code: .networkError, message: 'Offline.');

/// A server where everything works.
ServerHealthDto healthy() => _health(
  lastBackupAt: now.subtract(const Duration(hours: 5)),
  services: [
    ServiceHealthDto(
      service: .payments,
      isOn: true,
      workedAt: now.subtract(const Duration(minutes: 5)),
      failedAt: now.subtract(const Duration(days: 2)),
    ),
    ServiceHealthDto(service: .till, isOn: false),
    ServiceHealthDto(service: .assistant, isOn: true),
  ],
);

/// A server where a lot is wrong.
ServerHealthDto ailing({DateTime? lastBackupAt}) => _health(
  databaseDelay: const Duration(milliseconds: 1500),
  lastBackupAt: lastBackupAt,
  services: [
    ServiceHealthDto(
      service: .payments,
      isOn: true,
      workedAt: now.subtract(const Duration(hours: 3)),
      failedAt: now.subtract(const Duration(seconds: 5)),
      problem: .unavailable,
      detail: 'gate answered with 503.',
    ),
    ServiceHealthDto(service: .till, isOn: true, problem: .unreadableKey),
  ],
);

ServerHealthDto _health({
  required DateTime? lastBackupAt,
  required List<ServiceHealthDto> services,
  Duration databaseDelay = const Duration(microseconds: 700),
}) => ServerHealthDto(
  checkedAt: now,
  startedAt: now.subtract(const Duration(days: 3, hours: 4)),
  databaseDelay: databaseDelay,
  databaseBytes: 12345678,
  lastBackupAt: lastBackupAt,
  services: services,
);
