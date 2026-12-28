import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_statistics/tavern_statistics.dart';

import '../sample_statistics.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_statistics_$name'));

void main() {
  late FakeStatisticsRepository repository;
  final files = <String, String>{};
  setUp(() {
    repository = FakeStatisticsRepository([sampleSales()]);
    files.clear();
  });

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
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            child: BlocProvider.value(
              value: cubit,
              child: StatisticsScreen(
                clock: () => now,
                saveFile: ({required name, required text, required type}) {
                  files[name] = text;
                  return type == 'text/csv';
                },
              ),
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
    RealmIconButton next() => tester.widget(_key('next_button'));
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
    expect(find.byKey(const ValueKey('realm_toast')), findsOneWidget);
    expect(text(tester, 'paid'), '€1,400.50');
  });

  testWidgets('saves files for the accountant', (tester) async {
    repository
      ..export = sampleExport()
      ..exportErrors.add(offline);
    await pump(tester);
    await tap(tester, _key('export_button'));
    expect(find.text('Dec 28 – Jan 3, 2027'), findsNWidgets(2));
    expect(_key('export_not_over'), findsOneWidget);
    await tap(tester, _key('export_days'));
    expect(text(tester, 'export_notice'), contains('could not reach'));
    expect(files, isEmpty);
    await tap(tester, _key('export_days'));
    const name = 'sales-by-day-2026-12-28-2027-01-03.csv';
    expect(text(tester, 'export_notice'), 'Downloaded: $name');
    expect(files.keys, [name]);
    await tap(tester, _key('export_cashReports'));
    expect(text(tester, 'export_notice'), contains('nothing to download'));
    expect(files.keys, [name]);

    // One at a time, and none once the dialog is closed.
    final slow = Completer<void>();
    repository.delay = slow.future;
    await tester.tap(_key('export_items'));
    await tester.pump();
    expect(tester.widget<RealmTile>(_key('export_days')).isEnabled, isFalse);
    await tester.tap(_key('export_close_button'));
    await tester.pumpAndSettle();
    expect(_key('export_dialog'), findsNothing);
    slow.complete();
    await tester.pumpAndSettle();
    expect(files.keys, [name]);

    repository.delay = null;
    await tap(tester, _key('previous_button'));
    await tap(tester, _key('export_button'));
    expect(_key('export_not_over'), findsNothing);
  });

  testWidgets('shows the sales of the till, but never adds them up', (
    tester,
  ) async {
    await pump(tester);
    expect(_key('from_till'), findsNothing); // The venue has none.
    repository.till = sampleTill();
    await tap(tester, _key('refresh_button'));
    expect(text(tester, 'sales'), '€1,500.50');
    await tap(tester, _key('from_till'));
    expect(_key('sales'), findsNothing);
    expect(text(tester, 'till_sales'), '€2,000.00');
    expect(
      find.text('Through Tavern €1,500.50\nOnly in the till €499.50'),
      findsOneWidget,
    );
    expect(find.text('Notes €1,500.00\nVoucher €500.00'), findsOneWidget);
    expect(text(tester, 'till_receipts'), '125');
    expect(text(tester, 'till_average'), '€16.00');
    expect(text(tester, 'till_days_words'), contains('125 receipts'));
    expect(text(tester, 'till_hours_words'), contains('18:00–19:00'));
    expect(find.text('400.5 × Beer'), findsOneWidget);
    expect(
      text(tester, 'till_status'),
      'Tavern has read all of these days that are over.\n'
      'Last read from the till: Dec 30, 4:05',
    );

    // It stays with the till in other weeks, also if there is nothing.
    repository.till = TillStatisticsDto(isConnected: true);
    await tap(tester, _key('previous_button'));
    expect(find.textContaining('no sales from the till'), findsOneWidget);
    repository.tillErrors.add(offline);
    await tap(tester, _key('previous_button'));
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    await tap(tester, _key('from_tavern'));
    expect(text(tester, 'sales'), '€1,500.50');
  });

  testWidgets('says what is missing from the till, and why', (tester) async {
    repository.till = sampleTill(
      problem: .unavailable,
      unreadDays: [
        for (final day in [28, 29, 31]) DateTime.utc(2026, 12, day),
      ],
      incompleteDays: [DateTime.utc(2026, 12, 30)],
    );
    await pump(tester);
    await tap(tester, _key('from_till'));
    expect(
      text(tester, 'till_status'),
      'The till cannot be reached.\n'
      'Not read from the till yet: Dec 28 – Dec 29, Dec 31\n'
      'The till had nothing or not everything for these days. It was not '
      'ready, or the venue was closed: Dec 30\n'
      'Last read from the till: Dec 30, 4:05',
    );
    // What is too old for the till is nothing to worry about.
    repository.till = sampleTill(
      unreadDays: [
        for (final day in [27, 28]) DateTime.utc(2026, 11, day),
      ],
    );
    await tap(tester, _key('refresh_button'));
    expect(
      text(tester, 'till_status'),
      'Too old to be read from the till, so not here: Nov 27 – Nov 28\n'
      'Last read from the till: Dec 30, 4:05',
    );
    // Nothing may look fine before the first day was read.
    repository.till = TillStatisticsDto(isConnected: true);
    await tap(tester, _key('refresh_button'));
    expect(
      text(tester, 'till_status'),
      'Tavern has not read anything from the till yet.',
    );
    // Today is not over, so there is nothing to say about it.
    repository.till = sampleTill(days: 1);
    await tap(tester, _key('day'));
    expect(
      text(tester, 'till_status'),
      'Last read from the till: Dec 30, 4:05',
    );
    await tap(tester, _key('previous_button'));
    expect(text(tester, 'till_status'), contains('all of these days'));
    await tap(tester, _key('now_button'));
    // Without a key, there are only the sales from before.
    repository.till = TillStatisticsDto(
      isConnected: false,
      currencies: sampleTill().currencies,
    );
    await tap(tester, _key('refresh_button'));
    expect(text(tester, 'till_status'), contains('no key for a till'));
    expect(text(tester, 'till_sales'), '€2,000.00');
  });

  for (final (brightness, seed, size, textScale) in [
    (Brightness.light, 0xFF6B2D5C, const Size(390, 844), 1.0),
    (Brightness.dark, 0xFF6B2D5C, const Size(1280, 800), 1.0),
    (Brightness.light, 0xFFFFD54F, const Size(1280, 800), 1.0),
    (Brightness.dark, 0xFFFFD54F, const Size(320, 640), 2.0),
  ]) {
    testWidgets('is accessible: $brightness, $seed, $size', (tester) async {
      final semantics = tester.ensureSemantics();
      repository.till = sampleTill(problem: .key);
      await pump(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        textScale: textScale,
      );
      for (final part in [
        ...['period', 'sales', 'hours_words'],
        ...['from_till', 'till_status', 'till_sales', 'till_hours_words'],
      ]) {
        if (part == 'from_till') {
          await tap(tester, _key(part));
        }
        await tester.ensureVisible(_key(part));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
      await tap(tester, _key('export_button'));
      await tap(tester, _key('export_items')); // Says that there is nothing.
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      semantics.dispose();
    });
  }

  for (final size in const [Size(320, 568), Size(568, 320)]) {
    testWidgets('the download fits in Slovenian: $size', (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('sl');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await pump(tester, size: size, textScale: 2);
      await tap(tester, _key('export_button'));
      expect(find.text('Prenos za računovodstvo'), findsOneWidget);
      await tap(tester, _key('export_items'));
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
    });
  }
}
