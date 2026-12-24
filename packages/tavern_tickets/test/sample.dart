import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final noon = DateTime.utc(2030, 1, 1, 12);

TicketDto sampleTicket(
  int number, {
  PrepStation station = .kitchen,
  int minutesAgo = 5,
  String? note,
  bool hasRecipe = false,
}) => TicketDto(
  orderId: 'o$number',
  number: number,
  station: station,
  table: GuestTableDto(name: '$number', zone: 'Terrace'),
  placedAt: noon.subtract(Duration(minutes: minutesAgo)),
  lines: [
    TicketLineDto(
      itemId: 'soup',
      name: LocalizedText(const {'en': 'Soup of the day', 'sl': 'Juha dneva'}),
      quantity: 2,
      hasRecipe: hasRecipe,
    ),
  ],
  note: note,
);

final offline = ApiError(code: .networkError, message: 'Offline.');
