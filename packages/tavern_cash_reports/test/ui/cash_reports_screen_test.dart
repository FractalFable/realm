import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_cash_reports/src/ui/cash_strings.dart';
import 'package:tavern_cash_reports/tavern_cash_reports.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_cash_$name'));

void main() {
  late FakeCashReportRepository repository;
  late List<String> printed;
  late bool canPrint;
  setUp(() {
    repository = sampleRepository();
    printed = [];
    canPrint = true;
  });

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = CashReportsCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: CashReportsScreen(
              ownId: 'ana',
              venueName: 'Example Venue',
              onPrint: (page) {
                printed.add(page);
                return canPrint;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String name, String text) async {
    await tester.enterText(_key(name), text);
    await tester.pumpAndSettle();
  }

  String text(WidgetTester tester, String name) =>
      tester.widget<Text>(_key(name)).data!;

  testWidgets('counts, sees what is missing, and prints', (tester) async {
    await pump(tester);
    expect(text(tester, 'open_cash'), '€150.00');
    expect(text(tester, 'open_card'), '€20.00');
    await tap(tester, 'count_button');
    // The change is as it was last time.
    expect(text(tester, 'expected'), '€250.00');
    expect(text(tester, 'difference'), '–');
    await tap(tester, 'save_button');
    expect(find.text('Such as 100 or 85.50'), findsOneWidget);
    await type(tester, 'float_field', '80');
    await type(tester, 'counted_field', '229,50');
    expect(text(tester, 'expected'), '€230.00');
    expect(text(tester, 'difference'), '-€0.50');
    await type(tester, 'note_field', ' Ice ');
    await tap(tester, 'save_button');
    expect(_key('count_dialog'), findsNothing);
    final saved = repository.reports.first;
    expect(
      (saved.openingFloat, saved.counted, saved.note),
      (eur(8000), eur(22950), 'Ice'),
    );
    // It opens the report, to print it.
    expect(text(tester, 'report_difference'), '-€0.50');
    await tap(tester, 'print_button');
    expect(printed.single, contains('Cash report 3'));
    canPrint = false;
    await tap(tester, 'print_button');
    expect(find.textContaining('Allow pop-ups'), findsOneWidget);
    await tap(tester, 'close_button');
    // What others took still waits.
    expect(text(tester, 'open_cash'), '€5.00');
    expect(_key('report_3'), findsOneWidget);
  });

  testWidgets('says what went back, also if it was more', (tester) async {
    repository.open = OpenTakingsDto(
      own: takings([person('ana', 'Ana', cash: -500, cashBack: 1500)]),
      everyone: everyone,
    );
    const label = 'Cash given back (already taken off)';
    await pump(tester);
    expect(text(tester, 'open_cash'), '-€5.00');
    expect(find.text(label), findsOneWidget);
    expect(find.text('€15.00'), findsOneWidget);
    expect(find.textContaining('Given back by card'), findsNothing);
    await tap(tester, 'count_button');
    expect(text(tester, 'expected'), '€95.00');
    expect(find.text(label), findsNWidgets(2)); // Here and behind it.
    await type(tester, 'counted_field', '95');
    await tap(tester, 'save_button');
    expect(text(tester, 'report_difference'), 'It matches');
    expect(repository.reports.first.takings.cashBack, eur(1500));
    expect(find.text(label), findsOneWidget);
    await tap(tester, 'close_button');

    repository.open = OpenTakingsDto(
      own: null,
      everyone: takings([person('boss', null, cash: -500, cashBack: 1500)]),
    );
    await tap(tester, 'refresh_button');
    expect(find.textContaining('$label: €15.00'), findsOneWidget);
  });

  testWidgets('nobody can type while it saves', (tester) async {
    await pump(tester);
    await tap(tester, 'count_button');
    await type(tester, 'counted_field', '229.50');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(_key('save_button'));
    await tester.pump();
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText),
    )) {
      expect(field.focusNode.canRequestFocus, isFalse);
    }
    answer.complete();
    await tester.pumpAndSettle();
    expect(_key('count_dialog'), findsNothing);
  });

  testWidgets('counts notes and coins', (tester) async {
    await pump(tester);
    await tap(tester, 'count_button');
    // Only looking at the pieces keeps the total.
    await type(tester, 'counted_field', '240');
    await tap(tester, 'pieces_switch');
    await tap(tester, 'pieces_switch');
    expect(find.text('240'), findsOneWidget);
    await tap(tester, 'pieces_switch');
    expect(text(tester, 'pieces_sum'), '–');
    await tap(tester, 'save_button');
    expect(text(tester, 'problem'), CashStrings.en.noPieces);
    await type(tester, 'piece_5000', '4');
    await type(tester, 'piece_1000', '4');
    await type(tester, 'piece_50', 'x');
    expect(text(tester, 'pieces_sum'), '–');
    await tap(tester, 'save_button');
    expect(find.text('A whole number'), findsOneWidget);
    await type(tester, 'piece_50', '20');
    expect(text(tester, 'pieces_sum'), '€250.00');
    expect(text(tester, 'difference'), 'It matches');
    // The sum stays when they go back.
    await tap(tester, 'pieces_switch');
    expect(find.text('250.00'), findsOneWidget);
    // A total that is corrected by hand wins over the pieces.
    await type(tester, 'counted_field', '260');
    await tap(tester, 'pieces_switch');
    expect(text(tester, 'pieces_sum'), '–');
    await tap(tester, 'pieces_switch');
    expect(find.text('260'), findsOneWidget);
    await type(tester, 'counted_field', '250');
    await tap(tester, 'save_button');
    expect(repository.reports.first.counted, eur(25000));
  });

  testWidgets('one report for the drawer that everyone shares', (tester) async {
    await pump(tester);
    await tap(tester, 'scope_everyone');
    expect(text(tester, 'open_cash'), '€155.00');
    expect(find.text('Admin without a name'), findsOneWidget);
    await tap(tester, 'count_button');
    await type(tester, 'float_field', '0');
    await type(tester, 'counted_field', '155');
    await tap(tester, 'save_button');
    expect(repository.reports.first.scope, CashReportScope.everyone);
    await tap(tester, 'close_button');
    expect(find.textContaining('nothing to count'), findsOneWidget);
  });

  testWidgets('shows new payments, and keeps what is typed', (tester) async {
    await pump(tester);
    await tap(tester, 'count_button');
    await type(tester, 'counted_field', '250');
    final now = takings([
      person('ana', 'Ana', cash: 16000, card: 2000),
    ], lastPaymentId: 10);
    repository
      ..open = OpenTakingsDto(own: now, everyone: now)
      ..errors.add(changed);
    await tap(tester, 'save_button');
    expect(text(tester, 'problem'), CashStrings.en.changed);
    expect(text(tester, 'dialog_cash'), '€160.00');
    expect(text(tester, 'dialog_card'), '€20.00');
    expect(text(tester, 'difference'), '-€10.00');
    await type(tester, 'counted_field', '260');
    await tap(tester, 'save_button');
    expect(repository.reports.first.takings, now);
  });

  testWidgets('a lost answer does not count twice', (tester) async {
    await pump(tester);
    await tap(tester, 'count_button');
    await type(tester, 'counted_field', '250');
    repository.errors.add(offline);
    await tap(tester, 'save_button');
    expect(text(tester, 'problem'), CashStrings.en.unreachable);
    // This time it did arrive.
    repository
      ..reports = [report(3), ...repository.reports]
      ..open = const OpenTakingsDto(own: null, everyone: null)
      ..errors.add(offline);
    await tap(tester, 'save_button');
    expect(text(tester, 'problem'), CashStrings.en.alreadyCounted);
    expect(tester.widget<FilledButton>(_key('save_button')).enabled, isFalse);
    await tap(tester, 'cancel_button');
    expect(_key('report_3'), findsOneWidget);
  });

  for (final (name, later, saved) in [
    // Someone else may have counted them, in a report that is not shown.
    ('later', const Duration(minutes: 1), report(3)),
    ('at the same moment', Duration.zero, report(3, covers: own)),
  ]) {
    testWidgets('a lost answer and a payment $name do not mix', (tester) async {
      await pump(tester);
      await tap(tester, 'count_button');
      await type(tester, 'counted_field', '250');
      final next = TakingsDto(
        people: [person('ana', 'Ana', cash: 1000)],
        firstAt: own.lastAt.add(later),
        lastAt: own.lastAt.add(later),
        lastPaymentId: 10,
      );
      repository
        ..reports = [saved, ...repository.reports]
        ..open = OpenTakingsDto(own: next, everyone: next)
        ..errors.add(offline);
      await tap(tester, 'save_button');
      expect(text(tester, 'problem'), CashStrings.en.alreadyCounted);
      expect(tester.widget<FilledButton>(_key('save_button')).enabled, isFalse);
      expect(repository.reports, hasLength(3));
    });
  }

  testWidgets('says so if it cannot look at new payments', (tester) async {
    await pump(tester);
    await tap(tester, 'count_button');
    await type(tester, 'counted_field', '250');
    repository.errors.addAll([changed, offline]);
    await tap(tester, 'save_button');
    expect(text(tester, 'problem'), CashStrings.en.unreachable);
    // The server checks the amounts, so trying again is safe.
    await tap(tester, 'save_button');
    expect(repository.reports.first.counted, eur(25000));
  });

  testWidgets('the change of another currency does not count', (tester) async {
    final francs = person('ana', 'Ana', cash: 500, currency: 'CHF');
    Money chf(int units) => Money(minorUnits: units, currencyCode: 'CHF');
    repository.reports = [
      CashReportDto(
        id: 3,
        createdAt: DateTime(2030),
        scope: .own,
        accountId: 'ana',
        displayName: 'Ana',
        takings: takings([francs]),
        openingFloat: chf(7000),
        counted: chf(7500),
        note: null,
      ),
      ...repository.reports,
    ];
    await pump(tester);
    await tap(tester, 'count_button');
    expect(text(tester, 'expected'), '€250.00');
  });

  testWidgets('other currencies have one total', (tester) async {
    final francs = takings([person('ana', 'Ana', cash: 500, currency: 'CHF')]);
    repository.open = OpenTakingsDto(own: francs, everyone: francs);
    await pump(tester);
    await tap(tester, 'count_button');
    expect(_key('pieces_switch'), findsNothing);
    // The last change was in another currency.
    expect(text(tester, 'expected'), '–');
  });

  testWidgets('says that it failed, and that there is nothing', (tester) async {
    repository = FakeCashReportRepository()..errors.add(offline);
    await pump(tester);
    expect(find.text(CashStrings.en.unreachable), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.text(CashStrings.en.nothing), findsOneWidget);
    expect(find.text(CashStrings.en.noReports), findsOneWidget);
    repository.errors.add(offline);
    await tap(tester, 'refresh_button');
    expect(find.text(CashStrings.en.unreachable), findsOneWidget);
  });

  testWidgets('loads older reports', (tester) async {
    repository.pageSize = 1;
    await pump(tester);
    expect(_key('report_1'), findsNothing);
    await tap(tester, 'more_button');
    await tap(tester, 'report_1');
    expect(text(tester, 'report_difference'), 'It matches');
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await pump(tester, brightness: brightness, seed: seed, size: size);
      await tap(tester, 'scope_everyone');
      await check();
      await tap(tester, 'count_button');
      await tap(tester, 'pieces_switch');
      await check();
      await tap(tester, 'cancel_button');
      await tap(tester, 'report_2');
      await check();
      semantics.dispose();
    });
  }
}
