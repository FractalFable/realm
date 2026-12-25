import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'table_spot_json.dart';

/// A table as admins see it, with the code that its QR card holds.
///
/// Whoever has the code can order to this table, so guests never get this.
@immutable
class const TableDto({
  required final String id,

  /// What staff and guests call it, such as `12`.
  required final String name,

  /// Where it stands, such as `Terrace`, or `null` if the venue has no zones.
  required final String? zone,

  /// Ends the link in the QR code.
  required final TableCode code,

  /// Where it is on the floor plan of its zone, or `null` if it is not there.
  final TableSpot? spot,
}) {
  /// Decodes a [TableDto] from JSON.
  factory TableDto.fromJson(Map<String, Object?> json) => TableDto(
    id: field(json, 'id'),
    name: field(json, 'name'),
    zone: field(json, 'zone'),
    code: TableCode.fromJson(json['code']),
    spot: spotField(json),
  );

  /// Serializes this table to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'zone': ?zone,
    'code': code.toJson(),
    'spot': ?spotJson(spot),
  };

  /// Copies this table with some values replaced.
  TableDto copyWith({String? name, TableCode? code}) => TableDto(
    id: id,
    name: name ?? this.name,
    zone: zone,
    code: code ?? this.code,
    spot: spot,
  );

  @override
  bool operator ==(Object other) =>
      other is TableDto &&
      other.id == id &&
      other.name == name &&
      other.zone == zone &&
      other.code == code &&
      other.spot == spot;

  @override
  int get hashCode => Object.hash(id, name, zone, code, spot);

  /// Without the code, which must not end up in a log.
  @override
  String toString() => 'TableDto($id, $name, $zone)';
}

/// Every table of the venue.
@immutable
class TableListDto(List<TableDto> tables) {
  /// Decodes a [TableListDto] from JSON.
  factory TableListDto.fromJson(Map<String, Object?> json) =>
      TableListDto(listField(json, 'tables', TableDto.fromJson));

  /// In the order to show them: by zone, starting with none, then by name.
  final List<TableDto> tables = List.unmodifiable(tables);

  /// Serializes this list to JSON.
  Map<String, Object?> toJson() => {
    'tables': [for (final table in tables) table.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is TableListDto && listEquals(other.tables, tables);

  @override
  int get hashCode => Object.hashAll(tables);
}

/// Adds a table, or changes the name and zone of one. Its code stays.
@immutable
class const SaveTableRequest({
  /// The table to change, or `null` for a new one.
  required final String? id,
  required final String name,
  required final String? zone,
}) {
  /// Decodes a [SaveTableRequest] from JSON.
  factory SaveTableRequest.fromJson(Map<String, Object?> json) =>
      SaveTableRequest(
        id: field(json, 'id'),
        name: field(json, 'name'),
        zone: field(json, 'zone'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': ?id, 'name': name, 'zone': ?zone};
}

/// Puts tables on the floor plan, or takes them off. Others stay as they are.
@immutable
class SavePlanRequest(Map<String, TableSpot?> spots) {
  /// Decodes a [SavePlanRequest] from JSON.
  factory SavePlanRequest.fromJson(Map<String, Object?> json) =>
      SavePlanRequest(
        Map.fromEntries(
          listField<Map<String, Object?>, MapEntry<String, TableSpot?>>(
            json,
            'tables',
            (table) => MapEntry(field(table, 'id'), spotField(table)),
          ),
        ),
      );

  /// The spot of each table by its ID, or `null` to take it off the plan.
  final Map<String, TableSpot?> spots = Map.unmodifiable(spots);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'tables': [
      for (final MapEntry(key: id, value: spot) in spots.entries)
        {'id': id, 'spot': ?spotJson(spot)},
    ],
  };
}

/// Names one table.
@immutable
class const TableIdRequest(final String id) {
  /// Decodes a [TableIdRequest] from JSON.
  factory TableIdRequest.fromJson(Map<String, Object?> json) =>
      TableIdRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

/// Asks which table a scanned code belongs to.
@immutable
class const FindTableRequest(final TableCode code) {
  /// Decodes a [FindTableRequest] from JSON.
  factory FindTableRequest.fromJson(Map<String, Object?> json) =>
      FindTableRequest(TableCode.fromJson(json['code']));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'code': code.toJson()};
}

/// Where an order has to go: the table where a guest sits, or the guest who
/// collects it.
@immutable
class const GuestTableDto({
  /// What the table is called, or the guest's own name for a takeaway order.
  required final String name,
  required final String? zone,

  /// Whether there is no table, because the guest collects the order. The name
  /// is then for people who work here, and must not go anywhere else.
  final bool isTakeaway = false,
}) {
  /// Decodes a [GuestTableDto] from JSON.
  factory GuestTableDto.fromJson(Map<String, Object?> json) => GuestTableDto(
    name: field(json, 'name'),
    zone: field(json, 'zone'),
    isTakeaway: field<bool?>(json, 'isTakeaway') ?? false,
  );

  /// Serializes this table to JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'zone': ?zone,
    if (isTakeaway) 'isTakeaway': true,
  };

  @override
  bool operator ==(Object other) =>
      other is GuestTableDto &&
      other.name == name &&
      other.zone == zone &&
      other.isTakeaway == isTakeaway;

  @override
  int get hashCode => Object.hash(name, zone, isTakeaway);
}
