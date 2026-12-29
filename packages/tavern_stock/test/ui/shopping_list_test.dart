import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_stock/src/print/shopping_page.dart';
import 'package:tavern_stock/src/shopping_list.dart';
import 'package:tavern_stock/tavern_stock.dart';

import '../sample_stock.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_stock_$name'));

StockItemDto _item(
  String name, {
  String? supplier,
  int? fillTo,
  int inStock = 1,
  int? containerMl,
}) => StockItemDto(
  id: name,
  name: name,
  containerMl: containerMl,
  level: StockLevel(inStock: inStock),
  lowAt: 5,
  uses: const [],
  ordering: StockOrderingDto(supplier: supplier, fillTo: fillTo),
);

final _items = [
  _item('Ale keg', supplier: 'Brewery', fillTo: 6, containerMl: 50000),
  _item('Cola', supplier: 'Wholesaler & Sons', fillTo: 48),
  _item('Gin', supplier: 'Wholesaler & Sons', fillTo: 9, inStock: 6),
  _item('Lager keg', supplier: 'brewery', containerMl: 30000),
  _item('Peanuts', fillTo: 20, inStock: -2),
];

void main() {
  late FakeStockRepository repository;
  late StockCubit cubit;
  late List<String> pages;
  late bool canPrint;
  setUp(() {
    repository = sampleRepository()..items = _items;
    pages = [];
    canPrint = true;
  });

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
    bool isAdmin = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    cubit = StockCubit(repository, onRefused: () {});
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
              onPrint: (html) {
                pages.add(html);
                return canPrint;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'shopping_button');
  }

  /// Answers what the app asks the clipboard, and returns what it got.
  List<String?> watchClipboard(WidgetTester tester, {bool works = true}) {
    final copied = <String?>[];
    Future<Object?> answer(MethodCall call) async {
      if (call.method == 'Clipboard.setData') {
        if (!works) {
          throw PlatformException(code: 'copy_fail');
        }
        copied.add(
          (call.arguments as Map<Object?, Object?>)['text'] as String?,
        );
      }
      return null;
    }

    void listen(Future<Object?> Function(MethodCall call)? handler) => tester
        .binding
        .defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, handler);
    listen(answer);
    addTearDown(() => listen(null));
    return copied;
  }

  test('makes a list for each supplier, and those without one come last', () {
    expect(
      [
        for (final list in shoppingLists(StockListDto(_items)))
          (list.supplier, [for (final item in list.items) item.name].join(' ')),
      ],
      [
        ('Brewery', 'Ale keg Lager keg'),
        ('Wholesaler & Sons', 'Cola'),
        (null, 'Peanuts'),
      ],
    );
    expect(suppliersOf(StockListDto(_items)), ['Brewery', 'Wholesaler & Sons']);
  });

  testWidgets('shows and copies what to get', (tester) async {
    final copied = watchClipboard(tester);
    await open(tester);
    expect(find.text('Shopping list (4)'), findsOneWidget);
    expect(find.text('47 ×'), findsOneWidget);
    expect(find.text('20 ×'), findsOneWidget); // -2 is an estimate.
    expect(find.text('How many?'), findsOneWidget);
    expect(find.textContaining('An admin can say who'), findsOneWidget);
    await tap(tester, 'copy_0');
    expect(copied, ['5 × Ale keg (50 l)\nLager keg (30 l)']);
    expect(find.text('Copied'), findsOneWidget);

    // Somebody sells an ale: that is no longer what was copied.
    repository.items = [
      _item(
        'Ale keg',
        supplier: 'Brewery',
        fillTo: 6,
        inStock: 0,
        containerMl: 50000,
      ),
    ];
    unawaited(cubit.refresh());
    await tester.pumpAndSettle();
    expect(find.text('Copied'), findsNothing);
    expect(find.text('6 ×'), findsOneWidget);
    expect(find.textContaining('An admin can say who'), findsNothing);

    repository.items = [];
    unawaited(cubit.refresh());
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing is running low'), findsOneWidget);
    await tap(tester, 'close_button');
    expect(_key('shopping_dialog'), findsNothing);
    expect(_key('shopping_button'), findsNothing); // Nothing is counted.
  });

  testWidgets('says when it cannot copy or print, and when it is old', (
    tester,
  ) async {
    watchClipboard(tester, works: false);
    canPrint = false;
    await open(tester);
    await tap(tester, 'copy_1');
    expect(find.textContaining('did not allow copying'), findsOneWidget);
    expect(find.text('Copied'), findsNothing);
    await tap(tester, 'print_1');
    expect(find.textContaining('blocked the new tab'), findsOneWidget);
    canPrint = true;
    await tap(tester, 'print_1');
    expect(_key('shopping_problem'), findsNothing);
    expect(pages.last, contains('Wholesaler &amp; Sons'));
    expect(pages.last, isNot(contains('Ale keg')));
    repository.errors.add(offline);
    unawaited(cubit.refresh());
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: _key('shopping_dialog'),
        matching: find.textContaining('connection is lost'),
      ),
      findsOneWidget,
    );
  });

  test('prints one list, and escapes it', () {
    final [_, _, rest] = shoppingLists(
      StockListDto([..._items, _item('<b>Ice</b>')]),
    );
    final page = shoppingPage(
      rest,
      venueName: 'Fish & Chips',
      day: DateTime(2030, 1, 2),
      strings: .sl,
    );
    for (final text in [
      'lang="sl"',
      'Fish &amp; Chips, 2. 1. 2030',
      'Nabavni seznam: Brez dobavitelja',
      '<td>20</td><td>Peanuts</td><td>-2</td>',
      '<td><span class="blank"></span></td><td>&lt;b&gt;Ice&lt;&#47;b&gt;</td>',
    ]) {
      expect(page, contains(text));
    }
  });

  testWidgets('an admin picks a supplier that is there already', (
    tester,
  ) async {
    await open(tester, isAdmin: true);
    await tap(tester, 'close_button');
    await tap(tester, 'menu_Cola');
    await tap(tester, 'edit');
    await tap(tester, 'pick_supplier');
    await tap(tester, 'supplier_0');
    await tap(tester, 'save_button');
    expect(
      repository.items[1].ordering,
      const StockOrderingDto(supplier: 'Brewery', fillTo: 48),
    );
  });

  for (final (brightness, seed, size, scale) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844), 1.0),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800), 1.0),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568), 1.0),
    (Brightness.light, 0xFF1B5E20, Size(568, 320), 2.0),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      tester.platformDispatcher
        ..localeTestValue = const Locale('sl')
        ..textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final semantics = tester.ensureSemantics();
      await open(tester, brightness: brightness, seed: seed, size: size);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      semantics.dispose();
    });
  }
}
