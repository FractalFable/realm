import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// After midnight, so it still belongs to Wednesday evening.
final now = DateTime(2026, 12, 31, 1, 30);

final offline = ApiError(code: .networkError, message: 'Offline.');

SalesDto _sold(int amount, int orders) =>
    SalesDto(amount: amount, orders: orders);

/// Sales on the Monday and Wednesday of one week.
CurrencySalesDto sampleSales({
  int days = 7,
  String currency = 'EUR',
  Map<PaymentMethod, int> refunds = const {},
}) => CurrencySalesDto(
  currencyCode: currency,
  days: [
    for (var i = 0; i < days; i++)
      switch (i) {
        0 => _sold(12050, 9),
        2 => _sold(138000, 91),
        _ => .none,
      },
  ],
  hours: [
    for (var i = 0; i < 24; i++)
      switch (i) {
        13 => _sold(100050, 60),
        19 => _sold(50000, 40),
        _ => .none,
      },
  ],
  items: [
    for (final (id, en, sl, quantity, amount) in [
      ('lager', 'House lager', 'Točeno pivo', 300, 114000),
      ('soup', 'Soup of the day', 'Dnevna juha', 60, 36050),
      ('water', 'Tap water', 'Voda', 12, 0),
    ])
      ItemSalesDto(
        itemId: id,
        name: LocalizedText({'en': en, 'sl': sl}),
        quantity: quantity,
        amount: amount,
      ),
  ],
  payments: const {.cash: 50050, .card: 90000},
  refunds: refunds,
);

/// What the accountant gets for the Monday to Wednesday of the same week.
SalesExportDto sampleExport({int days = 7}) => SalesExportDto([
  CurrencySalesExportDto(
    currencyCode: 'EUR',
    days: [
      for (var i = 0; i < days; i++)
        if (i == 0)
          DaySalesDto(
            sales: _sold(12050, 9),
            payments: const {.cash: 5050, .online: 1000},
            refunds: const {.cash: 6100},
          )
        else
          DaySalesDto(sales: .none, payments: const {}, refunds: const {}),
    ],
    items: [
      for (final (id, name, quantity, amount) in [
        ('lager', 'House lager; 0.5 l', 300, 114000),
        ('odd', '=1+1', 1, 5),
      ])
        ItemSalesDto(
          itemId: id,
          name: LocalizedText({'en': name}),
          quantity: quantity,
          amount: amount,
        ),
    ],
  ),
]);

/// Two counts, the newest first. In the first one, some cash was missing.
List<CashReportDto> sampleReports() {
  Money euros(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');
  return [
    for (final (id, name, missing, note) in [
      (8, null, 0, null),
      (7, 'Ana Žagar', 50, '-0.50, "ice"'),
    ])
      CashReportDto(
        id: id,
        createdAt: DateTime(2026, 12, 21 + id, 1, 5),
        scope: id == 8 ? .everyone : .own,
        accountId: 'a$id',
        displayName: name,
        takings: TakingsDto(
          people: [
            PersonTakingsDto(
              accountId: 'a$id',
              displayName: name,
              payments: 3,
              cash: euros(1500),
              card: euros(-800),
              cashBack: euros(200),
              cardBack: euros(900),
            ),
          ],
          firstAt: DateTime(2026, 12, 20 + id, 18),
          lastAt: DateTime(2026, 12, 20 + id, 23, 59),
          lastPaymentId: id,
        ),
        openingFloat: euros(10000),
        counted: euros(11500 - missing),
        note: note,
      ),
  ];
}

/// What the till sold in the same week: more than Tavern knows.
TillStatisticsDto sampleTill({
  int days = 7,
  ServiceProblem? problem,
  List<DateTime> unreadDays = const [],
  List<DateTime> incompleteDays = const [],
}) => TillStatisticsDto(
  isConnected: true,
  problem: problem,
  readAt: DateTime(2026, 12, 30, 4, 5),
  unreadDays: unreadDays,
  incompleteDays: incompleteDays,
  currencies: [
    TillSalesDto(
      currencyCode: 'EUR',
      days: [
        for (var i = 0; i < days; i++)
          if (i == 0) _sold(200000, 125) else .none,
      ],
      hours: [
        for (var i = 0; i < 24; i++)
          if (i == 18) _sold(200000, 125) else .none,
      ],
      articles: const [
        TillArticleSalesDto(
          articleId: '42',
          name: 'Beer',
          thousandths: 400500,
          amount: 180000,
        ),
        TillArticleSalesDto(
          articleId: '7',
          name: 'Credit',
          thousandths: -1000,
          amount: -500,
        ),
      ],
      payments: const [
        TillPaymentsDto(name: 'Notes', amount: 150000),
        TillPaymentsDto(name: 'Voucher', amount: 50000),
      ],
      inTavern: _sold(150050, 100),
    ),
  ],
);
