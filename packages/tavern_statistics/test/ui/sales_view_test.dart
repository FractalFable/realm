import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../sample_statistics.dart';
import 'pump_sales.dart';

void main() {
  testWidgets('shows figures and best sellers', (tester) async {
    await pumpSales(tester);
    expect(text(tester, 'sales'), '€1,500.50');
    expect(text(tester, 'orders'), '100');
    expect(text(tester, 'average'), '€15.01');
    expect(text(tester, 'paid'), '€1,400.50');
    expect(find.text('Cash €500.50\nCard €900.00'), findsOneWidget);
    expect(find.text('300 × House lager'), findsOneWidget);
    expect(find.text('12 × Tap water'), findsOneWidget);
  });

  testWidgets('lists what guests got back', (tester) async {
    await pumpSales(
      tester,
      sales: [
        sampleSales(refunds: const {.cash: 1250}),
      ],
    );
    expect(text(tester, 'paid'), '€1,400.50');
    expect(
      find.text('Cash €500.50\nCard €900.00\nGiven back: Cash €12.50'),
      findsOneWidget,
    );
  });

  testWidgets('keeps currencies apart', (tester) async {
    await pumpSales(
      tester,
      sales: [
        sampleSales(),
        sampleSales(currency: 'JPY'),
      ],
    );
    expect(text(tester, 'sales'), '€1,500.50');
    await tester.tap(find.text('JPY'));
    await tester.pumpAndSettle();
    expect(text(tester, 'sales'), '¥150,050');
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpSales(tester);
    expect(text(tester, 'sales'), '1.500,50\u00a0€');
    expect(find.text('300 × Točeno pivo'), findsOneWidget);
  });
}
