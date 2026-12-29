import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_order_entry/tavern_order_entry.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'sample.dart';

Finder key(String name) => find.byKey(ValueKey('tavern_entry_$name'));

void main() {
  late FakeOrderEntryRepository repository;
  late OrderEntryCubit cubit;
  setUp(() => repository = FakeOrderEntryRepository(sampleMenu));

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    double scale = 1,
    String language = 'en',
    BillTableDto? table,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      BlocProvider(
        key: UniqueKey(),
        create: (_) =>
            cubit = OrderEntryCubit(repository, onRefused: () {})
              ..updateTables(tables),
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
          locale: Locale(language),
          supportedLocales: const [Locale('en'), Locale('sl')],
          home: RealmPage(
            child: Center(child: OrderEntryButton(table: table)),
          ),
        ),
      ),
    );
    await tester.tap(key('open_button'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  bool isEnabled(WidgetTester tester, String name) =>
      tester.widget<RealmButton>(key(name)).onPressed != null;

  testWidgets('takes what guests cannot order at this time', (tester) async {
    final all = menuOf([lager]);
    repository.menu = all.copyWith(
      categories: [
        for (final category in all.categories)
          category.copyWith(
            hours: [
              WeeklyHoursDto(
                days: const {.saturday, .sunday},
                hours: .parse(opens: '11:00', closes: '15:00'),
              ),
            ],
            isServedNow: false,
          ),
      ],
    );
    await pump(tester);
    expect(
      find.text('Guests cannot order this now · Sat, Sun 11:00–15:00'),
      findsOneWidget,
    );
    await tap(tester, 'item_lager');
    expect(cubit.state.cart.count, 1);
    await cubit.loadMenu();
    await tester.pumpAndSettle();
    expect(cubit.state.cart.count, 1);
  });

  testWidgets('says what things cost in a happy hour', (tester) async {
    repository.menu = menuOf([lager]).during([
      HappyHourDto(
        id: 'a',
        days: const {.monday},
        hours: .parse(opens: '17:00', closes: '19:00'),
        percentOff: 50,
      ),
    ]);
    await pump(tester);
    expect(find.textContaining('€1.90 instead of €3.80'), findsOneWidget);
    await tap(tester, 'item_lager');
    expect(find.text('Total: €1.90'), findsOneWidget);
  });

  testWidgets('takes an order next to the menu', (tester) async {
    await pump(tester);
    await tap(tester, 'item_lager');
    await tap(tester, 'item_lager');
    expect(find.text('2 ×'), findsOneWidget);
    // Nobody has said where it goes.
    expect(isEnabled(tester, 'send_button'), isFalse);
    await tap(tester, 'table_field');
    await tester.tap(find.text('Table 12, Terrace').last);
    await tester.pumpAndSettle();

    await tap(tester, 'item_coffee');
    expect(isEnabled(tester, 'options_add_button'), isFalse);
    await tap(tester, 'option_cow');
    await tap(tester, 'option_oat');
    expect(find.text('Add  €2.40'), findsOneWidget);
    await tap(tester, 'options_add_button');
    expect(find.text('Oat'), findsOneWidget);
    expect(find.text('Total: €10.00'), findsOneWidget);

    await tester.enterText(key('note_field'), 'x' * 301);
    await tester.pump();
    expect(isEnabled(tester, 'send_button'), isFalse);
    await tester.enterText(key('note_field'), 'No ice');
    await tester.pump();
    await tap(tester, 'less_lager');
    await tap(tester, 'send_button');
    expect(find.byType(OrderEntryPage), findsNothing);
    expect(find.textContaining('order 1 is in'), findsOneWidget);
    final TakeOrderRequest(:tableId, :items, :note, :expectedTotal) =
        repository.sent.single;
    expect((tableId, note, expectedTotal), ('t12', 'No ice', eur(620)));
    expect(items, [
      OrderItemRequest(itemId: 'lager', quantity: 1),
      OrderItemRequest(itemId: 'coffee', quantity: 1, optionIds: const {'oat'}),
    ]);
  });

  testWidgets('takes an order by name', (tester) async {
    for (final size in const [Size(1280, 800), Size(390, 844)]) {
      repository = FakeOrderEntryRepository(sampleMenu);
      await pump(tester, size: size);
      await tap(tester, 'item_lager');
      if (size.width < 720) {
        await tap(tester, 'order_button');
      }
      expect(key('name_field'), findsNothing);
      await tap(tester, 'table_field');
      await tester.tap(find.text('No table, by name').last);
      await tester.pumpAndSettle();
      expect(isEnabled(tester, 'send_button'), isFalse);
      expect(find.text('Enter a name'), findsOneWidget);
      await tester.enterText(key('name_field'), 'x' * 41);
      await tester.pump();
      expect(find.text('Use up to 40 characters.'), findsOneWidget);
      expect(isEnabled(tester, 'send_button'), isFalse);
      await tester.enterText(key('name_field'), 'Eva');
      await tester.pump();
      await tap(tester, 'send_button');
      expect(find.text('Eva: order 1 is in.'), findsOneWidget);
      expect(repository.sent.single.pickupName, 'Eva');
    }
  });

  testWidgets('finds items in every language, and by category', (tester) async {
    await pump(tester);
    await tester.enterText(key('search_field'), ' PIVO sv');
    await tester.pump();
    expect(key('item_lager'), findsOneWidget);
    expect(key('item_soup'), findsNothing);
    await tester.enterText(key('search_field'), 'pizza');
    await tester.pump();
    expect(find.text('Nothing on the menu matches.'), findsOneWidget);
    await tap(tester, 'category_food');
    expect(key('item_soup'), findsOneWidget);
    expect(key('item_lager'), findsNothing);
    await tap(tester, 'category_all');
    expect(find.textContaining('Sold out'), findsOneWidget);
    await tester.tap(key('item_cider'));
    await tester.pump();
    expect(find.textContaining('Nothing chosen yet.'), findsOneWidget);
  });

  testWidgets('a phone shows the menu, then the order', (tester) async {
    await pump(tester, size: const Size(390, 844), table: tables.last);
    expect(find.text('Table 12, Terrace'), findsWidgets);
    expect(key('send_button'), findsNothing);
    expect(key('order_button'), findsNothing);
    await tap(tester, 'item_lager');
    await tap(tester, 'order_button');
    expect(key('item_lager'), findsNothing);
    await tester.enterText(key('note_field'), 'Fast');
    // The phone's own way back leads to the menu first, and keeps the order.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, 'item_soup');
    await tap(tester, 'order_button');
    expect(find.text('Fast'), findsOneWidget);
    await tap(tester, 'back_button');
    await tap(tester, 'order_button');
    await tap(tester, 'send_button');
    expect(repository.sent.single.items, hasLength(2));
    expect(repository.sent.single.note, 'Fast');
  });

  testWidgets('asks before it throws an order away', (tester) async {
    await pump(tester);
    await tap(tester, 'close_button'); // There is nothing in it.
    expect(find.byType(OrderEntryPage), findsNothing);
    await tap(tester, 'open_button');
    await tap(tester, 'item_lager');
    await tap(tester, 'close_button');
    await tap(tester, 'keep_button');
    expect(find.text('Total: €3.80'), findsOneWidget);
    await tap(tester, 'close_button');
    await tap(tester, 'discard_button');
    await tap(tester, 'open_button');
    expect(find.textContaining('Nothing chosen yet.'), findsOneWidget);
  });

  testWidgets('an order without an answer waits until somebody knows', (
    tester,
  ) async {
    for (final size in const [Size(1280, 800), Size(390, 844)]) {
      repository = FakeOrderEntryRepository(sampleMenu)..losesAnswer = true;
      await pump(tester, size: size, table: tables.last);
      await tap(tester, 'item_lager');
      if (size.width < 720) {
        await tap(tester, 'order_button');
      }
      await tap(tester, 'send_button');
      expect(find.textContaining('There was no answer'), findsOneWidget);
      await tap(tester, 'close_button');
      expect(find.byType(OrderEntryPage), findsNothing);
      expect(find.text('Check the last order'), findsOneWidget);
      await tap(tester, 'open_button');
      await tap(tester, 'retry_button');
      expect(find.byType(OrderEntryPage), findsNothing);
      expect(find.text('Take an order'), findsOneWidget);
      expect(repository.orders, hasLength(1));
    }
  });

  testWidgets('nobody leaves while it is on its way', (tester) async {
    await pump(tester, table: tables.last);
    await tap(tester, 'item_lager');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tap(tester, 'send_button');
    expect(find.text('Sending'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(OrderEntryPage), findsOneWidget);
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(OrderEntryPage), findsNothing);
  });

  testWidgets('somebody can turn the phone while it is on its way', (
    tester,
  ) async {
    const upright = Size(390, 844);
    const sideways = Size(844, 390);
    for (final (before, after) in const [
      (sideways, upright),
      (upright, sideways),
    ]) {
      repository = FakeOrderEntryRepository(sampleMenu)..losesAnswer = true;
      await pump(tester, size: before, table: tables.last);
      await tap(tester, 'item_lager');
      if (before == upright) {
        await tap(tester, 'order_button');
      }
      Future<void> sendAndTurn(String button, Size size) async {
        final answer = Completer<void>();
        repository.delay = answer.future;
        await tester.scrollUntilVisible(
          key(button),
          100,
          scrollable: find
              .descendant(of: key('order'), matching: find.byType(Scrollable))
              .first,
        );
        await tap(tester, button);
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
        expect(find.text('Sending'), findsOneWidget);
        answer.complete();
        await tester.pumpAndSettle();
      }

      await sendAndTurn('send_button', after);
      expect(find.textContaining('There was no answer'), findsOneWidget);
      await sendAndTurn('retry_button', before);
      expect(find.byType(OrderEntryPage), findsNothing);
      expect(find.textContaining('order 1 is in'), findsOneWidget);
    }
  });

  testWidgets('follows which tables there are', (tester) async {
    await pump(tester, table: tables.last);
    await tap(tester, 'item_lager');
    expect(isEnabled(tester, 'send_button'), isTrue);
    const added = BillTableDto(
      id: 't7',
      table: GuestTableDto(name: '7', zone: null),
    );
    cubit.updateTables([tables.first, added]);
    await tester.pumpAndSettle();
    expect(isEnabled(tester, 'send_button'), isFalse);
    // It says why, also after something else.
    await tap(tester, 'item_lager');
    expect(find.textContaining('This table is gone.'), findsOneWidget);
    await tap(tester, 'table_field');
    expect(find.text('Table 12, Terrace'), findsNothing);
    await tester.tap(find.text('Table 7').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('This table is gone.'), findsNothing);
    await tap(tester, 'send_button');
    expect(repository.sent.single.tableId, 't7');
  });

  testWidgets('says that the table is gone wherever somebody looks', (
    tester,
  ) async {
    final gone = find.textContaining('This table is gone.');
    await pump(tester, size: const Size(390, 844), table: tables.last);
    await tap(tester, 'item_lager');
    cubit.updateTables([tables.first]);
    await tester.pumpAndSettle();
    expect(gone.hitTestable(), findsOneWidget); // Next to the menu.
    cubit.updateTables(const []); // Also if it was the only one.
    await tester.pumpAndSettle();
    expect(gone.hitTestable(), findsOneWidget);
    cubit
      ..updateTables(tables)
      ..chooseTable(tables.last);
    await tester.pumpAndSettle();
    expect(gone, findsNothing);
    await tap(tester, 'order_button');
    repository.errors.add(menuChanged);
    await tap(tester, 'send_button');
    cubit.updateTables([tables.first]);
    await tester.pumpAndSettle();
    expect(gone.hitTestable(), findsOneWidget);
    expect(find.textContaining('The menu has changed.'), findsOneWidget);
    cubit
      ..updateTables(tables)
      ..chooseTable(tables.last);
    await tester.pumpAndSettle();
    repository.errors.add(ApiError(code: .notFound, message: 'Gone.'));
    await tap(tester, 'send_button');
    expect(gone, findsOneWidget);
    cubit.updateTables([tables.first]);
    await tester.pumpAndSettle();
    expect(gone, findsOneWidget); // Once is enough.
    // Also on a low screen, wherever it is scrolled to.
    await tester.binding.setSurfaceSize(const Size(390, 400));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      key('send_button'),
      100,
      scrollable: find
          .descendant(of: key('order'), matching: find.byType(Scrollable))
          .first,
    );
    await tester.pumpAndSettle();
    expect(gone.hitTestable(), findsOneWidget);
  });

  testWidgets('the way back leads to the menu, also while it loads', (
    tester,
  ) async {
    await pump(tester, size: const Size(390, 844), table: tables.last);
    await tap(tester, 'item_lager');
    await tap(tester, 'order_button');
    repository.errors.add(menuChanged);
    final menu = Completer<void>();
    repository.menuDelay = menu.future;
    await tap(tester, 'send_button');
    expect(key('back_button'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(RealmDialog), findsNothing);
    expect(key('item_lager'), findsOneWidget);
    menu.complete();
    await tester.pumpAndSettle();
    await tap(tester, 'order_button');
    expect(find.textContaining('The menu has changed.'), findsOneWidget);
  });

  testWidgets('says what has changed about the menu', (tester) async {
    await pump(tester, table: tables.last);
    await tap(tester, 'item_lager');
    await tap(tester, 'item_soup');
    repository
      ..errors.add(menuChanged)
      ..menu = menuOf([lager, coffee]);
    final menu = Completer<void>();
    repository.menuDelay = menu.future;
    await tap(tester, 'send_button');
    // Nobody can miss it by going on before the new menu is there.
    expect(find.textContaining('The menu has changed.'), findsOneWidget);
    await tap(tester, 'more_lager');
    await tap(tester, 'item_lager');
    expect(find.textContaining('The menu has changed.'), findsOneWidget);
    expect(find.text('Total: €8.30'), findsOneWidget);
    menu.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('The menu has changed.'), findsOneWidget);
    expect(find.text('Total: €3.80'), findsOneWidget);
    await tap(tester, 'more_lager');
    expect(key('message'), findsNothing);
  });

  testWidgets('tries again to get the menu', (tester) async {
    repository.menuErrors.add(offline);
    await pump(tester);
    await tap(tester, 'menu_retry_button');
    expect(key('item_lager'), findsOneWidget);
  });

  testWidgets('fits and reads well everywhere', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 2.0),
      (Size(844, 390), 2.0),
      (Size(1280, 800), 1.0),
    ]) {
      for (final (brightness, seed, language) in const [
        (Brightness.light, 0xFF6B2D5C, 'en'),
        (Brightness.dark, 0xFF00695C, 'sl'),
      ]) {
        Future<void> check() async {
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }

        repository = FakeOrderEntryRepository(sampleMenu)..losesAnswer = true;
        await pump(
          tester,
          size: size,
          scale: scale,
          brightness: brightness,
          seed: seed,
          language: language,
          table: tables.last,
        );
        await check();
        await tester.scrollUntilVisible(
          key('item_coffee'),
          100,
          scrollable: find
              .descendant(of: key('menu'), matching: find.byType(Scrollable))
              .first,
        );
        await tap(tester, 'item_coffee');
        await check();
        await tap(tester, 'option_oat');
        await tap(tester, 'options_add_button');
        await check();
        if (size.width < 720) {
          await tap(tester, 'order_button');
        }
        cubit.chooseNoTable();
        await tester.pumpAndSettle();
        await check();
        await tester.enterText(key('name_field'), 'x' * 41);
        await tester.pumpAndSettle();
        await check();
        await tester.enterText(key('name_field'), 'Eva');
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          key('send_button'),
          100,
          scrollable: find
              .descendant(of: key('order'), matching: find.byType(Scrollable))
              .first,
        );
        await tap(tester, 'send_button');
        await check();
      }
    }
    semantics.dispose();
  });
}
