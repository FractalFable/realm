import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';

import '../sample.dart';

void main() {
  late FakeGuestOrderRepository repository;
  setUp(() => repository = FakeGuestOrderRepository());

  final waiter = find.byKey(const ValueKey('tavern_order_call_waiter_button'));
  final bill = find.byKey(const ValueKey('tavern_order_ask_bill_button'));

  Future<void> pump(
    WidgetTester tester, {
    String language = 'en',
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
  }) async {
    final table = TableCubit(repository, code: code.value);
    final calls = TableCallsCubit(repository);
    addTearDown(table.close);
    addTearDown(calls.close);
    unawaited(table.load());
    await calls.watch(code);
    await tester.pumpWidget(
      MultiBlocProvider(
        key: UniqueKey(),
        providers: [
          BlocProvider.value(value: table),
          BlocProvider.value(value: calls),
        ],
        child: RealmApp(
          title: 'Example Realm',
          branding: VenueBranding(
            name: 'Example Venue',
            primaryColorArgb: color,
          ),
          brightness: brightness,
          home: RealmPage(child: TableCallButtons(languageCode: language)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('says that somebody comes until staff are done', (tester) async {
    await pump(tester);
    await tap(tester, waiter);
    expect(find.text('The waiter is on the way'), findsOneWidget);
    expect(find.text('Ask for the bill'), findsOneWidget);
    // Nothing to press until staff are done.
    expect(waiter, findsOneWidget);
    expect(
      find.widgetWithText(RealmButton, 'The waiter is on the way'),
      findsNothing,
    );
    await tap(tester, bill);
    expect(find.text('The bill is on the way'), findsOneWidget);

    repository.calls.clear();
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('Call the waiter'), findsOneWidget);
    expect(find.text('Ask for the bill'), findsOneWidget);
  });

  testWidgets('says why a call failed', (tester) async {
    for (final (language, texts) in [
      ('en', ['wait a minute', 'no longer valid', 'could not reach']),
      ('sl', ['Počakajte minuto', 'ne velja več', 'nismo mogli poklicati']),
    ]) {
      await pump(tester, language: language);
      for (final (index, errorCode) in const <ApiErrorCode>[
        .rateLimited,
        .notFound,
        .networkError,
      ].indexed) {
        repository.callErrors.add(ApiError(code: errorCode, message: 'No.'));
        await tap(tester, bill);
        expect(find.textContaining(texts[index]), findsOneWidget);
      }
    }
    await tap(tester, bill);
    expect(find.text('Račun prihaja'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('tavern_order_call_message')),
      findsNothing,
    );
  });

  testWidgets('is not there without a table', (tester) async {
    repository.errors.add(ApiError(code: .notFound, message: 'Old.'));
    await pump(tester);
    expect(waiter, findsNothing);
    expect(bill, findsNothing);
  });

  testWidgets('meets accessibility guidelines on phone and desktop', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      await tester.binding.setSurfaceSize(size);
      for (final (brightness, color) in [
        for (final brightness in Brightness.values)
          for (final color in [0xFF6B2D5C, 0xFF1B5E20]) (brightness, color),
      ]) {
        repository.calls.clear();
        await pump(tester, brightness: brightness, color: color);
        await tap(tester, waiter);
        repository.callErrors.add(offline);
        await tap(tester, bill);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
    }
    semantics.dispose();
  });
}
