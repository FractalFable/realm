import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_tables/src/ui/tables_strings.dart';
import 'package:tavern_tables/tavern_tables.dart';

import '../sample_tables.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_tables_$name'));

void main() {
  late FakeTableRepository repository;
  late List<String> pages;
  late bool canPrint;
  setUp(() {
    pages = [];
    canPrint = true;
    repository = FakeTableRepository([
      sampleTable('1'),
      sampleTable('2', zone: 'Terrace'),
    ]);
  });

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = TablesCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: TablesScreen(
              venueName: 'Example Venue',
              link: (table) =>
                  Uri.parse('https://example.com/t/${table.code.value}'),
              onPrint: (page) {
                pages.add(page);
                return canPrint;
              },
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

  testWidgets('adds a table in a zone that is there already', (tester) async {
    await pump(tester);
    expect(find.text('Without an area'), findsOneWidget);
    await tap(tester, 'add_button');
    await tap(tester, 'save_button');
    expect(find.text('Enter up to 40 characters.'), findsOneWidget);
    await tester.enterText(_key('name_field'), ' 3 ');
    await tap(tester, 'zone_Terrace');
    repository.errors.add(ApiError(code: .conflict, message: 'Taken.'));
    await tap(tester, 'save_button');
    expect(find.textContaining('There is already a table'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(_key('edit_dialog'), findsNothing);
    final added = repository.tables.last;
    expect((added.name, added.zone), ('3', 'Terrace'));
  });

  testWidgets('nobody can type while it saves', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    await tester.enterText(_key('name_field'), '3');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(_key('save_button'));
    await tester.pump();
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText),
    )) {
      expect(field.focusNode.canRequestFocus, isFalse);
    }
    answer.complete();
    await tester.pumpAndSettle();
    expect(_key('edit_dialog'), findsNothing);
  });

  test('tells a name that is taken from a bill that is open', () {
    ApiError conflict(Map<String, String> fields) =>
        ApiError(code: .conflict, message: 'No.', fieldErrors: fields);
    for (final strings in TablesStrings.values) {
      expect(strings.explain(conflict(const {'name': 'taken'})), strings.taken);
      expect(
        strings.explain(conflict(const {'bill': 'open'})),
        strings.openBill,
      );
    }
  });

  testWidgets('takes a table out of its zone, and keeps the rest', (
    tester,
  ) async {
    const spot = TableSpot(x: 1, y: 2);
    repository.tables = [
      sampleTable('1'),
      sampleTable('2', zone: 'Terrace', spot: spot),
    ];
    await pump(tester);
    final old = repository.tables.last;
    await tap(tester, 'menu_t2');
    await tap(tester, 'edit');
    await tester.enterText(_key('zone_field'), ' ');
    await tap(tester, 'save_button');
    expect(repository.tables.last.zone, isNull);
    expect(repository.tables.last.code, old.code);
    expect(repository.tables.last.spot, spot);
    expect(find.text('Without an area'), findsNothing);
  });

  testWidgets('a new code and deleting ask first', (tester) async {
    await pump(tester);
    final old = repository.tables.first.code;
    await tap(tester, 'menu_t1');
    await tap(tester, 'newCode');
    await tap(tester, 'cancel_button');
    expect(repository.tables.first.code, old);
    await tap(tester, 'menu_t1');
    await tap(tester, 'newCode');
    await tap(tester, 'confirm_button');
    expect(repository.tables.first.code, isNot(old));

    await tap(tester, 'menu_t1');
    await tap(tester, 'delete');
    repository.errors.add(offline);
    await tap(tester, 'confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'menu_t1');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(repository.tables.single.id, 't2');
  });

  testWidgets('prints nothing while a new code is on its way', (tester) async {
    await pump(tester);
    final answer = Completer<void>();
    await tap(tester, 'menu_t1');
    await tap(tester, 'newCode');
    repository.delay = answer.future;
    await tester.tap(_key('confirm_button'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(_key('print_all_button'), findsNothing);
    answer.complete();
    await tester.pumpAndSettle();
    expect(_key('print_all_button'), findsOneWidget);
  });

  testWidgets('prints one card or all, and says when it cannot', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'menu_t2');
    await tap(tester, 'print');
    expect('<section>'.allMatches(pages.single), hasLength(1));
    expect(pages.single, contains('Terrace'));
    canPrint = false;
    await tap(tester, 'print_all_button');
    expect('<section>'.allMatches(pages.last), hasLength(2));
    expect(find.textContaining('blocked the new tab'), findsOneWidget);
  });

  testWidgets('starts empty, can retry, and speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository
      ..tables = const []
      ..errors.add(offline);
    await pump(tester);
    await tap(tester, 'retry_button');
    expect(find.textContaining('Miz še ni.'), findsOneWidget);
    expect(_key('print_all_button'), findsNothing);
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
      await tap(tester, 'menu_t2');
      await check();
      await tap(tester, 'edit');
      await tester.enterText(_key('name_field'), '');
      await tap(tester, 'save_button'); // Shows an error.
      await check();
      semantics.dispose();
    });
  }
}
