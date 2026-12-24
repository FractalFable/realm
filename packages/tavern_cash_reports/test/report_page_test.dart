import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_cash_reports/src/print/report_page.dart';
import 'package:tavern_cash_reports/src/ui/cash_strings.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'sample.dart';

void main() {
  test('says everything, and escapes it', () {
    final page = cashReportPage(
      report(7, scope: .everyone, counted: 25450, note: '<b>Ice</b>'),
      venueName: 'Fish & Chips',
      strings: .en,
    );
    for (final text in [
      'Fish &amp; Chips',
      'Cash report 7',
      '€100.00', // At the start.
      '€155.00', // Taken.
      '€255.00', // Expected.
      '€254.50', // Counted.
      '-€0.50',
      '€20.00', // By card.
      '>Ana<',
      'Admin without a name',
      '&lt;b&gt;Ice&lt;&#47;b&gt;',
      'Jan 2, 2030, 16:00 – 23:30',
    ]) {
      expect(page, contains(text));
    }
    expect(page, isNot(contains('<b>')));
  });

  test('is in Slovenian, and short for one person', () {
    final page = cashReportPage(
      report(7),
      venueName: 'Example Venue',
      strings: .sl,
    );
    expect(page, contains('lang="sl"'));
    expect(page, contains('Zaključek blagajne 7'));
    expect(page, contains('Se ujema'));
    expect(page, contains('2. 1. 2030, 16:00'));
    expect(page, isNot(contains(CashStrings.sl.person)));
  });

  test('says both days of a night, and what is missing in Slovenian', () {
    final night = TakingsDto(
      people: [ana],
      firstAt: DateTime(2030, 1, 2, 18),
      lastAt: DateTime(2030, 1, 3, 1, 5),
      lastPaymentId: 1,
    );
    expect(
      CashStrings.sl.spanOf(night),
      '2. 1. 2030, 18:00 – 3. 1. 2030, 01:05',
    );
    final page = cashReportPage(
      report(7, counted: 24950),
      venueName: 'Example Venue',
      strings: .sl,
    );
    expect(page, contains(CashStrings.sl.price(eur(-50))));
  });

  test('says whose money it was, also if it was only one person', () {
    final shared = CashReportDto(
      id: 1,
      createdAt: DateTime(2030),
      scope: .everyone,
      accountId: 'boss',
      displayName: null,
      takings: own,
      openingFloat: eur(0),
      counted: eur(15000),
      note: null,
    );
    final page = cashReportPage(shared, venueName: 'Example', strings: .en);
    expect(page, contains('>Ana<'));
  });
}
