import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/src/ui/order_strings.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_push_device/tavern_push_device.dart';

import '../sample.dart';

void main() {
  late FakeGuestOrderRepository repository;
  late CartCubit cart;
  late TableCubit table;
  setUp(() => repository = FakeGuestOrderRepository());

  Finder key(String name) => find.byKey(ValueKey('tavern_order_$name'));

  Future<void> pump(
    WidgetTester tester, {
    String language = 'en',
    Brightness brightness = .light,
    bool isTakeaway = false,
    bool needsVenueCode = false,
    bool onlyOptions = false,
  }) async {
    final tokens = OrderTokenStore.inMemory();
    final orders = MyOrdersCubit(repository, tokens);
    cart = CartCubit(
      repository,
      tokens,
      onPlaced: orders.add,
      onMenuChanged: () {},
      needsVenueCode: needsVenueCode,
    );
    table = isTakeaway
        ? TableCubit.takeaway(repository)
        : TableCubit(repository, code: code.value);
    final notices = OrderNoticesCubit(
      repository,
      tokens,
      FakePushDevice(),
      language: () => .en,
      onTold: () {},
    );
    addTearDown(notices.close);
    addTearDown(cart.close);
    addTearDown(orders.close);
    addTearDown(table.close);
    unawaited(table.load());
    final options = OptionsButton(
      item: coffee,
      groups: [milk, extras],
      languageCode: language,
    );
    await tester.pumpWidget(
      MultiBlocProvider(
        key: UniqueKey(),
        providers: [
          BlocProvider.value(value: cart),
          BlocProvider.value(value: orders),
          BlocProvider.value(value: notices),
          BlocProvider.value(value: table),
        ],
        child: RealmApp(
          title: 'Example Realm',
          branding: VenueBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          brightness: brightness,
          home: RealmPage(
            child: onlyOptions
                ? SingleChildScrollView(child: options)
                : Column(
                    children: [
                      TableNotice(languageCode: language),
                      MyOrdersBar(languageCode: language),
                      QuantityButtons(
                        item: CartItem(lager),
                        languageCode: language,
                      ),
                      QuantityButtons(
                        item: CartItem(soup),
                        languageCode: language,
                      ),
                      options,
                      const Spacer(),
                      CartBar(languageCode: language),
                    ],
                  ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('orders, and shows how the order is doing', (tester) async {
    await pump(tester);
    expect(find.text('Table 12, Terrace'), findsOneWidget);
    expect(key('cart_button'), findsNothing);
    await tap(tester, 'add_Lager');
    await tap(tester, 'more_Lager');
    await tap(tester, 'add_Soup');
    await tap(tester, 'less_Soup');
    expect(find.text('View order (2)  €7.60'), findsOneWidget);

    await tap(tester, 'cart_button');
    await tester.enterText(key('note_field'), 'No ice');
    // The note is still there after a look at the menu.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, 'cart_button');
    expect(find.text('No ice'), findsOneWidget);
    await tap(tester, 'place_button');
    expect(repository.requests.single.note, 'No ice');
    expect(find.text('Order 1: Sent'), findsOneWidget);
    expect(find.text('2 × Lager'), findsOneWidget);

    repository.orders.updateAll((_, order) => order.withStatus(.served));
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('Order 1: Served'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(key('mine_button'), findsOneWidget);
    expect(key('cart_button'), findsNothing);
  });

  testWidgets('shows what staff have removed from an order', (tester) async {
    await pump(tester);
    await tap(tester, 'add_Lager');
    await tap(tester, 'add_Soup');
    await tap(tester, 'cart_button');
    await tap(tester, 'place_button');
    expect(find.textContaining('Removed'), findsNothing);
    repository.orders.updateAll((_, order) {
      final [lager, soup] = order.lines;
      return OrderDto.fromJson({
        ...order.toJson(),
        'lines': [lager.toJson()],
        'removed': [
          {
            ...soup.toJson(),
            'options': const [
              {'en': 'No bread'},
            ],
          },
        ],
        'total': lager.unitPrice.toJson(),
      });
    });
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('1 × Lager'), findsOneWidget);
    expect(find.text('1 × Soup'), findsNothing);
    expect(find.text('Removed: 1 × Soup, No bread'), findsOneWidget);
    expect(find.text('Total: €1.00'), findsOneWidget);
  });

  testWidgets('keeps the keyboard focus while the buttons change', (
    tester,
  ) async {
    await pump(tester);
    bool hasFocus(String name) => Focus.of(
      tester.element(
        find.descendant(of: key(name), matching: find.byType(Icon)),
      ),
    ).hasPrimaryFocus;
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(.tab);
    expect(hasFocus('add_Lager'), isTrue);
    await press(.enter);
    expect(hasFocus('more_Lager'), isTrue);
    await press(.enter);
    expect(find.text('2'), findsOneWidget);
    await tester.sendKeyDownEvent(.shiftLeft);
    await press(.tab);
    await tester.sendKeyUpEvent(.shiftLeft);
    await press(.enter);
    expect(hasFocus('less_Lager'), isTrue);
    await press(.enter);
    expect(hasFocus('add_Lager'), isTrue);
  });

  testWidgets('an item is added only with what it needs', (tester) async {
    await pump(tester);
    await tap(tester, 'choose_Coffee');
    RealmButton add() => tester.widget(key('options_add_button'));
    bool isOn(String id) =>
        tester.widget<RealmCheckTile>(key('option_$id')).value;
    bool canTap(String id) =>
        tester.widget<RealmCheckTile>(key('option_$id')).onChanged != null;
    expect(find.text('Pick 1'), findsOneWidget);
    expect(find.text('Up to 2'), findsOneWidget);
    expect(find.text('+ €0.40 · Contains: Gluten'), findsOneWidget);
    expect(find.text('Sold out'), findsOneWidget);
    expect(canTap('Soy'), isFalse);
    expect(find.text('Make your choice first'), findsOneWidget);
    expect(add().onPressed, isNull);

    await tap(tester, 'option_Cow');
    expect(find.text('Add  €2.00'), findsOneWidget);
    await tap(tester, 'option_Oat'); // Takes the place of the other one.
    expect((isOn('Cow'), isOn('Oat')), (false, true));
    await tap(tester, 'option_Syrup');
    await tap(tester, 'option_Shot');
    expect(canTap('Cream'), isFalse); // Two are enough.
    await tap(tester, 'option_Syrup');
    expect(canTap('Cream'), isTrue);
    expect(find.text('Add  €3.20'), findsOneWidget);
    await tap(tester, 'options_add_button');
    expect(find.text('Choose (1)'), findsOneWidget);

    await tap(tester, 'choose_Coffee');
    await tap(tester, 'options_close_button');
    expect(key('options_add_button'), findsNothing);
    expect(find.text('Choose (1)'), findsOneWidget);

    await tap(tester, 'choose_Coffee');
    await tap(tester, 'option_Cow');
    await tap(tester, 'options_add_button');
    await tap(tester, 'cart_button');
    expect(find.text('Oat, Shot'), findsOneWidget);
    await tap(tester, 'more_Coffee+Oat+Shot');
    await tap(tester, 'less_Coffee+Cow');
    expect(find.text('Total: €6.40'), findsOneWidget);
    await tap(tester, 'place_button');
    expect(repository.requests.single.items.single.optionIds, {'Oat', 'Shot'});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('large text leaves room for the options', (tester) async {
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await pump(tester, onlyOptions: true);
    for (final size in const [Size(320, 640), Size(640, 320)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      await tap(tester, 'choose_Coffee');
      await tester.ensureVisible(key('option_Oat'));
      // In the middle, it may be behind the button below.
      final corner = tester.getTopLeft(key('option_Oat'));
      await tester.tapAt(corner + const Offset(24, 24));
      await tester.pumpAndSettle();
      final option = tester.widget<RealmCheckTile>(key('option_Oat'));
      expect(option.value, isTrue);
      await tap(tester, 'options_close_button');
      expect(key('options_add_button'), findsNothing);
    }
  });

  testWidgets('orders to take away', (tester) async {
    await pump(tester, isTakeaway: true);
    expect(find.text('Order here, and collect it from us.'), findsOneWidget);
    expect(key('choose_Coffee'), findsOneWidget);
    await tap(tester, 'add_Lager');
    await tap(tester, 'cart_button');
    final hint = find.textContaining('Please enter a name');
    expect(hint, findsNothing);
    await tap(tester, 'place_button');
    // At the field and at the button, or a long order hides why.
    expect(hint, findsNWidgets(2));
    expect(repository.requests, isEmpty);
    await tester.enterText(key('name_field'), 'x' * (maxPickupNameLength + 1));
    await tester.pump();
    expect(hint, findsNWidgets(2));
    await tester.enterText(key('name_field'), 'Eva');
    await tester.pumpAndSettle();
    expect(hint, findsNothing);

    for (final (code, reason, text) in [
      (ApiErrorCode.conflict, 'busy', 'a lot of takeaway orders'),
      (ApiErrorCode.forbidden, 'off', 'do not take takeaway orders'),
      (ApiErrorCode.conflict, 'paused', 'do not take takeaway orders'),
      (ApiErrorCode.conflict, 'closed', 'We are closed now'),
    ]) {
      repository.errors.add(
        ApiError(code: code, message: 'No.', fieldErrors: {'takeaway': reason}),
      );
      await tap(tester, 'place_button');
      expect(find.textContaining(text), findsOneWidget);
    }
    await tap(tester, 'place_button');
    expect(find.text('Takeaway: Eva'), findsOneWidget);
    for (final (status, text) in [
      (OrderStatus.ready, 'Ready to collect'),
      (OrderStatus.served, 'Collected'),
    ]) {
      repository.orders.updateAll((_, order) => order.withStatus(status));
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(find.text('Order 1: $text'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('takes nothing away while the venue is closed or has paused it', (
    tester,
  ) async {
    await pump(tester, language: 'sl', isTakeaway: true);
    await tap(tester, 'add_Lager');
    for (final (isVenueOpen, text) in [
      (true, 'Trenutno ne sprejemamo naročil za s seboj.'),
      (false, 'Zdaj smo zaprti'),
    ]) {
      repository.takeaway = TakeawayDto(
        isVenueOpen: isVenueOpen,
        isPaused: true,
      );
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
      expect(key('add_Soup'), findsNothing);
      expect(key('choose_Coffee'), findsNothing);
    }
    await tap(tester, 'cart_button');
    expect(tester.widget<RealmButton>(key('place_button')).onPressed, isNull);
  });

  testWidgets('names the options of an order', (tester) async {
    await pump(tester);
    await tap(tester, 'add_Lager');
    await tap(tester, 'cart_button');
    await tap(tester, 'place_button');
    repository.orders.updateAll(
      (_, order) => OrderDto(
        id: order.id,
        number: order.number,
        table: order.table,
        status: order.status,
        placedAt: order.placedAt,
        lines: [
          OrderLineDto(
            name: lager.name,
            quantity: 1,
            unitPrice: lager.price,
            options: [lager.name, soup.name],
          ),
        ],
        note: null,
        total: order.total,
      ),
    );
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('Lager, Soup'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('only sends the same order again after a lost answer', (
    tester,
  ) async {
    repository.errors.add(offline);
    await pump(tester);
    await tap(tester, 'table_retry_button');
    repository
      ..losesAnswer = true
      ..errors.add(offline);
    await tap(tester, 'add_Lager');
    await tap(tester, 'cart_button');
    await tap(tester, 'place_button');
    expect(key('message'), findsOneWidget);
    expect(key('place_button'), findsNothing);
    expect(tester.widget<RealmIconButton>(key('more_Lager')).onPressed, isNull);
    await tap(tester, 'retry_button');
    expect(find.text('Order 1: Sent'), findsOneWidget);
    expect(repository.orders, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('says why an order was refused', (tester) async {
    await pump(tester, language: 'sl');
    await tap(tester, 'add_Lager');
    await tap(tester, 'cart_button');
    for (final (ApiErrorCode code, String text) in [
      (.conflict, 'Meni se je spremenil'),
      (.notFound, 'Koda vaše mize ne velja več'),
      (.validationFailed, 'Tega naročila nismo mogli sprejeti'),
    ]) {
      repository.errors.add(ApiError(code: code, message: 'No.'));
      await tap(tester, 'place_button');
      expect(find.textContaining(text), findsOneWidget);
    }
    // Everything in it is sold out by now.
    cart.updateMenu(sampleMenu([]));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tega naročila'), findsOneWidget);
    expect(key('place_button'), findsNothing);
  });

  testWidgets('a guest at a table types the code of the venue', (tester) async {
    await pump(tester, needsVenueCode: true);
    await tap(tester, 'add_Lager');
    await tap(tester, 'cart_button');
    expect(find.textContaining('four characters'), findsNothing);
    await tap(tester, 'place_button');
    // Under the field, and next to the button.
    expect(find.textContaining('four characters'), findsNWidgets(2));
    await tester.enterText(key('code_field'), '7kq');
    await tap(tester, 'place_button');
    expect(repository.requests, isEmpty);

    await tester.enterText(key('code_field'), '7kq4');
    for (final (reason, text) in [
      ('wrong', 'This code is wrong'),
      ('blocked', 'too many wrong codes'),
    ]) {
      repository.errors.add(
        ApiError(
          code: .forbidden,
          message: 'No.',
          fieldErrors: {'venueCode': reason},
        ),
      );
      await tap(tester, 'place_button');
      expect(find.textContaining(text), findsOneWidget);
    }
    await tap(tester, 'place_button');
    expect(repository.requests.last.venueCode, VenueCode('7KQ4'));
    expect(find.text('Order 1: Sent'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, 'add_Lager');
    await tap(tester, 'cart_button');
    expect(find.text('7kq4'), findsOneWidget); // For another round.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('asks for the code when the server wants it', (tester) async {
    await pump(tester, language: 'sl');
    await tap(tester, 'add_Lager');
    await tap(tester, 'cart_button');
    expect(key('code_field'), findsNothing);
    repository.errors.add(
      ApiError(
        code: .forbidden,
        message: 'No.',
        fieldErrors: const {'venueCode': 'missing'},
      ),
    );
    await tap(tester, 'place_button');
    expect(find.text('Koda lokala'), findsOneWidget);
    expect(find.textContaining('štiri znake'), findsNWidgets(2));
  });

  testWidgets('a guest who collects the order needs no code', (tester) async {
    await pump(tester, isTakeaway: true, needsVenueCode: true);
    await tap(tester, 'add_Lager');
    await tap(tester, 'cart_button');
    expect(key('code_field'), findsNothing);
    await tester.enterText(key('name_field'), 'Eva');
    await tap(tester, 'place_button');
    expect(repository.requests.single.venueCode, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('waits for the answer, and refuses a long note', (tester) async {
    await pump(tester);
    await tap(tester, 'add_Lager');
    await tap(tester, 'cart_button');
    await tester.enterText(key('note_field'), 'x' * (maxOrderNoteLength + 1));
    await tester.pump();
    RealmButton place() => tester.widget(key('place_button'));
    expect(find.text('The note is too long.'), findsOneWidget);
    expect(place().onPressed, isNull);
    await tester.enterText(key('note_field'), '');
    await tester.pump();

    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(key('place_button'));
    await tester.pump();
    expect(place().onPressed, isNull);
    expect(find.byType(RealmSpinner), findsOneWidget);
    // The guest goes on reading the menu, and stays there.
    await tester.pageBack();
    await tester.pump(const Duration(seconds: 1));
    answer.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(key('mine_button'), findsOneWidget);
    expect(key('mine_list'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cannot order with an old code', (tester) async {
    repository.errors.add(ApiError(code: .notFound, message: 'Old.'));
    await pump(tester);
    expect(find.textContaining('no longer valid'), findsOneWidget);
    expect(key('add_Lager'), findsNothing);
    cart.setQuantity(CartItem(lager), 1);
    await tester.pumpAndSettle();
    await tap(tester, 'cart_button');
    expect(find.textContaining('no longer valid'), findsOneWidget);
    expect(tester.widget<RealmButton>(key('place_button')).onPressed, isNull);
    await tap(tester, 'less_Lager');
    expect(find.textContaining('no longer valid'), findsOneWidget);
    expect(find.text('Your order is empty.'), findsOneWidget);
  });

  testWidgets('fits on a small phone in every language', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final language in GuestLanguage.values) {
      final strings = OrderStrings.fromCode(language.name);
      expect(strings.name, language.name);
      await pump(tester, language: language.name, isTakeaway: true);
      await tap(tester, 'choose_Coffee');
      expect(find.text(strings.howMany(milk)), findsOneWidget);
      await tap(tester, 'option_Oat');
      await tap(tester, 'options_add_button');
      await tap(tester, 'cart_button');
      await tester.enterText(key('name_field'), 'Guest');
      await tap(tester, 'place_button');
      final order = repository.orders.values.last;
      final line = '${strings.order(order.number)}: ${strings.status(order)}';
      expect(find.text(line), findsOneWidget);
    }
  });

  test('says in every language how an order is doing', () {
    for (final language in GuestLanguage.values) {
      final strings = OrderStrings.fromCode(language.name);
      expect({
        for (final status in OrderStatus.values)
          for (final table in [
            const GuestTableDto(name: '12', zone: null),
            const GuestTableDto(name: 'Eva', zone: null, isTakeaway: true),
          ])
            strings.status(
              .new(
                id: 'order',
                number: 1,
                table: table,
                status: status,
                placedAt: DateTime.utc(2026),
                lines: [
                  .new(name: lager.name, quantity: 1, unitPrice: lager.price),
                ],
                note: null,
                total: lager.price,
              ),
            ),
      }, hasLength(7));
      expect(strings.howMany(milk), isNot(strings.howMany(extras)));
    }
  });

  testWidgets('meets accessibility guidelines, light and dark', (tester) async {
    final semantics = tester.ensureSemantics();
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    for (final brightness in Brightness.values) {
      await pump(tester, brightness: brightness, isTakeaway: true);
      await tap(tester, 'add_Lager');
      await tap(tester, 'cart_button');
      await check();
      await tap(tester, 'place_button');
      await check();
      await pump(tester, brightness: brightness, needsVenueCode: true);
      await tap(tester, 'add_Lager');
      await tap(tester, 'cart_button');
      await check();
      await tap(tester, 'place_button');
      await check();
      await pump(tester, brightness: brightness);
      await tap(tester, 'choose_Coffee');
      await tap(tester, 'option_Cow');
      await check();
      await tap(tester, 'options_add_button');
      await tap(tester, 'add_Lager');
      await check();
      await tap(tester, 'cart_button');
      repository.errors.add(menuChanged);
      await tap(tester, 'place_button');
      await check();
      await tap(tester, 'place_button');
      await check();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await check();
    }
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });

  // The last ones, because the real letters stay, and are too thin for the
  // contrast check.
  for (final (size, scale) in const [
    (Size(390, 844), 1.0),
    (Size(667, 375), 1.0),
    (Size(667, 375), 2.0),
    (Size(320, 568), 2.0),
  ]) {
    testWidgets('can always be sent at $size with text x$scale', (
      tester,
    ) async {
      await tester.runAsync(loadRealmFonts);
      await pump(tester, language: 'de', needsVenueCode: true);
      await tap(tester, 'add_Lager');
      await tap(tester, 'cart_button');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      await tap(tester, 'place_button');
      expect(key('message'), findsOneWidget); // The code is missing.
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      await tester.enterText(key('code_field'), '7KQ4');
      repository
        ..losesAnswer = true
        ..errors.add(offline);
      await tap(tester, 'place_button');
      expect(key('retry_button'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
    });
  }
}
