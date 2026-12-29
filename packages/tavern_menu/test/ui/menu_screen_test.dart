import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_menu/tavern_menu.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample_menu.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    List<ApiResult<MenuDto>> results, {
    MenuLanguage language = .en,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
  }) async {
    final cubit = MenuCubit(
      FakeMenuRepository([for (final result in results) Future.value(result)]),
    );
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: VenueBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: MenuScreen(language: language),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows prices, allergens, and sold-out items', (tester) async {
    await pump(tester, [Ok(sampleMenu)]);
    expect(find.text('Drinks'), findsOneWidget);
    expect(find.text('€3.80'), findsNWidgets(2));
    expect(find.text('Contains: Gluten, Milk'), findsOneWidget);
    expect(find.text('Sold out'), findsOneWidget);
  });

  testWidgets('shows what guests can choose, and sells out with it', (
    tester,
  ) async {
    await pump(tester, [Ok(coffeeMenu)]);
    expect(find.text('Milk: Cow (Milk), Oat +€0.40 (Gluten)'), findsOneWidget);
    expect(find.text('Extras: Nuts +€0.50 (Nuts)'), findsOneWidget);
    expect(find.text('Sold out'), findsNothing);

    final soldOut = coffeeMenu.copyWith(
      optionGroups: [
        for (final group in coffeeMenu.optionGroups)
          group.withOptions([
            for (final option in group.options)
              option.withAvailability(isAvailable: false),
          ]),
      ],
    );
    await tester.pumpWidget(const SizedBox());
    await pump(tester, [Ok(soldOut)]);
    expect(find.text('Sold out'), findsOneWidget);
    expect(find.textContaining('Milk:'), findsNothing);
  });

  testWidgets('speaks Slovenian', (tester) async {
    await pump(tester, [Ok(sampleMenu)], language: .sl);
    expect(find.text('Pijače'), findsOneWidget);
    expect(find.text('3,80\u00A0€'), findsNWidgets(2));
    expect(find.text('Vsebuje: Gluten, Mleko'), findsOneWidget);
    expect(find.text('Razprodano'), findsOneWidget);
  });

  testWidgets('has its texts in every language', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (language, contains, soldOut, price) in [
      (MenuLanguage.de, 'Enthält: Gluten, Milch', 'Ausverkauft', '3,80'),
      (MenuLanguage.it, 'Contiene: Glutine, Latte', 'Esaurito', '3,80'),
      (MenuLanguage.hr, 'Sadrži: Gluten, Mlijeko', 'Rasprodano', '3,80'),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, [Ok(sampleMenu)], language: language);
      expect(find.text(contains), findsOneWidget);
      expect(find.text(soldOut), findsOneWidget);
      expect(find.text('$price\u00A0€'), findsNWidgets(2));
      // The venue has not translated these.
      expect(find.text('Lager'), findsOneWidget);
    }
    expect(
      MenuLanguage.values.map((language) => language.name),
      GuestLanguage.values.map((language) => language.name),
    );
  });

  testWidgets('hides items with a chosen allergen', (tester) async {
    await pump(tester, [Ok(sampleMenu)]);
    await tester.tap(find.byKey(const ValueKey('tavern_menu_avoid_gluten')));
    await tester.pumpAndSettle();
    expect(find.text('Lager'), findsNothing);
    expect(find.text('Kitchen'), findsNothing);
    expect(find.text('Lemonade'), findsOneWidget);
  });

  testWidgets('offers a retry after a failure', (tester) async {
    await pump(tester, [
      Err(ApiError(code: .networkError, message: 'Offline.')),
      Ok(sampleMenu),
    ]);
    expect(find.text('We could not load the menu.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tavern_menu_retry_button')));
    await tester.pumpAndSettle();
    expect(find.text('Lager'), findsOneWidget);
  });

  testWidgets('explains an empty menu', (tester) async {
    await pump(tester, [Ok(MenuDto(categories: const []))]);
    expect(find.text('The menu is empty right now.'), findsOneWidget);
  });

  testWidgets('treats categories without items as an empty menu', (
    tester,
  ) async {
    final category = sampleMenu.categories.first.copyWith(items: const []);
    await pump(tester, [
      Ok(MenuDto(categories: [category])),
    ]);
    expect(find.text('The menu is empty right now.'), findsOneWidget);
  });

  testWidgets('warns about allergies even if none are declared', (
    tester,
  ) async {
    final category = sampleMenu.categories.first;
    await pump(tester, [
      Ok(
        MenuDto(
          categories: [
            category.copyWith(items: [category.items.last]),
          ],
        ),
      ),
    ]);
    expect(find.byType(RealmChip), findsNothing);
    expect(find.text('Allergies? Please also tell our staff.'), findsOneWidget);
  });

  test('formats currencies by their ISO 4217 decimal places', () {
    String price(int minorUnits, String code) => MenuLanguage.en.price(
      Money(minorUnits: minorUnits, currencyCode: code),
    );
    expect(price(38000, 'RSD'), contains('380.00'));
    expect(price(380, 'JPY'), contains('380'));
    expect(price(380, 'JPY'), isNot(contains('.')));
  });

  for (final (brightness, seed, size) in [
    (Brightness.light, 0xFF6B2D5C, const Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, const Size(1280, 800)),
  ]) {
    testWidgets('meets accessibility guidelines, ${brightness.name}', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pump(tester, [Ok(sampleMenu)], brightness: brightness, seed: seed);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }

  group('hours of a category', () {
    final menu = sampleMenu.copyWith(
      categories: [
        sampleMenu.categories.first.copyWith(
          hours: [
            WeeklyHoursDto(
              days: const {.monday, .tuesday, .wednesday},
              hours: .parse(opens: '11:00', closes: '15:00'),
            ),
            WeeklyHoursDto(
              days: const {.sunday},
              hours: .parse(opens: '10:00', closes: '14:00'),
            ),
          ],
        ),
        sampleMenu.categories.last,
      ],
    );
    // 18 June 2029 is a Monday.
    MenuDto at(int hour) => menu.servedAt(DateTime.utc(2029, 6, 18, hour));
    double top(WidgetTester tester, String text) =>
        tester.getTopLeft(find.text(text)).dy;

    testWidgets('say when it is served, and what is comes first', (
      tester,
    ) async {
      const hours = 'Mon–Wed 11:00–15:00; Sun 10:00–14:00';
      await pump(tester, [Ok(at(12))]);
      expect(find.text(hours), findsOneWidget);
      expect(top(tester, 'Drinks'), lessThan(top(tester, 'Kitchen')));

      await tester.pumpWidget(const SizedBox());
      await pump(tester, [Ok(at(16))]);
      expect(find.text('Not served now · $hours'), findsOneWidget);
      expect(top(tester, 'Drinks'), greaterThan(top(tester, 'Kitchen')));
      expect(find.text('€3.80'), findsNWidgets(2));
      expect(find.text('Sold out'), findsOneWidget); // That one really is.
    });

    testWidgets('have texts that fit a small phone in every language', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final language in MenuLanguage.values) {
        expect(language.days, hasLength(7));
        await tester.pumpWidget(const SizedBox());
        await pump(tester, [Ok(at(16))], language: language);
        await tester.scrollUntilVisible(
          find.textContaining(language.notServed),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('come and go while the menu is open', (tester) async {
      await pump(tester, [Ok(at(10)), Ok(at(11)), Ok(at(11))]);
      expect(find.textContaining('Not served now'), findsOneWidget);
      // What is open above it may still offer something of this menu.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator))
        ..push(
          PageRouteBuilder<void>(
            opaque: false,
            pageBuilder: (_, _, _) => const SizedBox(),
          ),
        );
      await tester.pumpAndSettle();
      await tester.pump(MenuScreen.refreshEvery);
      await tester.pumpAndSettle();
      expect(find.textContaining('Not served now'), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      await tester.pump(MenuScreen.refreshEvery);
      await tester.pumpAndSettle();
      expect(find.textContaining('Not served now'), findsNothing);
    });
  });

  testWidgets('a happy hour shows both prices', (tester) async {
    final semantics = tester.ensureSemantics();
    final now = sampleMenu.during([
      HappyHourDto(
        id: 'a',
        days: const {.monday},
        hours: .parse(opens: '17:00', closes: '19:00'),
        percentOff: 50,
        categoryIds: const {'drinks'},
      ),
    ]);
    await pump(tester, [Ok(now)]);
    expect(find.text('€1.90'), findsOneWidget); // The other is sold out.
    expect(find.text('€3.80'), findsNWidgets(2)); // One is crossed out.
    expect(
      find.bySemanticsLabel(RegExp('€1.90\ninstead of €3.80')),
      findsOneWidget,
    );
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });
}
