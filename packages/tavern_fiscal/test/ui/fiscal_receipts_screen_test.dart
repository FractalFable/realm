import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_fiscal/tavern_fiscal.dart';

import '../sample.dart';
import 'pump_fiscal.dart';

void main() {
  Widget screen(FakeFiscalRepository repository) => BlocProvider(
    create: (_) => FiscalReceiptsCubit(repository, onRefused: () {})..start(),
    child: const FiscalReceiptsScreen(),
  );

  testWidgets('shows every status and problem everywhere', (tester) async {
    final repository = FakeFiscalRepository(
      isOn: false,
      all: [
        for (final problem in FiscalProblem.values)
          sampleReceipt(problem.name, problem: problem, detail: 'Details'),
        for (final status in FiscalStatus.values)
          sampleReceipt(status.name, status: status),
      ],
    );
    await checkEverywhere(tester, () => screen(repository));
    expect(key('off'), findsOneWidget);
  });

  testWidgets('says what to correct in the till until it is done', (
    tester,
  ) async {
    final repository = FakeFiscalRepository(
      corrections: [
        sampleCorrection(1, .undo),
        sampleCorrection(2, .refund, officeCode: null),
      ],
    );
    await checkEverywhere(
      tester,
      () => screen(repository),
      () => tap(tester, 'corrected_1'),
    );
    // Without the dialog in front of them.
    await checkEverywhere(tester, () => screen(repository));
    await tap(tester, 'corrected_1');
    await tap(tester, 'cancel');
    expect(repository.corrections, hasLength(2));
    expect(find.textContaining('Tavern 01234567\n'), findsOneWidget);
    expect(find.textContaining('eor-1'), findsOneWidget);
    expect(find.textContaining('Do not cancel that one'), findsNothing);
    await tap(tester, 'corrected_1');
    await tap(tester, 'confirm');
    expect(repository.corrections.single.id, 2);
    expect(key('correction_1'), findsNothing);
  });

  testWidgets('warns about a newer receipt if the old one has no code', (
    tester,
  ) async {
    final repository = FakeFiscalRepository(
      corrections: [sampleCorrection(1, .undo, officeCode: null)],
    );
    await checkEverywhere(tester, () => screen(repository));
    expect(find.textContaining('Do not cancel that one'), findsOneWidget);
  });

  testWidgets('says whose order it was without a table', (tester) async {
    final repository = FakeFiscalRepository(
      all: [
        sampleReceipt('1', problem: .refused, isTakeaway: true),
        sampleReceipt('2', problem: .refused),
      ],
    );
    await pumpFiscal(tester, screen(repository));
    expect(find.text('Takeaway: Terrace 1'), findsOneWidget);
    expect(find.text('Table Terrace 2'), findsOneWidget);
  });

  testWidgets('sends a refused sale again at once', (tester) async {
    final repository = FakeFiscalRepository(
      all: [sampleReceipt('1', problem: .refused, detail: 'No such price')],
    );
    await pumpFiscal(tester, screen(repository));
    expect(find.textContaining('No such price'), findsOneWidget);
    expect(find.text('€12.50'), findsOneWidget);
    expect(find.text('2026-12-24 18:05'), findsOneWidget);
    await tap(tester, 'retry_1');
    expect(key('dialog'), findsNothing);
    expect(repository.retries.single.isNotInTill, isFalse);
    expect(key('retry_1'), findsNothing);
  });

  testWidgets('asks to look in the till if the sale may be there', (
    tester,
  ) async {
    final repository = FakeFiscalRepository(
      all: [sampleReceipt('1', problem: .unclear)],
    );
    await checkEverywhere(
      tester,
      () => screen(repository),
      () => tap(tester, 'retry_1'),
    );
    await tap(tester, 'cancel');
    expect(repository.retries, isEmpty);
    await tap(tester, 'retry_1');
    await tap(tester, 'confirm');
    expect(repository.retries.single.isNotInTill, isTrue);
    expect(repository.retries.single.version, 7);
  });

  testWidgets('lets staff take a bill over', (tester) async {
    final repository = FakeFiscalRepository(
      all: [sampleReceipt('1', problem: .mixedPayment)],
    );
    await pumpFiscal(tester, screen(repository));
    expect(find.textContaining('was paid online'), findsOneWidget);
    await tap(tester, 'by_hand_1');
    await tap(tester, 'cancel');
    expect(repository.byHand, isEmpty);
    await tap(tester, 'by_hand_1');
    await tap(tester, 'confirm');
    expect(repository.byHand.single.billId, '1');
    expect(find.text('Finished'), findsOneWidget);
  });

  testWidgets('offers nothing while a receipt is on its way', (tester) async {
    final repository = FakeFiscalRepository(
      all: [
        sampleReceipt('1', status: .sending, problem: .unavailable),
        sampleReceipt('2', status: .queued),
        sampleReceipt('3', status: .queued, problem: .unavailable),
      ],
    );
    await pumpFiscal(tester, screen(repository));
    expect(key('retry_1'), findsNothing);
    expect(key('retry_2'), findsNothing);
    await tap(tester, 'retry_3');
    expect(repository.retries.single.billId, '3');
  });

  testWidgets('says that the till has a sale that is not confirmed yet', (
    tester,
  ) async {
    final repository = FakeFiscalRepository(
      all: [sampleReceipt('1', status: .created, problem: .unconfirmed)],
    );
    await pumpFiscal(tester, screen(repository));
    await tap(tester, 'by_hand_1');
    expect(find.textContaining('do not make another one'), findsOneWidget);
    await tap(tester, 'confirm');
    expect(repository.byHand.single.version, 7);
  });

  testWidgets('hides the ids of items without an article', (tester) async {
    await pumpFiscal(
      tester,
      screen(
        FakeFiscalRepository(
          all: [sampleReceipt('1', problem: .articles, detail: 'some-id')],
        ),
      ),
    );
    expect(key('retry_1'), findsOneWidget);
    expect(find.textContaining('some-id'), findsNothing);
  });

  testWidgets('says why a change or a fetch failed', (tester) async {
    final offline = ApiError(code: .networkError, message: 'Offline');
    final repository = FakeFiscalRepository(
      all: [sampleReceipt('1', problem: .refused)],
    )..errors.add(offline);
    await pumpFiscal(tester, screen(repository));
    await tap(tester, 'reload');
    repository.errors.addAll([
      ApiError(code: .conflict, message: 'Changed'),
      offline,
    ]);
    await tap(tester, 'retry_1');
    expect(find.textContaining('This has changed meanwhile'), findsOneWidget);
    expect(key('outdated'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpFiscal(tester, screen(FakeFiscalRepository()));
    expect(find.text('Davčni računi'), findsOneWidget);
  });
}
