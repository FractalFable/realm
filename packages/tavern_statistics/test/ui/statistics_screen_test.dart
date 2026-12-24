import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_statistics/tavern_statistics.dart';

import '../sample_statistics.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_statistics_$name'));

void main() {
  late FakeStatisticsRepository repository;
  setUp(() => repository = FakeStatisticsRepository([sampleSales()]));

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    final cubit = StatisticsCubit(repository, now: now, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            child: BlocProvider.value(
              value: cubit,
              child: StatisticsScreen(clock: () => now),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  String text(WidgetTester tester, String name) {
    final widget = tester.widget<Text>(_key(name));
    return widget.data ?? widget.textSpan!.toPlainText();
  }

  testWidgets('goes to other days, weeks and months', (tester) async {
    await pump(tester);
    IconButton next() => tester.widget(_key('next_button'));
    expect(next().onPressed, isNull);
    expect(_key('now_button'), findsNothing);
    await tap(tester, _key('previous_button'));
    expect(text(tester, 'period'), 'Dec 21 – Dec 27, 2026');
    expect(next().onPressed, isNotNull);
    repository.currencies = [sampleSales(days: 1)];
    await tap(tester, _key('day'));
    expect(text(tester, 'period'), 'Monday, Dec 21, 2026');
    expect(_key('days_words'), findsNothing); // One day is no chart.
    await tap(tester, _key('now_button'));
    // It is after midnight, so this is still the evening before.
    expect(text(tester, 'period'), 'Wednesday, Dec 30, 2026');
    repository.currencies = [sampleSales(days: 31)];
    await tap(tester, _key('month'));
    expect(text(tester, 'period'), 'December 2026');
    expect(repository.requests.last, hasLength(32));
  });

  testWidgets('says when nothing was sold, only paid, or unreachable', (
    tester,
  ) async {
    repository
      ..errors.add(offline)
      ..currencies = [];
    await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, _key('retry_button'));
    expect(find.text('Nothing was sold in this time.'), findsOneWidget);
    repository.currencies = [
      CurrencySalesDto(
        currencyCode: 'EUR',
        days: List.filled(7, .none),
        hours: List.filled(24, .none),
        items: const [],
        payments: sampleSales().payments,
      ),
    ];
    await tap(tester, _key('refresh_button'));
    expect(text(tester, 'average'), '–');
    expect(text(tester, 'paid'), '€1,400.50');
    repository.errors.add(offline);
    await tap(tester, _key('refresh_button'));
    expect(find.byType(SnackBar), findsOneWidget);
    expect(text(tester, 'paid'), '€1,400.50');
  });

  for (final (brightness, seed, size, textScale) in [
    (Brightness.light, 0xFF6B2D5C, const Size(390, 844), 1.0),
    (Brightness.dark, 0xFF6B2D5C, const Size(1280, 800), 1.0),
    (Brightness.light, 0xFFFFD54F, const Size(1280, 800), 1.0),
    (Brightness.dark, 0xFFFFD54F, const Size(320, 640), 2.0),
  ]) {
    testWidgets('is accessible: $brightness, $seed, $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        textScale: textScale,
      );
      for (final part in ['period', 'sales', 'hours_words']) {
        await tester.ensureVisible(_key(part));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
      semantics.dispose();
    });
  }
}
