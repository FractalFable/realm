import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// How an outside service is doing, as far as the server has seen by itself.
/// The server calls no service just to find out, because calls can cost money.
@immutable
class ServiceHealthDto({
  required final OutsideService service,

  /// Whether the venue has set it up.
  required final bool isOn,
  DateTime? workedAt,
  DateTime? failedAt,

  /// What is wrong, or `null` if nothing is known to be.
  final ServiceProblem? problem,

  /// What the service or the server said about the [problem], in no particular
  /// language. It never has a key or something about a guest in it.
  final String? detail,
}) {
  this {
    if (!isOn && (workedAt ?? failedAt ?? problem) != null) {
      throw ArgumentError.value(isOn, 'isOn', 'Expected true.');
    }
    if (detail != null && problem == null) {
      throw ArgumentError.value(detail, 'detail', 'Expected a problem.');
    }
  }

  /// Decodes a [ServiceHealthDto] from JSON.
  factory ServiceHealthDto.fromJson(Map<String, Object?> json) =>
      ServiceHealthDto(
        service: .fromName(field(json, 'service')),
        isOn: field(json, 'isOn'),
        workedAt: _timeOrNull(json, 'workedAt'),
        failedAt: _timeOrNull(json, 'failedAt'),
        problem: switch (field<String?>(json, 'problem')) {
          null => null,
          final name => ServiceProblem.fromName(name),
        },
        detail: field(json, 'detail'),
      );

  /// When it last did what the server asked, in UTC. `null` if it has not since
  /// the server started, or since the key was changed.
  final DateTime? workedAt = workedAt?.toUtc();

  /// When it last did not, in UTC. The same goes for `null`.
  final DateTime? failedAt = failedAt?.toUtc();

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'service': service.name,
    'isOn': isOn,
    'workedAt': workedAt?.toIso8601String(),
    'failedAt': failedAt?.toIso8601String(),
    'problem': problem?.name,
    'detail': detail,
  };

  @override
  bool operator ==(Object other) =>
      other is ServiceHealthDto &&
      other.service == service &&
      other.isOn == isOn &&
      other.workedAt == workedAt &&
      other.failedAt == failedAt &&
      other.problem == problem &&
      other.detail == detail;

  @override
  int get hashCode =>
      Object.hash(service, isOn, workedAt, failedAt, problem, detail);

  @override
  String toString() => 'ServiceHealthDto(${toJson()})';
}

/// How the venue's server is doing.
@immutable
class ServerHealthDto({
  required DateTime checkedAt,
  required DateTime startedAt,

  /// How long the database took to answer.
  required final Duration databaseDelay,

  /// How much room the database takes up.
  required final int databaseBytes,
  required DateTime? lastBackupAt,
  required List<ServiceHealthDto> services,
}) {
  /// Decodes a [ServerHealthDto] from JSON.
  factory ServerHealthDto.fromJson(Map<String, Object?> json) =>
      ServerHealthDto(
        checkedAt: _time(json, 'checkedAt'),
        startedAt: _time(json, 'startedAt'),
        databaseDelay: Duration(
          microseconds: _count(json, 'databaseMicroseconds'),
        ),
        databaseBytes: _count(json, 'databaseBytes'),
        lastBackupAt: _timeOrNull(json, 'lastBackupAt'),
        services: listField(json, 'services', ServiceHealthDto.fromJson),
      );

  /// The server's time when it made this answer, in UTC. The clock of the device
  /// may be wrong, so compare the other times with this one.
  final DateTime checkedAt = checkedAt.toUtc();

  /// When the server started, in UTC.
  final DateTime startedAt = startedAt.toUtc();

  /// When the last backup was made, in UTC, or `null` if the server knows of
  /// none.
  final DateTime? lastBackupAt = lastBackupAt?.toUtc();

  /// Every service that the server can work with, also those that are off.
  final List<ServiceHealthDto> services = List.unmodifiable(services);

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'checkedAt': checkedAt.toIso8601String(),
    'startedAt': startedAt.toIso8601String(),
    'databaseMicroseconds': databaseDelay.inMicroseconds,
    'databaseBytes': databaseBytes,
    'lastBackupAt': lastBackupAt?.toIso8601String(),
    'services': [for (final service in services) service.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is ServerHealthDto &&
      other.checkedAt == checkedAt &&
      other.startedAt == startedAt &&
      other.databaseDelay == databaseDelay &&
      other.databaseBytes == databaseBytes &&
      other.lastBackupAt == lastBackupAt &&
      listEquals(other.services, services);

  @override
  int get hashCode => Object.hash(
    checkedAt,
    startedAt,
    databaseDelay,
    databaseBytes,
    lastBackupAt,
    Object.hashAll(services),
  );

  @override
  String toString() => 'ServerHealthDto(${toJson()})';
}

DateTime _time(Map<String, Object?> json, String key) =>
    _timeOrNull(json, key) ??
    (throw ArgumentError.value(null, key, 'Expected a time in UTC.'));

DateTime? _timeOrNull(Map<String, Object?> json, String key) {
  final text = field<String?>(json, key);
  if (text == null) {
    return null;
  }
  final time = DateTime.tryParse(text);
  return time != null && time.isUtc
      ? time
      : throw ArgumentError.value(text, key, 'Expected a time in UTC.');
}

int _count(Map<String, Object?> json, String key) {
  final count = field<int>(json, key);
  return count >= 0
      ? count
      : throw ArgumentError.value(count, key, 'Expected no less than 0.');
}
