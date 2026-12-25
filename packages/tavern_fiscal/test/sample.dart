import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// A receipt over 12.50 euros for the bill [id].
FiscalReceiptDto sampleReceipt(
  String id, {
  FiscalStatus status = .stopped,
  FiscalProblem? problem,
  String? detail,
  bool isTakeaway = false,
}) => FiscalReceiptDto(
  billId: id,
  version: 7,
  tableName: 'Terrace $id',
  total: Money(minorUnits: 1250, currencyCode: 'EUR'),
  closedAt: DateTime(2026, 12, 24, 18, 5),
  status: status,
  problem: problem,
  detail: detail,
  isTakeaway: isTakeaway,
);

/// Something about 12.50 euros to correct in the till.
FiscalCorrectionDto sampleCorrection(
  int id,
  FiscalCorrectionKind kind, {
  String? officeCode = 'eor-1',
}) => FiscalCorrectionDto(
  id: id,
  kind: kind,
  billId: '0123456789',
  tableName: 'Terrace $id',
  amount: Money(minorUnits: 1250, currencyCode: 'EUR'),
  createdAt: DateTime(2026, 12, 24, 18, 5),
  officeCode: officeCode,
);

/// A menu with a beer, a wine and a soup.
final sampleMenu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText(const {'en': 'Drinks'}),
      items: [
        for (final (id, en, sl) in const [
          ('beer', 'Beer', 'Pivo'),
          ('wine', 'Wine', 'Vino'),
          ('soup', 'Soup', 'Juha'),
        ])
          MenuItemDto(
            id: id,
            name: LocalizedText({'en': en, 'sl': sl}),
            price: Money(minorUnits: 400, currencyCode: 'EUR'),
          ),
      ],
    ),
  ],
);

/// A till with a few articles, two of which are called wine.
FiscalSetupDto sampleSetup({
  bool isOn = false,
  bool hasMethods = true,
  Map<String, String> articleIds = const {},
  FiscalProblem? problem,
  DateTime? lastSalesDay,
}) => FiscalSetupDto(
  settings: FiscalSettingsDto(
    isOn: isOn,
    cashMethodId: hasMethods ? '1' : null,
    cardMethodId: hasMethods ? '2' : null,
    articleIds: articleIds,
  ),
  articles: [
    if (problem == null)
      for (final (id, name) in const [
        ('10', ' PIVO '),
        ('11', 'Vino'),
        ('12', 'vino'),
        ('13', 'Something else'),
      ])
        TillEntryDto(id: id, name: name),
  ],
  paymentMethods: [
    if (problem == null)
      for (final (id, name) in const [('1', 'Gotovina'), ('2', 'Kartica')])
        TillEntryDto(id: id, name: name),
  ],
  problem: problem,
  lastSalesDay: lastSalesDay,
);
