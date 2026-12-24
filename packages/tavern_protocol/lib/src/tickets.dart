import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'tables.dart';

/// How many of one thing to make.
@immutable
class const TicketLineDto({
  required final LocalizedText name,
  required final int quantity,
}) {
  /// Decodes a [TicketLineDto] from JSON.
  factory TicketLineDto.fromJson(Map<String, Object?> json) => TicketLineDto(
    name: LocalizedText.fromJson(field(json, 'name')),
    quantity: field(json, 'quantity'),
  );

  /// Serializes this line to JSON.
  Map<String, Object?> toJson() => {
    'name': name.toJson(),
    'quantity': quantity,
  };

  @override
  bool operator ==(Object other) =>
      other is TicketLineDto &&
      other.name == name &&
      other.quantity == quantity;

  @override
  int get hashCode => Object.hash(name, quantity);
}

/// The part of an order that one station still has to make.
@immutable
class TicketDto({
  required final String orderId,

  /// The number of the order.
  required final int number,
  required final PrepStation station,

  /// Where it has to go.
  required final GuestTableDto table,
  required final DateTime placedAt,
  required List<TicketLineDto> lines,

  /// What the guest wrote about the whole order, or `null`.
  required final String? note,
}) {
  /// Decodes a [TicketDto] from JSON.
  factory TicketDto.fromJson(Map<String, Object?> json) => TicketDto(
    orderId: field(json, 'orderId'),
    number: field(json, 'number'),
    station: PrepStation.fromName(field(json, 'station')),
    table: GuestTableDto.fromJson(field(json, 'table')),
    placedAt:
        DateTime.tryParse(field(json, 'placedAt')) ??
        (throw ArgumentError.value(
          json['placedAt'],
          'placedAt',
          'Expected a time.',
        )),
    lines: listField(json, 'lines', TicketLineDto.fromJson),
    note: field(json, 'note'),
  );

  /// In the order in which the guest saw them.
  final List<TicketLineDto> lines = List.unmodifiable(lines);

  /// Serializes this ticket to JSON.
  Map<String, Object?> toJson() => {
    'orderId': orderId,
    'number': number,
    'station': station.name,
    'table': table.toJson(),
    'placedAt': placedAt.toUtc().toIso8601String(),
    'lines': [for (final line in lines) line.toJson()],
    'note': ?note,
  };

  @override
  bool operator ==(Object other) =>
      other is TicketDto &&
      other.orderId == orderId &&
      other.number == number &&
      other.station == station &&
      other.table == table &&
      other.placedAt.isAtSameMomentAs(placedAt) &&
      listEquals(other.lines, lines) &&
      other.note == note;

  @override
  int get hashCode => Object.hash(orderId, station, Object.hashAll(lines));

  @override
  String toString() => 'TicketDto(#$number, ${station.name})';
}

/// What every station still has to make.
@immutable
class TicketListDto(List<TicketDto> tickets) {
  /// Decodes a [TicketListDto] from JSON.
  factory TicketListDto.fromJson(Map<String, Object?> json) =>
      TicketListDto(listField(json, 'tickets', TicketDto.fromJson));

  /// The one that has waited longest comes first.
  final List<TicketDto> tickets = List.unmodifiable(tickets);

  /// Serializes this list to JSON.
  Map<String, Object?> toJson() => {
    'tickets': [for (final ticket in tickets) ticket.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is TicketListDto && listEquals(other.tickets, tickets);

  @override
  int get hashCode => Object.hashAll(tickets);
}

/// Says that a station has made its part of an order.
@immutable
class const FinishTicketRequest(
  final String orderId, {
  required final PrepStation station,
}) {
  /// Decodes a [FinishTicketRequest] from JSON.
  factory FinishTicketRequest.fromJson(Map<String, Object?> json) =>
      FinishTicketRequest(
        field(json, 'orderId'),
        station: PrepStation.fromName(field(json, 'station')),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'orderId': orderId,
    'station': station.name,
  };
}
