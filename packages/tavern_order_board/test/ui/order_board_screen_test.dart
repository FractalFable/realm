import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  late FakeOrderBoardRepository repository;
  Finder key(String name) => find.byKey(ValueKey('tavern_board_$name'));

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
    ValueChanged<bool>? onSoundChanged,
  }) async {
    final cubit = OrderBoardCubit(
      repository,
      onArrival: () {},
      onRefused: () {},
    )..start();
    repository.say(const LiveConnected());
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildRealmTheme(
          VenueBranding(name: 'Example Venue', primaryColorArgb: color),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider(
            create: (_) => cubit,
            child: OrderBoardScreen(
              isSoundOn: true,
              onSoundChanged: onSoundChanged ?? (_) {},
              clock: () => noon.add(const Duration(minutes: 5)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  setUp(() {
    repository = FakeOrderBoardRepository([
      sampleOrder(1, status: .ready),
      sampleOrder(2, note: 'No ice'),
    ]);
  });

  testWidgets('moves orders on until they are gone', (tester) async {
    await pump(tester);
    expect(find.text('Table 2, Terrace'), findsOneWidget);
    expect(find.text('Order 2, 5 min ago'), findsOneWidget);
    expect(find.text('No ice'), findsOneWidget);
    expect(find.text('New (1)'), findsOneWidget);
    expect(find.text('In progress (0)'), findsNothing); // On a phone.
    await tap(tester, 'next_2');
    expect(find.text('In progress (1)'), findsOneWidget);
    await tap(tester, 'next_2');
    expect(find.text('Ready (2)'), findsOneWidget);
    await tap(tester, 'next_2');
    await tap(tester, 'next_1');
    expect(find.textContaining('No open orders'), findsOneWidget);
  });

  testWidgets('says what the guest picked', (tester) async {
    repository = FakeOrderBoardRepository([
      sampleOrder(
        1,
        options: [
          LocalizedText(const {'en': 'With lime'}),
          LocalizedText(const {'en': 'No foam'}),
        ],
      ),
    ]);
    await pump(tester);
    expect(find.text('With lime, No foam'), findsOneWidget);
  });

  testWidgets('says who collects an order', (tester) async {
    repository.orders = [
      sampleOrder(4, status: .accepted, pickupName: 'Eva'),
      sampleOrder(5, status: .ready),
    ];
    await pump(tester);
    expect(find.text('Takeaway: Eva'), findsOneWidget);
    expect(find.text('Served'), findsOneWidget); // Table 5.
    expect(find.text('Collected'), findsNothing);
    await tap(tester, 'more_4');
    expect(find.text('Collected'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    await tap(tester, 'next_4');
    await tester.tap(find.text('Collected'));
    await tester.pumpAndSettle();
    expect(repository.orders.single.number, 5);
  });

  testWidgets('can skip to served, and cancels only after a question', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'more_2');
    await tap(tester, 'cancel_item');
    await tap(tester, 'keep_button');
    expect(repository.orders, hasLength(2));
    await tap(tester, 'more_2');
    await tap(tester, 'cancel_item');
    await tap(tester, 'cancel_button');
    expect(repository.orders.single.number, 1);
    await tap(tester, 'more_1');
    expect(key('serve_item'), findsNothing); // It is the next step anyway.
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    repository
      ..orders = [sampleOrder(3)]
      ..sayChanged();
    await tester.pumpAndSettle();
    await tap(tester, 'more_3');
    await tap(tester, 'serve_item');
    expect(repository.orders, isEmpty);
  });

  testWidgets('says when a colleague was faster, or the server is gone', (
    tester,
  ) async {
    await pump(tester);
    expect(key('connection'), findsNothing);
    repository.errors.add(ApiError(code: .conflict, message: 'Too late.'));
    await tap(tester, 'next_2');
    expect(
      find.text('Order 2: Someone else has already moved this order on.'),
      findsOneWidget,
    );
    repository.errors.add(
      ApiError(
        code: .conflict,
        message: 'Paid.',
        fieldErrors: const {'payments': 'paid'},
      ),
    );
    await tap(tester, 'next_2');
    expect(find.textContaining('already paid for this order'), findsOneWidget);
    repository.say(const LiveLost());
    await tester.pumpAndSettle();
    expect(find.textContaining('No live connection'), findsOneWidget);
    repository.errors.add(offline);
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(find.textContaining('may be out of date'), findsOneWidget);
    expect(find.text('Table 2, Terrace'), findsOneWidget);
  });

  testWidgets('tries again after it could not load, in Slovenian', (
    tester,
  ) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository.errors.addAll([offline, offline]);
    await pump(tester);
    expect(find.textContaining('Strežnik ni dosegljiv'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.text('2 × Hišno pivo'), findsNWidgets(2));
    expect(find.text('Miza 2, Terrace'), findsOneWidget);
  });

  testWidgets('turns the sound off', (tester) async {
    bool? isOn;
    await pump(tester, onSoundChanged: (value) => isOn = value);
    await tap(tester, 'sound_button');
    expect(isOn, isFalse);
  });

  testWidgets('shows who calls until somebody has been there', (tester) async {
    Finder done(String name) => find.byKey(ValueKey('tavern_calls_done_$name'));
    final strip = find.byKey(const ValueKey('tavern_calls_strip'));
    await pump(tester);
    expect(strip, findsNothing);
    repository
      ..calls = [sampleCall(7), sampleCall(8, kind: .bill)]
      ..sayChanged(tableCallsChangedEvent);
    await tester.pumpAndSettle();
    expect(find.text('Table 7'), findsOneWidget);
    expect(find.text('Calls the waiter, 5 min ago'), findsOneWidget);
    expect(find.text('Asks for the bill, 5 min ago'), findsOneWidget);
    await tester.tap(done('7_waiter'));
    await tester.pumpAndSettle();
    expect(find.text('Table 7'), findsNothing);
    repository.callErrors.add(offline);
    await tester.tap(done('8_bill'));
    await tester.pumpAndSettle();
    expect(
      find.text('Table 8: We could not mark this as done. Try again.'),
      findsOneWidget,
    );
    await tester.tap(done('8_bill'));
    await tester.pumpAndSettle();
    expect(strip, findsNothing);
  });

  testWidgets('many calls leave room for the orders, in large Slovenian text', (
    tester,
  ) async {
    tester.platformDispatcher
      ..localeTestValue = const Locale('sl')
      ..textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repository.calls = [
      for (var i = 1; i <= 20; i++) sampleCall(i, kind: .bill),
    ];
    await pump(tester);
    expect(find.text('Prosi za račun, pred 5 min'), findsNWidgets(20));
    expect(tester.getSize(key('list')).height, greaterThan(150));
    final last = find.byKey(const ValueKey('tavern_calls_done_20_bill'));
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(last, findsNothing);
  });

  testWidgets('orders stay in reach on a tablet with large text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repository.calls = [for (var i = 1; i <= 6; i++) sampleCall(i)];
    final order = key('next_2');
    for (final (size, isList) in const [
      (Size(1024, 768), true),
      (Size(1800, 1000), false),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await pump(tester);
      expect(key('list'), isList ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSemantics(find.text('Orders')),
        isSemantics(isHeader: true, label: 'Orders'),
      );
      if (isList) {
        await tester.scrollUntilVisible(
          order,
          200,
          scrollable: find.descendant(
            of: key('list'),
            matching: find.byType(Scrollable),
          ),
        );
      }
      await tester.ensureVisible(order);
      await tester.pumpAndSettle();
      expect(order.hitTestable(), findsOneWidget);
    }
  });

  testWidgets('meets accessibility guidelines on phone and desktop', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    repository.calls = [sampleCall(1), sampleCall(2, kind: .bill)];
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      await tester.binding.setSurfaceSize(size);
      for (final (brightness, color) in [
        for (final brightness in Brightness.values)
          for (final color in [0xFF6B2D5C, 0xFF1B5E20]) (brightness, color),
      ]) {
        await pump(tester, brightness: brightness, color: color);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
    }
    expect(find.text('In progress (0)'), findsOneWidget); // On a tablet.
    semantics.dispose();
  });
}
