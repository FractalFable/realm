import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_stock/src/ui/stock_controls.dart';
import 'package:tavern_stock/src/ui/stock_strings.dart';
import 'package:tavern_stock/tavern_stock.dart';

import '../sample_stock.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_stock_$name'));

void main() {
  late FakeStockRepository repository;
  setUp(() => repository = sampleRepository());

  Future<void> pump(
    WidgetTester tester, {
    bool isAdmin = true,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = StockCubit(repository, onRefused: () {});
    addTearDown(() => unawaited(cubit.close()));
    unawaited(cubit.refresh());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: StockScreen(
              isAdmin: isAdmin,
              venueName: 'Example Venue',
              onPrint: (_) => true,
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

  StockLevel level(String id) =>
      repository.items.singleWhere((item) => item.id == id).level;

  testWidgets('shows what is there, and what is urgent first', (tester) async {
    await pump(tester, size: const Size(390, 1600));
    double top(String id) => tester.getTopLeft(_key('count_$id')).dy;
    final order = ['water', 'stout', 'tonic', 'cola', 'lager'];
    expect([...order]..sort((a, b) => top(a).compareTo(top(b))), order);
    expect(find.text('Out of stock'), findsOneWidget);
    expect(find.text('Should be empty'), findsOneWidget);
    expect(find.text('Running low'), findsOneWidget);
    expect(find.text('48 pieces'), findsOneWidget);
    expect(find.text('3 full'), findsOneWidget);
    expect(find.text('Open: 34.5 of 50 l'), findsOneWidget);
    expect(find.text('Open: 0 of 50 l'), findsOneWidget);
  });

  testWidgets('counts a keg, and stays open on an error', (tester) async {
    await pump(tester);
    await tap(tester, 'count_lager');
    await tap(tester, 'save_button');
    expect(find.text('A whole number, such as 24'), findsOneWidget);
    expect(find.text('Such as 0.5'), findsOneWidget);
    await tester.enterText(_key('count_field'), '2');
    await tester.enterText(_key('open_field'), '50.1'); // More than fits.
    await tap(tester, 'save_button');
    expect(find.text('Such as 0.5'), findsOneWidget);
    await tester.enterText(_key('open_field'), '12,5');
    repository.errors.add(offline);
    await tap(tester, 'save_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(_key('form_dialog'), findsNothing);
    expect(level('lager'), const StockLevel(inStock: 2, openMl: 12500));
  });

  testWidgets('counts pieces, and adds a delivery', (tester) async {
    await pump(tester);
    await tap(tester, 'count_cola');
    expect(_key('open_field'), findsNothing);
    await tester.enterText(_key('count_field'), '0');
    await tap(tester, 'save_button');
    expect(level('cola').inStock, 0);
    await tap(tester, 'receive_cola');
    await tester.enterText(_key('count_field'), '0');
    await tap(tester, 'save_button');
    expect(find.text('A whole number, such as 24'), findsOneWidget);
    await tester.enterText(_key('count_field'), '24');
    await tap(tester, 'save_button');
    expect(find.text('24 pieces'), findsOneWidget);
  });

  testWidgets('opens the next keg, and asks if the old one is not empty', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'open_stout');
    expect(level('stout'), const StockLevel(inStock: 1, openMl: 50000));
    await tap(tester, 'open_lager');
    expect(find.textContaining('no longer counted: 34.5 l'), findsOneWidget);
    await tap(tester, 'cancel_button');
    expect(level('lager').inStock, 3);
    await tap(tester, 'open_lager');
    repository.errors.add(
      ApiError(
        code: .conflict,
        message: 'Changed.',
        fieldErrors: const {'inStock': 'changed'},
      ),
    );
    await tap(tester, 'confirm_button');
    expect(find.textContaining('A colleague was faster'), findsOneWidget);
    expect(level('lager').inStock, 3);
  });

  testWidgets('an admin adds a keg for items on the menu', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    await tap(tester, 'save_button');
    expect(find.text('Enter up to 60 characters.'), findsOneWidget);
    await tester.enterText(_key('name_field'), ' Stout ');
    await tester.enterText(_key('container_field'), '30');
    await tester.enterText(_key('low_field'), '2');
    await tester.enterText(_key('fill_field'), '2');
    await tap(tester, 'save_button');
    expect(find.textContaining('above the one for the warning'), findsOne);
    await tester.enterText(_key('fill_field'), '6');
    await tester.enterText(_key('supplier_field'), ' Brewery ');
    expect(_key('pick_supplier'), findsNothing); // There is none yet.
    for (final (id, litres) in [('lager', '0.5'), ('small-lager', '0,3')]) {
      await tap(tester, 'add_use');
      await tap(tester, 'use_$id');
      await tester.enterText(_key('amount_$id'), litres);
    }
    await tap(tester, 'remove_lager');
    await tap(tester, 'save_button');
    expect(_key('form_dialog'), findsNothing);
    expect(
      repository.items.last,
      StockItemDto(
        id: 'new-1',
        name: 'Stout',
        containerMl: 30000,
        level: const StockLevel(inStock: 0),
        lowAt: 2,
        uses: const [StockUseDto(itemId: 'small-lager', amount: 300)],
        ordering: const StockOrderingDto(supplier: 'Brewery', fillTo: 6),
      ),
    );
  });

  testWidgets('an admin adds pieces, changes and deletes them', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    await tester.enterText(_key('name_field'), 'Lager bottles');
    await tap(tester, 'add_use');
    await tap(tester, 'use_lager');
    await tester.enterText(_key('amount_lager'), '0.5');
    await tap(tester, 'kind_pieces');
    expect(_key('container_field'), findsNothing);
    await tap(tester, 'save_button');
    final added = repository.items.last;
    expect((added.containerMl, added.uses.single.amount), (null, 1));

    await tap(tester, 'menu_lager');
    await tap(tester, 'edit');
    expect(_key('kind_pieces'), findsNothing);
    expect(find.widgetWithText(RealmTextField, '50'), findsOneWidget);
    expect(find.widgetWithText(RealmTextField, '0.5'), findsOneWidget);
    await tester.enterText(_key('name_field'), 'Lager 50');
    await tap(tester, 'save_button');
    expect(repository.items[1].name, 'Lager 50');
    expect(repository.items[1].level, keg('lager').level);

    await tap(tester, 'menu_lager');
    await tap(tester, 'delete');
    await tap(tester, 'cancel_button');
    expect(repository.items, hasLength(6));
    await tap(tester, 'menu_lager');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(repository.items, hasLength(5));
  });

  testWidgets('the form copes with a menu that is missing or has changed', (
    tester,
  ) async {
    MenuItemDto small(String id) => MenuItemDto(
      id: id,
      name: LocalizedText(const {'en': 'Small'}),
      price: Money(minorUnits: 200, currencyCode: 'EUR'),
    );
    await pump(tester);
    repository.errors.add(offline);
    await tap(tester, 'add_button');
    await tester.enterText(_key('name_field'), 'Stout');
    await tester.enterText(_key('container_field'), '30');
    await tap(tester, 'retry_menu');
    await tap(tester, 'add_use');
    await tap(tester, 'use_lager');
    await tester.enterText(_key('amount_lager'), '0.5');
    // An admin takes the lager off the menu, and adds two small ones.
    repository
      ..menu = MenuDto(
        categories: [
          for (final name in ['Beer', 'Wine'])
            MenuCategoryDto(
              id: name,
              name: LocalizedText({'en': name}),
              items: [small('small-$name')],
            ),
        ],
      )
      ..errors.add(
        ApiError(
          code: .notFound,
          message: 'Gone.',
          fieldErrors: const {'uses': 'notFound'},
        ),
      );
    // The first time, the menu cannot be fetched again either.
    repository.errors
      ..add(repository.errors.single)
      ..insertAll(1, [offline, offline]);
    await tap(tester, 'save_button');
    expect(find.textContaining('Remove it and save again'), findsOneWidget);
    expect(_key('amount_lager'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(find.textContaining('Remove it and save again'), findsOneWidget);
    expect(find.textContaining('No longer on the menu: '), findsOneWidget);
    await tap(tester, 'remove_lager');
    await tap(tester, 'add_use');
    expect(find.text('Small (Beer)'), findsOneWidget);
    await tester.tap(find.text('Small (Wine)'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('amount_small-Wine'), '0.1');
    await tap(tester, 'save_button');
    expect(repository.items.last.uses.single.itemId, 'small-Wine');
  });

  testWidgets('an admin says what choices and extras use', (tester) async {
    final menu = repository.menu;
    MenuOptionDto option(String id, String name) => MenuOptionDto(
      id: id,
      name: LocalizedText({'en': name}),
      price: Money(minorUnits: 0, currencyCode: 'EUR'),
    );
    OptionGroupDto group(String id, String name, List<MenuOptionDto> options) =>
        OptionGroupDto(
          id: id,
          name: LocalizedText({'en': name}),
          min: 0,
          max: 1,
          options: options,
        );
    final withOptions = MenuDto(
      categories: [
        MenuCategoryDto(
          id: 'beer',
          name: LocalizedText(const {'en': 'Beer'}),
          items: [
            for (final (id, groupId) in [('lager', 'size'), ('ale', 'mug')])
              MenuItemDto(
                id: id,
                name: LocalizedText({'en': id}),
                price: Money(minorUnits: 300, currencyCode: 'EUR'),
                optionGroupIds: [groupId],
              ),
          ],
        ),
      ],
      optionGroups: [
        group('size', 'Size', [option('large', 'Large')]),
        group('mug', 'Size', [option('mug-large', 'Large')]),
        group('top', 'Top', [option('lemon', 'Lemonade')]),
      ],
    );
    repository.menu = withOptions;
    await pump(tester, size: const Size(390, 1200));
    Future<void> edit() async {
      await tap(tester, 'menu_lager');
      await tap(tester, 'edit');
    }

    List<StockOptionUseDto> saved() => repository.items[1].optionUses;
    const large = StockOptionUseDto(optionId: 'large', amount: 200);
    const lemon = StockOptionUseDto(optionId: 'lemon', amount: 100);

    await edit();
    await tap(tester, 'add_option_use');
    // Two sizes are called the same, so they say for what.
    expect(find.text('Size: Large (ale)'), findsOneWidget);
    expect(find.text('Size: Large (lager)'), findsOneWidget);
    await tester.tap(_key('use_option_large'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('amount_option_large'), '0.2');
    await tap(tester, 'add_option_use');
    expect(_key('use_option_large'), findsNothing);
    await tester.tap(find.text('Top: Lemonade'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('amount_option_lemon'), '0.1');
    await tap(tester, 'save_button');
    expect(saved(), [large, lemon]);
    expect(repository.items[1].uses, keg('lager').uses);

    // Without any choices on the menu, what they use stays as it is.
    repository.menu = menu;
    await edit();
    expect(_key('add_option_use'), findsNothing);
    expect(_key('amount_option_large'), findsNothing);
    await tap(tester, 'save_button');
    expect(saved(), [large, lemon]);

    repository.menu = withOptions;
    await edit();
    expect(find.widgetWithText(RealmTextField, '0.2'), findsOneWidget);
    await tap(tester, 'remove_option_large');
    await tap(tester, 'save_button');
    expect(saved(), [lemon]);
  });

  testWidgets('only admins see what they may change', (tester) async {
    await pump(tester, isAdmin: false);
    expect(_key('add_button'), findsNothing);
    expect(_key('menu_lager'), findsNothing);
    expect(_key('count_lager'), findsOneWidget);
  });

  testWidgets('closes the form when the person may not do it any more', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'count_cola');
    await tester.enterText(_key('count_field'), '1');
    repository.errors.add(refusal);
    await tap(tester, 'save_button');
    expect(_key('form_dialog'), findsNothing);
  });

  testWidgets('can retry, and says when the numbers are old', (tester) async {
    repository
      ..errors.add(offline)
      ..items = [];
    await pump(tester, isAdmin: false);
    await tap(tester, 'retry_button');
    expect(find.textContaining('An admin can add'), findsOneWidget);
    repository.errors.add(offline);
    unawaited(
      BlocProvider.of<StockCubit>(tester.element(find.byType(ListView)))
          .refresh(),
    );
    await tester.pumpAndSettle();
    expect(_key('stale'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester, size: const Size(390, 1600));
    expect(find.text('Odprt: 34,5 od 50 l'), findsOneWidget);
    expect(find.text('Kosov: 48'), findsOneWidget);
  });

  test('an open bottle never holds more than it can', () {
    final bottle = StockItemDto(
      id: 'gin',
      name: 'Gin',
      containerMl: 750,
      level: const StockLevel(inStock: 0, openMl: 750),
      lowAt: 0,
      uses: const [],
    );
    expect(StockStrings.en.open(bottle), 'Open: 0.75 of 0.75 l');
    final poured = bottle.withLevel(const StockLevel(inStock: 0, openMl: 710));
    expect(StockStrings.en.open(poured), 'Open: 0.7 of 0.75 l');
  });

  test('reads the numbers that people type', () {
    for (final (text, ml) in [
      ('50', 50000),
      (' 0.5 ', 500),
      ('0,04', 40),
      ('0.333', 333),
      ('0', 0),
      ('0.3333', null),
      ('.5', null),
      ('-1', null),
      ('', null),
    ]) {
      expect(parseLitres(text), ml, reason: text);
      if (ml != null) {
        expect(parseLitres(StockStrings.sl.litres(ml)), ml);
        expect(parseLitres(StockStrings.en.litres(ml)), ml);
      }
    }
    expect(parseCount(' 24 '), 24);
    for (final text in ['', '-1', '2.5', '1234567890']) {
      expect(parseCount(text), isNull, reason: text);
    }
  });

  test('explains every refusal of the server', () {
    ApiError error(ApiErrorCode code, [String? field]) =>
        ApiError(code: code, message: 'No.', fieldErrors: {?field: 'x'});
    for (final strings in StockStrings.values) {
      for (final (error, text) in [
        (error(.conflict, 'inStock'), strings.changed),
        (error(.conflict, 'name'), strings.taken),
        (error(.notFound, 'uses'), strings.itemGone),
        (error(.notFound), strings.gone),
        (error(.validationFailed, 'count'), strings.tooMany),
        (error(.internalError), strings.failed),
      ]) {
        expect(strings.explain(error), text);
      }
    }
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
      await check();
      await tap(tester, 'count_lager');
      await tap(tester, 'save_button'); // Shows errors.
      await check();
      await tap(tester, 'cancel_button');
      await tap(tester, 'open_lager');
      await check();
      await tap(tester, 'cancel_button');
      await tap(tester, 'menu_lager');
      await tap(tester, 'edit');
      await tester.enterText(_key('name_field'), '');
      await tap(tester, 'save_button'); // Shows an error.
      await check();
      semantics.dispose();
    });
  }

  testWidgets('says in full what to count in large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, size: const Size(320, 568)); // Fails if it overflows.
    await tap(tester, 'count_lager');
    final semantics = tester.ensureSemantics();
    for (final (text, id) in [
      (StockStrings.en.fullNow, 'count_field'),
      (StockStrings.en.openNow, 'open_field'),
    ]) {
      expect(find.text(text), findsOneWidget);
      final node = tester.getSemantics(_key(id)).getSemanticsData();
      expect(node.label, text);
      expect(node.flagsCollection.isTextField, isTrue);
      // The browser finds the field by this name.
      expect(node.identifier, 'tavern_stock_$id');
    }
    semantics.dispose();
  });

  testWidgets('nobody can type while it saves', (tester) async {
    await pump(tester);
    await tap(tester, 'receive_lager');
    await tester.enterText(find.byType(RealmTextField), '2');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(_key('save_button'));
    await tester.pump();
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isFalse);
    expect(field.focusNode.canRequestFocus, isFalse);
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(StockFormDialog), findsNothing);
  });
}
