import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final offline = ApiError(code: .networkError, message: 'Offline.');

/// A Friday, 18:00 at the venue.
final now = DateTime.utc(2026, 6, 19, 18);

const tables = [
  ReservationTableDto(
    id: 't1',
    table: GuestTableDto(name: '1', zone: 'Terrace'),
  ),
  ReservationTableDto(
    id: 't2',
    table: GuestTableDto(name: '2', zone: null),
  ),
];

/// A reservation of [name], [after] the time that the clock shows.
ReservationDto sample(
  String name, {
  Duration after = const Duration(hours: 2),
  ReservationStatus status = .requested,
  String? tableId,
  String? note,
  int guests = 4,
  String? email,
  ReservationMessageDto? message,
}) => ReservationDto(
  id: 'id of $name',
  at: now.add(after),
  guests: guests,
  name: name,
  phone: '+15550100123',
  note: note,
  status: status,
  tableId: tableId,
  email: email,
  message: message,
);
