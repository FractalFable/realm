import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

MenuItemDto sampleItem(String id, int cents, {String? sl}) => MenuItemDto(
  id: id,
  name: LocalizedText({'en': id, 'sl': ?sl}),
  price: Money(minorUnits: cents, currencyCode: 'EUR'),
);

final lager = sampleItem('Lager', 380, sl: 'Pivo');
final soup = sampleItem('Soup', 450, sl: 'Juha');

MenuDto sampleMenu(List<MenuItemDto> items) => MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'all',
      name: LocalizedText(const {'en': 'All'}),
      items: items,
    ),
  ],
);

final code = TableCode(value: 'code-of-the-table');
final offline = ApiError(code: .networkError, message: 'Offline.');
final menuChanged = ApiError(code: .conflict, message: 'Changed.');

/// A bill of 3.80 with [due] cents left to pay, or more if that is more.
GuestBillDto bill(int due, [OnlinePaymentStatus? payment]) => GuestBillDto(
  total: Money(minorUnits: due > 380 ? due : 380, currencyCode: 'EUR'),
  due: Money(minorUnits: due, currencyCode: 'EUR'),
  onlinePayment: payment,
);
