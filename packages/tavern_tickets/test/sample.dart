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
  List<LocalizedText> options = const [],
  String? pickupName,
}) => TicketDto(
  orderId: 'o$number',
  number: number,
  station: station,
  table: pickupName == null
      ? GuestTableDto(name: '$number', zone: 'Terrace')
      : GuestTableDto(name: pickupName, zone: null, isTakeaway: true),
  placedAt: noon.subtract(Duration(minutes: minutesAgo)),
  lines: [
    TicketLineDto(
      itemId: 'soup',
      name: LocalizedText(const {'en': 'Soup of the day', 'sl': 'Juha dneva'}),
      quantity: 2,
      hasRecipe: hasRecipe,
      options: options,
    ),
  ],
  note: note,
);

final sampleOptions = [
  LocalizedText(const {'en': 'Extra bread', 'sl': 'Dodaten kruh'}),
  LocalizedText(const {'en': 'Cream', 'sl': 'Smetana'}),
];

final offline = ApiError(code: .networkError, message: 'Offline.');
