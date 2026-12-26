import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_menu_admin/tavern_menu_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample_menu.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_menu_admin_$name'));

final _change = MenuImportResult(
  added: 12,
  changed: 3,
  removed: [
    LocalizedText(const {'en': 'Cider', 'sl': 'Jabolčnik'}),
    LocalizedText(const {'en': 'Stout'}),
  ],
  hasChanges: true,
  basis: 'one',
);

void main() {
  late FakeMenuAdminRepository repository;
  late FakeSpreadsheetFiles files;
  setUp(() {
    repository = FakeMenuAdminRepository(sampleMenu)..importResult = _change;
    files = FakeSpreadsheetFiles()
      ..next = PickedFile(name: 'new.csv', bytes: utf8.encode('č'));
  });

  Future<void> pump(
    WidgetTester tester, {
    bool isAdmin = true,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = MenuAdminCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: MenuAdminScreen(isAdmin: isAdmin, files: files),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  bool canImport(WidgetTester tester) =>
      tester.widget<RealmButton>(_key('import_confirm_button')).onPressed !=
      null;

  testWidgets('only admins see it', (tester) async {
    await pump(tester, isAdmin: false);
    expect(_key('import_button'), findsNothing);
  });

  testWidgets('shows what a file does before it is imported', (tester) async {
    await pump(tester);
    await tap(tester, 'import_button');
    expect(canImport(tester), isFalse);
    await tap(tester, 'choose_file_button');
    expect(find.text('new.csv'), findsOneWidget);
    expect(find.text('New items: 12'), findsOneWidget);
    expect(find.text('Changed items: 3'), findsOneWidget);
    expect(find.text('Items that leave the menu: 2'), findsOneWidget);
    expect(find.text('Cider, Stout'), findsOneWidget);
    expect(repository.imports.single.text, 'č');
    expect(repository.imports.single.accepted, isNull);

    await tap(tester, 'import_confirm_button');
    expect(repository.imports.last.accepted, _change);
    expect(_key('import_dialog'), findsNothing);
    expect(find.text('The menu is imported.'), findsOneWidget);
  });

  testWidgets('looks again when the file becomes the whole menu', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'import_button');
    await tap(tester, 'whole_menu_switch');
    expect(repository.imports, isEmpty);
    await tap(tester, 'choose_file_button');
    await tap(tester, 'whole_menu_switch');
    expect(
      [for (final request in repository.imports) request.isWholeMenu],
      [true, false],
    );
  });

  testWidgets('asks again if the menu has changed meanwhile', (tester) async {
    await pump(tester);
    await tap(tester, 'import_button');
    await tap(tester, 'choose_file_button');
    repository.importResult = _change.copyWith(basis: 'two');
    await tap(tester, 'import_confirm_button');
    expect(find.textContaining('changed meanwhile'), findsOneWidget);
    await tap(tester, 'import_confirm_button');
    expect(_key('import_dialog'), findsNothing);
  });

  testWidgets('says what happens to categories and to the order', (
    tester,
  ) async {
    repository.importResult = MenuImportResult(
      changedCategories: 2,
      removedCategories: [
        LocalizedText(const {'en': 'Teas'}),
      ],
      hasChanges: true,
    );
    await pump(tester);
    await tap(tester, 'import_button');
    await tap(tester, 'choose_file_button');
    expect(
      find.text('Categories with another name or station: 2'),
      findsOneWidget,
    );
    expect(find.text('Teas'), findsOneWidget);
    expect(find.textContaining('order of the file'), findsNothing);
    await tap(tester, 'whole_menu_switch');
    expect(find.textContaining('order of the file'), findsOneWidget);
  });

  testWidgets('trying again after a lost answer blames nobody', (tester) async {
    await pump(tester);
    await tap(tester, 'import_button');
    await tap(tester, 'choose_file_button');
    // The import happened, but the answer never came.
    repository
      ..errors.add(offline)
      ..importResult = const MenuImportResult();
    await tap(tester, 'import_confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'import_confirm_button');
    expect(find.textContaining('already like this file'), findsOneWidget);
    expect(find.textContaining('meanwhile'), findsNothing);
  });

  testWidgets('names every mistake, and does not import', (tester) async {
    repository.importResult = const MenuImportResult(
      problems: [
        MenuImportProblem(.noRows),
        MenuImportProblem(.missingColumn, column: 'price'),
        MenuImportProblem(.empty, row: 7, column: 'allergens'),
      ],
    );
    await pump(tester);
    await tap(tester, 'import_button');
    await tap(tester, 'choose_file_button');
    expect(
      find.text('There are no items below the first row.'),
      findsOneWidget,
    );
    expect(find.text('price: this column is missing.'), findsOneWidget);
    expect(find.text('Row 7, allergens: this cell is empty.'), findsOneWidget);
    expect(canImport(tester), isFalse);
  });

  testWidgets('a file without changes, and a lost connection', (tester) async {
    repository.importResult = const MenuImportResult();
    await pump(tester);
    await tap(tester, 'import_button');
    await tap(tester, 'choose_file_button');
    expect(find.textContaining('already like this file'), findsOneWidget);
    expect(canImport(tester), isFalse);

    repository.errors.add(offline);
    await tap(tester, 'choose_file_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
  });

  testWidgets('a file that is no text never goes to the server', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'import_button');
    for (final bytes in [
      Uint8List.fromList([0x50, 0xe8, 0x20]),
      null,
    ]) {
      files.next = PickedFile(name: 'menu.xlsx', bytes: bytes);
      await tap(tester, 'choose_file_button');
      expect(find.textContaining('as CSV with UTF-8'), findsOneWidget);
    }
    files.next = null; // The person closes the window for files.
    await tap(tester, 'choose_file_button');
    expect(repository.imports, isEmpty);
    expect(canImport(tester), isFalse);
  });

  testWidgets('downloads the menu, or an example', (tester) async {
    await pump(tester);
    await tap(tester, 'import_button');
    await tap(tester, 'download_button');
    expect(files.saved['menu.csv'], contains('House lager'));
    final columns = files.saved['menu.csv']!.split('\r\n').first.split(',');
    for (final GuestLanguage(:name) in GuestLanguage.values) {
      expect(columns, contains('name_$name'));
    }
    await tap(tester, 'cancel_button');

    repository.menu = MenuDto(
      categories: [sampleMenu.categories.first.copyWith(items: const [])],
    );
    await tap(tester, 'refresh_button');
    await tap(tester, 'import_button');
    await tap(tester, 'download_button');
    final (:rows, :problems) = readMenuCsv(
      files.saved['menu.csv']!,
      menuCurrency: null,
    );
    expect(problems, isEmpty);
    expect(rows, hasLength(2));
  });

  testWidgets('says it in Slovenian, with commas for decimals', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    await tap(tester, 'import_button');
    await tap(tester, 'choose_file_button');
    expect(find.text('Jabolčnik, Stout'), findsOneWidget);
    await tap(tester, 'download_button');
    expect(files.saved['menu.csv'], contains(';3,80;EUR;'));
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets('meets the accessibility guidelines ($brightness)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await tap(tester, 'import_button');
      await tap(tester, 'choose_file_button');
      for (final guideline in [
        androidTapTargetGuideline,
        iOSTapTargetGuideline,
        labeledTapTargetGuideline,
        textContrastGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(guideline));
      }
      semantics.dispose();
    });
  }
}
