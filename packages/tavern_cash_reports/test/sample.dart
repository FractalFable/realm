import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_cash_reports/tavern_cash_reports.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

Money eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

PersonTakingsDto person(
  String id,
  String? name, {
  int cash = 0,
  int card = 0,
  int cashBack = 0,
  int cardBack = 0,
  String currency = 'EUR',
}) => PersonTakingsDto(
  accountId: id,
  displayName: name,
  payments: 2,
  cash: Money(minorUnits: cash, currencyCode: currency),
  card: Money(minorUnits: card, currencyCode: currency),
  cashBack: Money(minorUnits: cashBack, currencyCode: currency),
  cardBack: Money(minorUnits: cardBack, currencyCode: currency),
);

TakingsDto takings(List<PersonTakingsDto> people, {int lastPaymentId = 9}) =>
    TakingsDto(
      people: people,
      firstAt: DateTime(2030, 1, 2, 16),
      lastAt: DateTime(2030, 1, 2, 23, 30),
      lastPaymentId: lastPaymentId,
    );

final ana = person('ana', 'Ana', cash: 15000, card: 2000);
final boss = person('boss', null, cash: 500);
final own = takings([ana]);
final everyone = takings([ana, boss]);

CashReportDto report(
  int id, {
  CashReportScope scope = .own,
  int float = 10000,
  int counted = 25000,
  String? note,
  TakingsDto? covers,
}) => CashReportDto(
  id: id,
  createdAt: DateTime(2030, 1, 1, 23, id),
  scope: scope,
  accountId: 'ana',
  displayName: 'Ana',
  takings:
      covers ?? takings(scope == .own ? [ana] : [ana, boss], lastPaymentId: id),
  openingFloat: eur(float),
  counted: eur(counted),
  note: note,
);

FakeCashReportRepository sampleRepository() => FakeCashReportRepository(
  open: OpenTakingsDto(own: own, everyone: everyone),
  reports: [report(2, counted: 24950), report(1)],
);

final offline = ApiError(code: .networkError, message: 'Offline.');
final changed = ApiError(code: .conflict, message: 'Changed.');
final refused = ApiError(code: .unauthorized, message: 'No.');
