import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final offline = ApiError(code: .networkError, message: 'Offline.');

SongRequestDto sample(
  String title, {
  String? artist,
  SongRequestStatus status = .waiting,
}) => SongRequestDto(
  id: 'id of $title',
  song: SongDto(title: title, artist: artist),
  status: status,
  table: const GuestTableDto(name: '12', zone: 'Terrace'),
  requestedAt: DateTime(2026, 6, 17, 20, 15),
);
