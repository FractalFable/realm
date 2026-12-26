import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_statistics/src/ui/sales_view.dart';
import 'package:tavern_statistics/tavern_statistics.dart';

import '../sample_statistics.dart';

/// Finds a part of the statistics.
Finder part(String name) => find.byKey(ValueKey('tavern_statistics_$name'));

/// Shows [sales] of the week in the samples.
Future<void> pumpSales(
  WidgetTester tester, {
  List<CurrencySalesDto>? sales,
  Size size = const Size(1000, 2000),
  double textScale = 1,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RealmApp(
      title: 'Example Realm',
      branding: AppBranding(
        name: 'Example Venue',
        primaryColorArgb: 0xFF6B2D5C,
      ),
      home: RealmPage(
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          child: SingleChildScrollView(
            child: SalesView(
              period: SalesPeriod(.week, SalesPeriod.dayOf(now)),
              statistics: SalesStatisticsDto(sales ?? [sampleSales()]),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The words in a part of the statistics.
String text(WidgetTester tester, String name) {
  final widget = tester.widget<Text>(part(name));
  return widget.data ?? widget.textSpan!.toPlainText();
}
