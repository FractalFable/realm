import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

final _ana = PersonTakingsDto(
  accountId: 'ana',
  displayName: 'Ana',
  payments: 3,
  cash: _eur(4200),
  card: _eur(1000),
);
final _admin = PersonTakingsDto(
  accountId: 'boss',
  displayName: null,
  payments: 1,
  cash: _eur(-300),
  card: _eur(550),
  cashBack: _eur(300),
  cardBack: _eur(20),
);
final _takings = TakingsDto(
  people: [_ana, _admin],
  firstAt: DateTime.utc(2030, 1, 2, 16),
  lastAt: DateTime.utc(2030, 1, 2, 23, 30),
  lastPaymentId: 41,
);
final _report = CashReportDto(
  id: 7,
  createdAt: DateTime.utc(2030, 1, 3),
  scope: .everyone,
  accountId: 'ana',
  displayName: 'Ana',
  takings: _takings,
  openingFloat: _eur(10000),
  counted: _eur(14150),
  note: 'Paid for ice',
);
final _save = SaveCashReportRequest(
  scope: .own,
  lastPaymentId: 41,
  payments: 3,
  cash: _eur(4200),
  card: _eur(1000),
  openingFloat: _eur(10000),
  counted: _eur(14200),
  note: null,
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('adds up what people took, and what is missing', () {
    expect((_takings.cash, _takings.card), (_eur(3900), _eur(1550)));
    expect((_takings.cashBack, _takings.cardBack), (_eur(300), _eur(20)));
    expect(_takings.payments, 4);
    expect(_report.expected, _eur(13900));
    expect(_report.difference, _eur(250));
  });

  test('open takings survive the trip', () {
    final own = TakingsDto(
      people: [_ana],
      firstAt: _takings.firstAt,
      lastAt: _takings.lastAt,
      lastPaymentId: 40,
    );
    for (final open in [
      const OpenTakingsDto(own: null, everyone: null),
      OpenTakingsDto(own: null, everyone: _takings),
      OpenTakingsDto(own: own, everyone: _takings),
    ]) {
      final sent = getOpenTakings.decodeResponse(_wire(open.toJson()));
      expect(sent, open);
      expect(sent.hashCode, open.hashCode);
      expect(sent.of(.own), open.own);
      expect(sent.of(.everyone), open.everyone);
    }
  });

  test('reports survive the trip', () {
    final reports = CashReportsDto(reports: [_report], hasMore: true);
    final sent = getCashReports.decodeResponse(_wire(reports.toJson()));
    expect(sent, reports);
    expect(sent.hashCode, reports.hashCode);
    expect(saveCashReport.decodeResponse(_wire(_report.toJson())), _report);
  });

  test('requests survive the trip', () {
    final sent = saveCashReport.decodeRequest(_wire(_save.toJson()));
    expect(sent.toJson(), _save.toJson());
    // An older app does not say how many payments there were.
    final old = _wire(_save.toJson())..remove('payments');
    expect(saveCashReport.decodeRequest(old).payments, isNull);
    for (final before in [null, 7]) {
      final request = CashReportsRequest(before: before);
      final asked = getCashReports.decodeRequest(_wire(request.toJson()));
      expect(asked.before, before);
    }
  });

  test('damaged data names the field', () {
    for (final (field, value) in [
      ('id', '7'),
      ('createdAt', 'soon'),
      ('scope', 'some'),
      ('takings', null),
      ('openingFloat', _eur(-1).toJson()),
      ('counted', Money(minorUnits: 1, currencyCode: 'USD').toJson()),
    ]) {
      expect(
        () => CashReportDto.fromJson({..._report.toJson(), field: value}),
        _refuses(field),
      );
    }
    for (final (field, value) in [
      ('payments', -1),
      ('cash', _eur(-100000000000001).toJson()),
      ('cashBack', _eur(-1).toJson()),
      ('cardBack', _eur(-1).toJson()),
      ('cardBack', Money(minorUnits: 1, currencyCode: 'USD').toJson()),
      ('card', Money(minorUnits: 1, currencyCode: 'USD').toJson()),
    ]) {
      expect(
        () => PersonTakingsDto.fromJson({..._ana.toJson(), field: value}),
        _refuses(field),
      );
    }
    expect(
      () => TakingsDto.fromJson({..._takings.toJson(), 'lastPaymentId': null}),
      _refuses('lastPaymentId'),
    );
    expect(
      () => TakingsDto.fromJson({..._takings.toJson(), 'people': <Object>[]}),
      _refuses('people'),
    );
  });

  test('an older server does not say what was given back', () {
    final old = _wire(_ana.toJson())
      ..remove('cashBack')
      ..remove('cardBack');
    expect(PersonTakingsDto.fromJson(old), _ana);
  });

  test('a count is in one currency and never negative', () {
    // More can go back than comes in.
    final less = {..._save.toJson(), 'cash': _eur(-1).toJson()};
    expect(SaveCashReportRequest.fromJson(less).cash, _eur(-1));
    for (final field in ['openingFloat', 'counted']) {
      expect(
        () => SaveCashReportRequest.fromJson({
          ..._save.toJson(),
          field: _eur(-1).toJson(),
        }),
        _refuses(field),
      );
    }
    expect(
      () => SaveCashReportRequest.fromJson({
        ..._save.toJson(),
        'counted': Money(minorUnits: 1, currencyCode: 'USD').toJson(),
      }),
      _refuses('counted'),
    );
  });
}
