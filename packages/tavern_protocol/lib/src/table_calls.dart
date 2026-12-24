import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'tables.dart';

/// Calls the staff to a guest's table.
@immutable
class const CallStaffRequest({
  /// From the QR code on the table.
  required final TableCode tableCode,
  required final TableCallKind kind,
}) {
  /// Decodes a [CallStaffRequest] from JSON.
  factory CallStaffRequest.fromJson(Map<String, Object?> json) =>
      CallStaffRequest(
        tableCode: TableCode.fromJson(json['tableCode']),
        kind: TableCallKind.fromName(field(json, 'kind')),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'tableCode': tableCode.toJson(),
    'kind': kind.name,
  };
}

/// Asks which calls from a guest's table are still open.
@immutable
class const MyTableCallsRequest(final TableCode tableCode) {
  /// Decodes a [MyTableCallsRequest] from JSON.
  factory MyTableCallsRequest.fromJson(Map<String, Object?> json) =>
      MyTableCallsRequest(TableCode.fromJson(json['tableCode']));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'tableCode': tableCode.toJson()};
}

/// What one table has called for, and nobody has finished yet.
@immutable
class MyTableCallsDto(Iterable<TableCallKind> kinds) {
  /// Decodes a [MyTableCallsDto] from JSON.
  factory MyTableCallsDto.fromJson(Map<String, Object?> json) =>
      MyTableCallsDto(listField(json, 'kinds', TableCallKind.fromName));

  /// Each kind once, because a table has at most one open call of each.
  final Set<TableCallKind> kinds = Set.unmodifiable(kinds);

  /// Serializes these calls to JSON.
  Map<String, Object?> toJson() => {
    'kinds': [for (final kind in kinds) kind.name],
  };

  @override
  bool operator ==(Object other) =>
      other is MyTableCallsDto &&
      other.kinds.length == kinds.length &&
      other.kinds.containsAll(kinds);

  @override
  int get hashCode => Object.hashAllUnordered(kinds);
}

/// An open call, as staff see it.
@immutable
class const TableCallDto({
  required final String id,
  required final TableCallKind kind,

  /// The table as it is called now.
  required final GuestTableDto table,
  required final DateTime calledAt,
}) {
  /// Decodes a [TableCallDto] from JSON.
  factory TableCallDto.fromJson(Map<String, Object?> json) => TableCallDto(
    id: field(json, 'id'),
    kind: TableCallKind.fromName(field(json, 'kind')),
    table: GuestTableDto.fromJson(field(json, 'table')),
    calledAt:
        DateTime.tryParse(field(json, 'calledAt')) ??
        (throw ArgumentError.value(
          json['calledAt'],
          'calledAt',
          'Expected a time.',
        )),
  );

  /// Serializes this call to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'table': table.toJson(),
    'calledAt': calledAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is TableCallDto &&
      other.id == id &&
      other.kind == kind &&
      other.table == table &&
      other.calledAt.isAtSameMomentAs(calledAt);

  @override
  int get hashCode => Object.hash(id, kind, table);
}

/// Every open call of the venue.
@immutable
class TableCallListDto(List<TableCallDto> calls) {
  /// Decodes a [TableCallListDto] from JSON.
  factory TableCallListDto.fromJson(Map<String, Object?> json) =>
      TableCallListDto(listField(json, 'calls', TableCallDto.fromJson));

  /// Oldest first.
  final List<TableCallDto> calls = List.unmodifiable(calls);

  /// Serializes this list to JSON.
  Map<String, Object?> toJson() => {
    'calls': [for (final call in calls) call.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is TableCallListDto && listEquals(other.calls, calls);

  @override
  int get hashCode => Object.hashAll(calls);
}

/// Says that somebody has looked after a call.
@immutable
class const FinishTableCallRequest(final String id) {
  /// Decodes a [FinishTableCallRequest] from JSON.
  factory FinishTableCallRequest.fromJson(Map<String, Object?> json) =>
      FinishTableCallRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}
