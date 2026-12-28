import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_statistics/src/files/accountant_files.dart';
import 'package:tavern_statistics/src/ui/export_strings.dart';
import 'package:tavern_statistics/tavern_statistics.dart';

import '../sample_statistics.dart';

void main() {
  final week = SalesPeriod(.week, DateTime.utc(2026, 12, 28));
  AccountantFiles files(ExportStrings strings, {DateTime? today}) =>
      AccountantFiles(
        strings: strings,
        period: week,
        today: today ?? DateTime.utc(2026, 12, 30),
      );
  final english = files(.en);
  final slovenian = files(.sl);

  /// The rows below the header.
  List<String> rows(String? file) =>
      file!.trimRight().split('\r\n').skip(1).toList();

  test('writes each day until today, also those without sales', () {
    expect(
      english.salesByDay(sampleExport())!.split('\r\n').first,
      [
        ...['\ufeffDate', 'Currency', 'Orders', 'Sales'],
        ...['Paid in cash', 'Paid by card', 'Paid online', 'Paid in total'],
        ...['Given back in cash', 'Given back by card', 'Given back online'],
        ...['Given back in total', 'Paid minus given back'],
      ].join(','),
    );
    const zeros = '0,0.00,0.00,0.00,0.00,0.00,0.00,0.00,0.00,0.00,0.00';
    expect(rows(english.salesByDay(sampleExport())), [
      [
        ...['2026-12-28', 'EUR', '9', '120.50'],
        ...['50.50', '0.00', '10.00', '60.50'],
        ...['61.00', '0.00', '0.00', '61.00', '-0.50'],
      ].join(','),
      '2026-12-29,EUR,$zeros',
      '2026-12-30,EUR,$zeros',
    ]);
    expect(
      rows(slovenian.salesByDay(sampleExport())).first,
      '2026-12-28;EUR;9;120,50;50,50;0,00;10,00;60,50;61,00;0,00;0,00;61,00;'
      '-0,50',
    );
    // A wrong clock on this device hides no money.
    final late = files(.en, today: DateTime.utc(2026, 12, 20));
    expect(rows(late.salesByDay(sampleExport())), hasLength(1));
  });

  test('writes items, and never as a formula', () {
    expect(rows(english.itemsSold(sampleExport())), [
      'House lager; 0.5 l,300,1140.00,EUR',
      "'=1+1,1,0.05,EUR",
    ]);
    expect(rows(slovenian.itemsSold(sampleExport())), [
      '"House lager; 0.5 l";300;1140,00;EUR',
      "'=1+1;1;0,05;EUR",
    ]);
  });

  test('writes cash reports, the oldest first', () {
    final export = CashReportsDto(reports: sampleReports(), hasMore: false);
    final file = english.cashReports(export);
    expect(rows(file), [
      [
        ...['7', '2026-12-28 01:05', 'Ana Žagar', 'Own payments'],
        ...['2026-12-27 18:00', '2026-12-27 23:59', '3', 'EUR'],
        ...['100.00', '15.00', '2.00', '115.00', '114.50', '-0.50'],
        ...['-8.00', '9.00', '"\'-0.50, ""ice"""'],
      ].join(','),
      [
        ...['8', '2026-12-29 01:05', 'Admin without a name'],
        ...['Everyone together', '2026-12-28 18:00', '2026-12-28 23:59'],
        ...['3', 'EUR', '100.00', '15.00', '2.00', '115.00', '115.00', '0.00'],
        ...['-8.00', '9.00', ''],
      ].join(','),
    ]);
    expect(
      file!.split('\r\n').first.split(','),
      containsAllInOrder(['\ufeffReport', 'There should be', 'Difference']),
    );
  });

  test('writes no file without rows', () {
    final nothing = SalesExportDto(const []);
    expect(english.salesByDay(nothing), isNull);
    expect(english.itemsSold(nothing), isNull);
    expect(
      english.cashReports(CashReportsDto(reports: const [], hasMore: false)),
      isNull,
    );
  });

  test('names a file after its days', () {
    expect(
      slovenian.nameOf(.cashReports),
      'zakljucki-blagajne-2026-12-28-2027-01-03.csv',
    );
    final day = AccountantFiles(
      strings: .en,
      period: SalesPeriod(.day, DateTime.utc(2026, 12, 28)),
      today: DateTime.utc(2026, 12, 30),
    );
    expect(day.nameOf(.items), 'items-sold-2026-12-28.csv');
  });
}
