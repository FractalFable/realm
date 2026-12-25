import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final noon = DateTime.utc(2030, 1, 1, 12);

OrderDto sampleOrder(
  int number, {
  OrderStatus status = .placed,
  String? note,
  List<LocalizedText> options = const [],
  String? pickupName,
}) => OrderDto(
  id: 'o$number',
  number: number,
  table: pickupName == null
      ? GuestTableDto(name: '$number', zone: 'Terrace')
      : GuestTableDto(name: pickupName, zone: null, isTakeaway: true),
  status: status,
  placedAt: noon,
  lines: [
    OrderLineDto(
      name: LocalizedText(const {'en': 'House lager', 'sl': 'Hišno pivo'}),
      quantity: 2,
      unitPrice: Money(minorUnits: 380, currencyCode: 'EUR'),
      options: options,
    ),
  ],
  note: note,
  total: Money(minorUnits: 760, currencyCode: 'EUR'),
);

TableCallDto sampleCall(int number, {TableCallKind kind = .waiter}) =>
    TableCallDto(
      id: 'c$number',
      kind: kind,
      table: GuestTableDto(name: '$number', zone: null),
      calledAt: noon,
    );

final offline = ApiError(code: .networkError, message: 'Offline.');
