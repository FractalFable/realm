import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_statistics/src/ui/sales_chart.dart';

import '../sample_statistics.dart';
import 'pump_sales.dart';

void main() {
  testWidgets('a chart names its best column', (tester) async {
    await pumpSales(tester);
    expect(
      text(tester, 'days_words'),
      '€1,380.00  Best: Wednesday, Dec 30 · 91 orders',
    );
    expect(
      text(tester, 'hours_words'),
      '€1,000.50  Best: 18:00–19:00 · 60 orders',
    );
    expect(find.text('€2,000'), findsNWidgets(2)); // The top of both charts.
  });

  testWidgets('a chart tells about the column that is touched', (tester) async {
    await pumpSales(tester);
    final chart = part('days_chart');
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getTopLeft(chart) + const Offset(3, 80));
    await tester.pumpAndSettle();
    expect(text(tester, 'days_words'), '€120.50  Monday, Dec 28 · 9 orders');
    await tester.dragFrom(
      tester.getTopLeft(chart) + const Offset(3, 80),
      const Offset(1000, 0),
    );
    await tester.pumpAndSettle();
    expect(text(tester, 'days_words'), '€0.00  Sunday, Jan 3 · 0 orders');
  });

  testWidgets('a chart is also a table', (tester) async {
    await pumpSales(tester);
    await tester.tap(part('hours_table_button'));
    await tester.pumpAndSettle();
    expect(part('hours_chart'), findsNothing);
    expect(find.text('18:00–19:00'), findsOneWidget);
    expect(find.text('0:00–1:00'), findsOneWidget);
    expect(find.text('5:00–6:00'), findsNothing); // Nothing sold.
    await tester.tap(part('hours_table_button'));
    await tester.pumpAndSettle();
    expect(part('hours_chart'), findsOneWidget);
  });

  testWidgets('nothing runs together on a small phone with large text', (
    tester,
  ) async {
    await pumpSales(tester, size: const Size(320, 6000), textScale: 2);
    for (final (chart, ticks) in [
      ('days', ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']),
      ('hours', ['5:00', '9:00', '13:00', '17:00', '21:00', '1:00']),
    ]) {
      final shown = [
        for (final tick in ticks)
          for (final element
              in find
                  .descendant(
                    of: part('${chart}_chart'),
                    matching: find.text(tick),
                  )
                  .evaluate())
            element.renderObject! as RenderParagraph,
      ];
      expect(shown, isNotEmpty);
      var end = double.negativeInfinity;
      for (final text in shown) {
        final left = text.localToGlobal(Offset.zero).dx;
        expect(left, greaterThanOrEqualTo(end), reason: chart);
        expect(text.size.width, greaterThanOrEqualTo(text.textSize.width));
        expect(text.didExceedMaxLines, isFalse);
        end = left + text.size.width;
      }
      await tester.tap(part('${chart}_table_button'));
      await tester.pumpAndSettle(); // An overflow fails the test.
    }
  });

  testWidgets('without sales there is nothing to chart', (tester) async {
    await pumpSales(
      tester,
      sales: [
        CurrencySalesDto(
          currencyCode: 'EUR',
          days: List.filled(7, .none),
          hours: List.filled(24, .none),
          items: const [],
          payments: const {.cash: 100},
        ),
      ],
    );
    expect(find.text('Nothing was sold in this time.'), findsOneWidget);
    expect(find.text('Cash €1.00'), findsOneWidget);
    expect(part('days_words'), findsNothing);
    expect(part('hours_words'), findsNothing);
  });

  testWidgets('a high axis has short amounts', (tester) async {
    await pumpSales(tester, sales: [sampleSales(currency: 'JPY')]);
    expect(find.text('¥200K'), findsWidgets);
  });

  test('the axis ends at a round amount', () {
    for (final (highest, half) in [
      (0, 1),
      (2, 1),
      (3, 2),
      (380, 200),
      (400, 200),
      (401, 500),
      (138000, 100000),
    ]) {
      expect(halfAxis(highest), half, reason: '$highest');
    }
  });
}
