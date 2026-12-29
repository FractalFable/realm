import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_events/tavern_events.dart';
import 'package:tavern_guest/src/app.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_menu/tavern_menu.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_push_device/tavern_push_device.dart';
import 'package:tavern_reservations/tavern_reservations.dart';
import 'package:tavern_songs/tavern_songs.dart';
import 'package:tavern_trivia/tavern_trivia.dart';
import 'package:tavern_venue/tavern_venue.dart';

final _menu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText(const {'en': 'Drinks', 'sl': 'Pijače'}),
      items: [
        MenuItemDto(
          id: 'lemonade',
          name: LocalizedText(const {'en': 'Lemonade', 'sl': 'Limonada'}),
          price: Money(minorUnits: 290, currencyCode: 'EUR'),
        ),
      ],
    ),
  ],
);

void main() {
  final pages = <Uri>[];
  Future<void> pump(
    WidgetTester tester, {
    Key? key,
    String name = 'Example Venue',
    int color = 0xFF6B2D5C,
    Brightness brightness = .light,
    bool onlineOrdering = false,
    bool takeaway = false,
    bool venueCode = false,
    bool songRequests = false,
    bool reservations = false,
    bool payments = false,
    bool events = false,
    bool trivia = false,
    bool isBoard = false,
    String? language,
    OrderTokenStore? tokens,
    ReservationTokenStore? reservationTokens,
    SavedText? savedCart,
    SavedText? savedLanguage,
    String? tableCode,
    PushDevice? pushDevice,
    GuestOrderRepository? orders,
    FakeReservationRepository? tables,
    List<MenuDto>? menus,
  }) async {
    await tester.pumpWidget(
      TavernGuestApp(
        key: key ?? UniqueKey(),
        venueRepository: FakeVenueRepository(
          openingHours: [
            Future.value(
              Ok(
                OpeningHoursDto(
                  weekly: {
                    for (final day in Weekday.values)
                      day: [
                        OpeningPeriod.parse(opens: '10:00', closes: '22:00'),
                      ],
                  },
                ),
              ),
            ),
          ],
        ),
        menuRepository: FakeMenuRepository([
          for (final menu in menus ?? [_menu]) Future.value(Ok(menu)),
        ]),
        eventRepository: FakeEventRepository(
          Ok(
            EventsDto(
              events: [
                EventDto(
                  id: 'quiz',
                  title: LocalizedText(const {'en': 'Quiz', 'sl': 'Kviz'}),
                  description: null,
                  time: EventTime(day: DateTime.now(), startsAt: 1439),
                  photo: null,
                  isPublished: true,
                ),
              ],
              galleries: const [],
            ),
          ),
        ),
        triviaRepository: FakeTriviaRepository(
          TriviaGameDto(
            id: 'g1',
            phase: .lobby,
            number: 0,
            count: 10,
            question: null,
            teams: 1,
            answered: 0,
            scores: const [],
            mine: null,
          ),
        ),
        orderRepository: orders ?? FakeGuestOrderRepository(),
        songRepository: FakeSongRepository(),
        reservationRepository: tables ?? FakeReservationRepository(),
        reservationTokens: reservationTokens ?? .inMemory(),
        orderTokens: tokens ?? .inMemory(),
        savedCart: savedCart ?? .inMemory(),
        savedLanguage: savedLanguage ?? .inMemory(),
        pushDevice: pushDevice ?? FakePushDevice(),
        openPaymentPage: pages.add,
        tableCode: tableCode,
        showsQuizBoard: isBoard,
        languageCode: language,
        bootstrap: VenueBootstrap(
          branding: VenueBranding(name: name, primaryColorArgb: color),
          capabilities: VenueCapabilities(
            onlineOrderingEnabled: onlineOrdering,
            takeawayEnabled: takeaway,
            venueCodeEnabled: venueCode,
            paymentsEnabled: payments,
            eventsEnabled: events,
            triviaEnabled: trivia,
            songRequestsEnabled: songRequests,
            reservationsEnabled: reservations,
          ),
        ),
        brightness: brightness,
      ),
    );
    await tester.pumpAndSettle();
  }

  RealmStyle style(WidgetTester tester) => RealmStyle.of(
    tester.element(find.byKey(const ValueKey('tavern_guest_scaffold'))),
  );

  testWidgets("uses the venue's name and color, light and dark", (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Example Venue'), findsOneWidget);
    final light = style(tester);
    expect(light.brightness, Brightness.light);

    await pump(
      tester,
      name: 'Second Venue',
      color: 0xFF1B5E20,
      brightness: .dark,
    );
    expect(find.text('Second Venue'), findsOneWidget);
    expect(style(tester).brightness, Brightness.dark);
    expect(style(tester).colors.brand, isNot(light.colors.brand));
  });

  testWidgets('an open menu follows what the venue turns on and off', (
    tester,
  ) async {
    const button = ValueKey('tavern_events_button');
    for (final isOn in [true, false, true]) {
      await pump(
        tester,
        key: const ValueKey('app'),
        events: isOn,
        trivia: !isOn,
        songRequests: isOn,
        reservations: isOn,
      );
      expect(find.byKey(button), isOn ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a change does not lose what a guest types to get a table', (
    tester,
  ) async {
    final tables = FakeReservationRepository([
      ReservationDayDto(date: DateTime.utc(2026, 6, 19), times: const [1140]),
    ]);
    final tokens = ReservationTokenStore.inMemory();
    Future<void> show({required bool events, required bool reservations}) =>
        pump(
          tester,
          key: const ValueKey('app'),
          events: events,
          reservations: reservations,
          tables: tables,
          reservationTokens: tokens,
        );
    const events = ValueKey('tavern_events_button');
    const button = ValueKey('tavern_reservations_button');
    await show(events: false, reservations: true);
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    final name = find.byKey(const ValueKey('tavern_reservations_name_field'));
    await tester.enterText(name, 'Ana');
    await show(events: true, reservations: false);
    expect(find.text('Ana'), findsOneWidget);
    expect(find.byKey(events, skipOffstage: false), findsNothing);
    // The app follows once the page is closed.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(events), findsOneWidget);
    expect(find.byKey(button), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a change does not lose an order without an answer', (
    tester,
  ) async {
    final orders = FakeGuestOrderRepository();
    final cart = SavedText.inMemory();
    final tokens = OrderTokenStore.inMemory();
    Future<void> show({required bool events}) => pump(
      tester,
      key: const ValueKey('app'),
      onlineOrdering: true,
      events: events,
      tableCode: 'code-of-the-table',
      orders: orders,
      savedCart: cart,
      tokens: tokens,
    );
    Future<void> tap(String key) async {
      await tester.tap(find.byKey(ValueKey('tavern_order_$key')));
      await tester.pumpAndSettle();
    }

    const button = ValueKey('tavern_events_button');
    await show(events: false);
    await tap('add_lemonade');
    await tap('cart_button');
    orders.errors.add(ApiError(code: .networkError, message: 'Offline.'));
    await tap('place_button');
    await show(events: true);
    expect(find.byKey(button, skipOffstage: false), findsNothing);
    await tap('retry_button');
    // The same order again, and then the app follows.
    expect(orders.requests, hasLength(2));
    expect(orders.requests.last.token, orders.requests.first.token);
    expect(find.byKey(button, skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offers to pay online only if the venue takes it', (
    tester,
  ) async {
    final orders = FakeGuestOrderRepository()
      ..bill = GuestBillDto(
        total: Money(minorUnits: 290, currencyCode: 'EUR'),
        due: Money(minorUnits: 290, currencyCode: 'EUR'),
      );
    final tokens = OrderTokenStore.inMemory()..add(.random());
    final bar = find.byKey(const ValueKey('tavern_order_bill_button'));
    for (final payments in [false, true]) {
      await pump(
        tester,
        onlineOrdering: true,
        payments: payments,
        tableCode: 'code-of-the-table',
        orders: orders,
        tokens: tokens,
      );
      expect(bar, payments ? findsOneWidget : findsNothing);
    }
    await tester.tap(bar);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('tavern_order_email_field')),
      'guest@example.com',
    );
    await tester.tap(find.byKey(const ValueKey('tavern_order_pay_button')));
    await tester.pumpAndSettle();
    expect(pages, [Uri.https('example.com', '/pay')]);
  });

  testWidgets('guests reach the whole menu on a phone on its side', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(640, 320)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      onlineOrdering: true,
      payments: true,
      events: true,
      tableCode: 'code-of-the-table',
      orders: FakeGuestOrderRepository()
        ..bill = GuestBillDto(
          total: Money(minorUnits: 290, currencyCode: 'EUR'),
          due: Money(minorUnits: 290, currencyCode: 'EUR'),
        ),
      tokens: .inMemory()..add(.random()),
    );
    // It scrolls with the menu, which needs the room on a small phone.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('tavern_guest_scroll')),
        matching: find.byKey(const ValueKey('tavern_order_bill_button')),
      ),
      findsOneWidget,
    );
    final item = find.byKey(const ValueKey('tavern_menu_item_lemonade'));
    // Wherever the finger is, everything scrolls together.
    await tester.dragFrom(const Offset(320, 200), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getRect(item).bottom, lessThan(260));
    expect(
      find.byKey(const ValueKey('tavern_order_bill_button')).hitTestable(),
      findsNothing,
    );
    await tester.dragFrom(const Offset(320, 200), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('tavern_order_bill_button')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('shows events only if the venue publishes them', (tester) async {
    final button = find.byKey(const ValueKey('tavern_events_button'));
    await pump(tester);
    expect(button, findsNothing);
    await pump(tester, events: true);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Quiz'), findsOneWidget);
  });

  testWidgets('plays the quiz only from a table, where there is one', (
    tester,
  ) async {
    final button = find.byKey(const ValueKey('tavern_trivia_button'));
    await pump(tester, trivia: true);
    expect(button, findsNothing);
    await pump(tester, tableCode: 'code-of-the-table');
    expect(button, findsNothing);
    await pump(tester, trivia: true, tableCode: 'code-of-the-table');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tavern_trivia_page')), findsOneWidget);
  });

  testWidgets('a big screen shows only the quiz', (tester) async {
    final board = find.byKey(const ValueKey('tavern_trivia_board'));
    final menu = find.byKey(const ValueKey('tavern_guest_scaffold'));
    await pump(tester, trivia: true, isBoard: true);
    expect((board.evaluate().length, menu.evaluate().length), (1, 0));
    await pump(tester, trivia: true, isBoard: true, language: 'sl');
    expect(find.textContaining('Skenirajte'), findsOneWidget);
    expect(languageIn(Uri.parse('https://example.com/quiz?lang=sl')), 'sl');
    expect(languageIn(Uri.parse('https://example.com/quiz')), isNull);
    await pump(tester, isBoard: true);
    expect((board.evaluate().length, menu.evaluate().length), (0, 1));
    expect(isQuizBoard(Uri.parse('https://example.com/quiz')), isTrue);
    expect(isQuizBoard(Uri.parse('https://example.com/t/quiz')), isFalse);
  });

  testWidgets('takes song requests only at a table, if the venue wants them', (
    tester,
  ) async {
    final button = find.byKey(const ValueKey('tavern_songs_button'));
    await pump(tester, tableCode: 'code-of-the-table');
    expect(button, findsNothing);
    await pump(tester, songRequests: true);
    expect(button, findsNothing);
    // Also if guests can only look at the menu.
    await pump(
      tester,
      songRequests: true,
      venueCode: true,
      tableCode: 'code-of-the-table',
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('tavern_songs_code_field')),
      findsOneWidget,
    );
  });

  testWidgets('shows the menu and switches language', (tester) async {
    await pump(tester);
    expect(find.text('Lemonade'), findsOneWidget);
    expect(find.text('Open today 10:00–22:00'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('tavern_guest_language_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tavern_guest_language_sl')));
    await tester.pumpAndSettle();
    expect(find.text('Limonada'), findsOneWidget);
    expect(find.text('English'), findsNothing);
    expect(find.text('Danes odprto 10:00–22:00'), findsOneWidget);
  });

  testWidgets('tells screen readers which language it speaks', (tester) async {
    await pump(tester, onlineOrdering: true, tableCode: 'code-of-the-table');
    expect(tester.platformDispatcher.applicationLocale, const Locale('en'));
    await tester.tap(
      find.byKey(const ValueKey('tavern_guest_language_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tavern_guest_language_sl')));
    await tester.pumpAndSettle();
    expect(tester.platformDispatcher.applicationLocale, const Locale('sl'));
    await tester.tap(find.byKey(const ValueKey('tavern_order_add_lemonade')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tavern_order_cart_button')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Nazaj'), findsOneWidget);
    final labels = RealmLabels.of(tester.element(find.byTooltip('Nazaj')));
    expect(labels.dismiss, 'Opusti');
    expect(labels.close, 'Zapri');
  });

  testWidgets('offers every language, and keeps untranslated texts', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final semantics = tester.ensureSemantics();
    final saved = SavedText.inMemory();
    await pump(tester, savedLanguage: saved);
    for (final (language, hours) in [
      (GuestLanguage.de, 'Heute geöffnet 10:00–22:00'),
      (GuestLanguage.it, 'Aperto oggi 10:00–22:00'),
      (GuestLanguage.hr, 'Danas otvoreno 10:00–22:00'),
    ]) {
      await tester.tap(
        find.byKey(const ValueKey('tavern_guest_language_button')),
      );
      await tester.pumpAndSettle();
      for (final GuestLanguage(:name) in GuestLanguage.values) {
        expect(
          find.byKey(ValueKey('tavern_guest_language_$name')).hitTestable(),
          findsOneWidget,
        );
        expect(MenuLanguage.fromCode(name).name, name);
      }
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(
        find.byKey(ValueKey('tavern_guest_language_${language.name}')),
      );
      await tester.pumpAndSettle();
      expect(find.text(hours), findsOneWidget);
      await tester.tap(find.text(language.ownName));
      await tester.pumpAndSettle();
      for (final GuestLanguage(:name, :ownName) in GuestLanguage.values) {
        final node = tester.getSemantics(
          find.byKey(ValueKey('tavern_guest_language_$name')),
        );
        expect(
          node,
          isSemantics(
            label: ownName,
            isSelected: name == language.name,
            hasTapAction: true,
          ),
        );
        expect(node.getSemanticsData().locale, Locale(name));
      }
      await tester.tap(find.text(language.ownName).first);
      await tester.pumpAndSettle();
      expect(find.text('Lemonade'), findsOneWidget);
      expect(saved.read(), language.name);
    }
    semantics.dispose();
  });

  testWidgets("starts in the browser's language", (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    expect(find.text('Limonada'), findsOneWidget);
  });

  test('finds the code of a table in the address', () {
    for (final (address, code) in [
      ('https://example.com/t/abc', 'abc'),
      ('https://example.com/t/abc#/', 'abc'),
      ('https://example.com/', null),
      ('https://example.com/t', null),
      ('https://example.com/x/abc', null),
    ]) {
      expect(tableCodeIn(Uri.parse(address)), code, reason: address);
    }
  });

  const add = ValueKey('tavern_order_add_lemonade');

  testWidgets('orders only from a table, where the venue takes orders', (
    tester,
  ) async {
    await pump(tester, onlineOrdering: true);
    expect(find.byKey(add), findsNothing);
    await pump(tester, tableCode: 'code-of-the-table');
    expect(find.byKey(add), findsNothing);
    final old = FakeGuestOrderRepository()
      ..errors.add(ApiError(code: .notFound, message: 'Old.'));
    await pump(
      tester,
      onlineOrdering: true,
      tableCode: 'code-of-an-old-card',
      orders: old,
    );
    expect(old.errors, isEmpty);
    expect(find.byKey(add), findsNothing);
    expect(find.text('Lemonade'), findsOneWidget);
  });

  testWidgets('asks for the code of the venue only if it wants one', (
    tester,
  ) async {
    for (final venueCode in [true, false]) {
      await pump(
        tester,
        onlineOrdering: true,
        venueCode: venueCode,
        tableCode: 'code-of-the-table',
      );
      await tester.tap(find.byKey(add));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tavern_order_cart_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('tavern_order_code_field')),
        venueCode ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('keeps cart, code and language when the page loads again', (
    tester,
  ) async {
    final cart = SavedText.inMemory();
    final language = SavedText.inMemory();
    Future<void> load() => pump(
      tester,
      onlineOrdering: true,
      venueCode: true,
      tableCode: 'code-of-the-table',
      savedCart: cart,
      savedLanguage: language,
    );
    final open = find.byKey(const ValueKey('tavern_order_cart_button'));
    final code = find.byKey(const ValueKey('tavern_order_code_field'));
    await load();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slovenščina'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(add));
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.enterText(code, '7KQ4');
    await load();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('Limonada'), findsOneWidget);
    expect(find.descendant(of: code, matching: find.text('7KQ4')), findsOne);
  });

  testWidgets('takes orders without a table only if the venue wants them, and '
      'while it is open', (tester) async {
    await pump(tester, takeaway: true);
    expect(find.byKey(add), findsNothing);

    final orders = FakeGuestOrderRepository()
      ..errors.add(ApiError(code: .networkError, message: 'Offline.'));
    await pump(tester, onlineOrdering: true, takeaway: true, orders: orders);
    // Nobody knows yet whether it is open.
    expect(find.byKey(add), findsNothing);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.byKey(add), findsOneWidget);
    expect(
      find.byKey(const ValueKey('tavern_order_call_waiter_button')),
      findsNothing,
    );
    await tester.tap(find.byKey(add));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tavern_order_cart_button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('tavern_order_name_field')),
      'Eva',
    );
    await tester.tap(find.byKey(const ValueKey('tavern_order_place_button')));
    await tester.pumpAndSettle();
    expect(orders.requests.single.pickupName, 'Eva');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(add), findsOneWidget);

    // The page hears of it at once when the server refuses an order.
    await tester.tap(find.byKey(add));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tavern_order_cart_button')));
    await tester.pumpAndSettle();
    orders
      ..takeaway = const TakeawayDto(isVenueOpen: false, isPaused: false)
      ..errors.add(
        ApiError(
          code: .conflict,
          message: 'Closed.',
          fieldErrors: const {'takeaway': 'closed'},
        ),
      );
    await tester.tap(find.byKey(const ValueKey('tavern_order_place_button')));
    await tester.pumpAndSettle();
    // At the top of the page and at the button.
    expect(find.textContaining('We are closed now.'), findsNWidgets(2));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(add), findsNothing);
    expect(find.textContaining('We are closed now.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a guest who takes away can put the phone away', (tester) async {
    final orders = FakeGuestOrderRepository()..noticeKey = 'server-key';
    final token = OrderToken.random();
    await orders.place(
      PlaceOrderRequest(
        pickupName: 'Eva',
        token: token,
        items: [OrderItemRequest(itemId: 'lemonade', quantity: 1)],
        note: null,
        expectedTotal: Money(minorUnits: 290, currencyCode: 'EUR'),
      ),
    );
    await pump(
      tester,
      onlineOrdering: true,
      takeaway: true,
      orders: orders,
      tokens: OrderTokenStore.inMemory()..add(token),
      language: 'sl',
    );
    await tester.tap(find.byKey(const ValueKey('tavern_order_mine_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tavern_order_notices_switch')));
    await tester.pumpAndSettle();
    expect(orders.notices!.tokens, [token]);
    expect(orders.notices!.language, GuestLanguage.sl);
    expect(find.textContaining('Stran lahko zdaj zaprete'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('shows the new price after the menu changed, then orders', (
    tester,
  ) async {
    final orders = FakeGuestOrderRepository();
    final dearer = MenuDto(
      categories: [
        for (final category in _menu.categories)
          category.copyWith(
            items: [
              for (final item in category.items)
                item.copyWith(
                  price: Money(minorUnits: 300, currencyCode: 'EUR'),
                ),
            ],
          ),
      ],
    );
    await pump(
      tester,
      onlineOrdering: true,
      tableCode: 'code-of-the-table',
      orders: orders,
      menus: [_menu, dearer],
    );
    Future<void> tap(String key) async {
      await tester.tap(find.byKey(ValueKey('tavern_order_$key')));
      await tester.pumpAndSettle();
    }

    await tap('add_lemonade');
    await tap('cart_button');
    orders.errors.add(ApiError(code: .conflict, message: 'Changed.'));
    await tap('place_button');
    expect(find.text('Total: €3.00'), findsOneWidget);
    await tap('place_button');
    expect(orders.requests.last.expectedTotal.minorUnits, 300);
    expect(find.text('Order 1: Sent'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('lunch that is over leaves a cart only with a word', (
    tester,
  ) async {
    final over = _menu.copyWith(
      categories: [
        _menu.categories.single.copyWith(
          hours: [
            WeeklyHoursDto(
              days: const {.monday},
              hours: .parse(opens: '11:00', closes: '15:00'),
            ),
          ],
          isServedNow: false,
        ),
      ],
    );
    final orders = FakeGuestOrderRepository();
    await pump(
      tester,
      onlineOrdering: true,
      tableCode: 'code-of-the-table',
      orders: orders,
      menus: [_menu, over],
    );
    Future<void> tap(String id) async {
      await tester.tap(find.byKey(ValueKey('tavern_order_$id')));
      await tester.pumpAndSettle();
    }

    await tap('add_lemonade');
    await tester.pump(MenuScreen.refreshEvery);
    await tester.pumpAndSettle();
    expect(find.textContaining('Not served now'), findsOneWidget);
    await tap('cart_button');
    orders.errors.add(
      ApiError(
        code: .conflict,
        message: 'Too late.',
        fieldErrors: const {'items': 'notServed'},
      ),
    );
    await tap('place_button');
    expect(find.textContaining('is not served at this time'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Not served now'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('calls the waiter only from a table that takes orders', (
    tester,
  ) async {
    const button = ValueKey('tavern_order_call_waiter_button');
    await pump(tester, onlineOrdering: true);
    expect(find.byKey(button), findsNothing);
    await pump(tester, tableCode: 'code-of-the-table');
    expect(find.byKey(button), findsNothing);

    final orders = FakeGuestOrderRepository()..calls.add(.bill);
    await pump(
      tester,
      onlineOrdering: true,
      tableCode: 'code-of-the-table',
      orders: orders,
    );
    // Somebody else at the table asked for it.
    expect(find.text('The bill is on the way'), findsOneWidget);
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(orders.calls, TableCallKind.values.toSet());
    expect(find.text('The waiter is on the way'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('meets accessibility guidelines on phone and desktop', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      await tester.binding.setSurfaceSize(size);
      await pump(tester, onlineOrdering: true, tableCode: 'code-of-the-table');
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    semantics.dispose();
  });

  testWidgets('guests reserve a table only if the venue takes reservations', (
    tester,
  ) async {
    const button = ValueKey('tavern_reservations_button');
    final token = OrderToken.random();
    final tables = FakeReservationRepository();
    tables.reservations[token] = MyReservationDto(
      token: token,
      at: DateTime.utc(2026, 6, 19, 19),
      guests: 2,
      status: .accepted,
    );
    ReservationTokenStore tokens() => .inMemory()..add(token);
    await pump(tester, tables: tables);
    expect(find.byKey(button), findsNothing);
    expect(tables.fetches, 0);

    // Who has one keeps it, but cannot ask for another.
    await pump(tester, tables: tables, reservationTokens: tokens());
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(find.text('Fri 19 June, 19:00 · 2 people'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Reserve another table'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Staff change their mind.
    tables.answer(token, .declined);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Reservations'), findsOneWidget);
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(find.textContaining('we have no table'), findsOneWidget);
    tables.answer(token, .accepted);
    expect(find.textContaining('cannot reserve a table'), findsOneWidget);

    await pump(
      tester,
      reservations: true,
      tableCode: 'abc123def456',
      tables: tables,
      reservationTokens: tokens(),
    );
    expect(find.text('Table reserved'), findsOneWidget);
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(find.text('Fri 19 June, 19:00 · 2 people'), findsOneWidget);
    // It asks again while a reservation is open.
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
