import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_stock/tavern_stock.dart';

final offline = ApiError(code: .networkError, message: 'Offline.');
final refusal = ApiError(code: .forbidden, message: 'No.');

StockItemDto keg(
  String id, {
  String name = 'Lager keg',
  int inStock = 3,
  int openMl = 34520,
}) => StockItemDto(
  id: id,
  name: name,
  containerMl: 50000,
  level: StockLevel(inStock: inStock, openMl: openMl),
  lowAt: 1,
  uses: const [StockUseDto(itemId: 'lager', amount: 500)],
);

StockItemDto bottles(String id, {String name = 'Cola', int inStock = 48}) =>
    StockItemDto(
      id: id,
      name: name,
      containerMl: null,
      level: StockLevel(inStock: inStock),
      lowAt: 12,
      uses: const [StockUseDto(itemId: 'cola', amount: 1)],
    );

FakeStockRepository sampleRepository() => FakeStockRepository(
  items: [
    bottles('cola'),
    keg('lager'),
    keg('stout', name: 'Stout keg', inStock: 2, openMl: -300),
    bottles('tonic', name: 'Tonic', inStock: 5),
    bottles('water', name: 'Water', inStock: -2),
  ],
  menu: MenuDto(
    categories: [
      MenuCategoryDto(
        id: 'drinks',
        name: LocalizedText(const {'en': 'Drinks', 'sl': 'Pijača'}),
        items: [
          for (final (id, name) in [
            ('lager', 'Lager'),
            ('small-lager', 'Small lager'),
            ('cola', 'Cola'),
          ])
            MenuItemDto(
              id: id,
              name: LocalizedText({'en': name}),
              price: Money(minorUnits: 300, currencyCode: 'EUR'),
            ),
        ],
      ),
    ],
  ),
);
