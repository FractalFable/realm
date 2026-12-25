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
