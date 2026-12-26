import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_menu_admin/tavern_menu_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample_menu.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_menu_admin_$name'));

void main() {
  late FakeMenuAdminRepository repository;
  late int refusals;
  setUp(() {
    repository = FakeMenuAdminRepository(sampleMenu);
    refusals = 0;
  });

  HappyHourDto happyHour({Set<String>? categoryIds}) => HappyHourDto(
    id: 'a',
    days: const {.monday, .friday},
    hours: .parse(opens: '17:00', closes: '19:00'),
    percentOff: 20,
    categoryIds: categoryIds,
  );

  void have(List<HappyHourDto> happyHours, {bool isOn = true}) =>
      repository.happyHours = HappyHoursDto(isOn: isOn, happyHours: happyHours);

  Future<void> pump(
    WidgetTester tester, {
    bool isAdmin = true,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = MenuAdminCubit(repository, onRefused: () => refusals++);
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
            child: MenuAdminScreen(isAdmin: isAdmin),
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

  Future<void> type(WidgetTester tester, String field, String text) async {
    await tester.enterText(_key('${field}_field'), text);
    await tester.pumpAndSettle(); // Scrolls to the field.
  }

  testWidgets('only admins see it, and only with a menu', (tester) async {
    await pump(tester, isAdmin: false);
    expect(find.text('Happy hour'), findsNothing);
    repository.menu = MenuDto(categories: const []);
    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    expect(find.text('Happy hour'), findsNothing);
  });

  testWidgets('adds one, once the form is right', (tester) async {
    await pump(tester);
    await tap(tester, 'add_happy_hour_button');
    await tap(tester, 'save_button');
    expect(find.text('Choose at least one day.'), findsOneWidget);
    expect(find.text('Enter a time such as 17:00.'), findsNWidgets(2));
    expect(find.text('Enter a whole number from 1 to 100.'), findsOneWidget);

    await tap(tester, 'day_friday');
    await type(tester, 'starts', '22:00');
    await type(tester, 'ends', '1:00');
    expect(find.text('It ends on the next day.'), findsOneWidget);
    await type(tester, 'percent', '101');
    await tap(tester, 'save_button');
    expect(repository.happyHours.happyHours, isEmpty);
    await type(tester, 'percent', '25');
    await tap(tester, 'category_drinks');
    await tap(tester, 'save_button');
    expect(
      repository.happyHours.happyHours.single,
      HappyHourDto(
        id: 'new-1',
        days: const {.friday},
        hours: .parse(opens: '22:00', closes: '01:00'),
        percentOff: 25,
        categoryIds: const {'drinks'},
      ),
    );
    expect(find.text('Fri 22:00–01:00'), findsOneWidget);
    expect(find.text('−25 % · Drinks'), findsOneWidget);
  });

  testWidgets('saving an unchanged one changes nothing', (tester) async {
    for (final categoryIds in [
      null,
      const {'food'},
    ]) {
      have([happyHour(categoryIds: categoryIds)]);
      await tester.pumpWidget(const SizedBox());
      await pump(tester);
      await tap(tester, 'happy_hour_menu_a');
      await tap(tester, 'edit');
      await tap(tester, 'save_button');
      expect(repository.happyHours.happyHours, [
        happyHour(categoryIds: categoryIds),
      ]);
    }
  });

  testWidgets('one for a deleted category never becomes the whole menu', (
    tester,
  ) async {
    have([
      happyHour(categoryIds: const {'gone'}),
    ]);
    await pump(tester);
    expect(find.text('−20 % · a category that is gone'), findsOneWidget);
    await tap(tester, 'happy_hour_menu_a');
    await tap(tester, 'edit');
    await tap(tester, 'save_button');
    expect(find.text('Choose what costs less.'), findsOneWidget);
    await tap(tester, 'whole_menu');
    await tap(tester, 'save_button');
    expect(repository.happyHours.happyHours, [happyHour()]);
  });

  testWidgets('deletes one, after a question', (tester) async {
    have([happyHour()]);
    await pump(tester);
    await tap(tester, 'happy_hour_menu_a');
    await tap(tester, 'delete');
    expect(find.textContaining('keep their prices'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(repository.happyHours.happyHours, isEmpty);
    expect(find.text('Mon, Fri 17:00–19:00'), findsNothing);
  });

  testWidgets('refreshing shows what another admin did', (tester) async {
    have([], isOn: false);
    await pump(tester);
    expect(_key('happy_hours_off'), findsOneWidget);
    have([happyHour()]);
    await tap(tester, 'refresh_button');
    expect(_key('happy_hours_off'), findsNothing);
    expect(find.text('Mon, Fri 17:00–19:00'), findsOneWidget);
  });

  testWidgets('says when they do not count, or are too many', (tester) async {
    have([happyHour()], isOn: false);
    await pump(tester);
    expect(_key('happy_hours_off'), findsOneWidget);
    await tap(tester, 'happy_hour_menu_a');
    await tap(tester, 'edit');
    repository.errors.add(
      ApiError(
        code: .conflict,
        message: 'Too many.',
        fieldErrors: const {'happyHours': 'tooMany'},
      ),
    );
    await tap(tester, 'save_button');
    expect(find.textContaining('20 of these already'), findsOneWidget);
    expect(_key('save_button'), findsOneWidget); // Still open.
  });

  testWidgets('a price of now is next to the regular one', (tester) async {
    repository.menu = sampleMenu.during([happyHour()]);
    await pump(tester);
    expect(find.text('€3.80 · now €3.04 · Gluten'), findsOneWidget);
    await tap(tester, 'item_menu_lager');
    await tap(tester, 'edit');
    expect(find.text('3.80'), findsOneWidget);
  });

  testWidgets('can retry, and hears when the server refuses', (tester) async {
    await pump(tester);
    // The menu loads, and what comes after it does not.
    have([happyHour()]);
    await tester.pumpWidget(const SizedBox());
    final menu = MenuAdminCubit(repository, onRefused: () => refusals++);
    addTearDown(menu.close);
    await menu.load();
    repository.errors.addAll([
      offline,
      ApiError(code: .forbidden, message: 'No.'),
    ]);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: RealmPage(
          child: BlocProvider.value(
            value: menu,
            child: const MenuAdminScreen(isAdmin: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_key('add_happy_hour_button'), findsNothing);
    await tap(tester, 'happy_hours_retry_button');
    expect(refusals, 1);
    await tap(tester, 'happy_hours_retry_button');
    expect(find.text('Mon, Fri 17:00–19:00'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    have([happyHour()]);
    await pump(tester);
    expect(find.text('Srečne urice'), findsOneWidget);
    expect(find.text('pon., pet. 17:00–19:00'), findsOneWidget);
    expect(find.text('−20 % · Celoten meni'), findsOneWidget);
  });

  for (final (brightness, size) in const [
    (Brightness.light, Size(390, 844)),
    (Brightness.dark, Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await tester.binding.setSurfaceSize(Size(size.width, 3000));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
      }

      have([happyHour()], isOn: false);
      await pump(tester, brightness: brightness, size: size);
      await tester.ensureVisible(_key('add_happy_hour_button'));
      await check();
      await tap(tester, 'add_happy_hour_button');
      await tap(tester, 'save_button'); // Shows the errors.
      await check();
      semantics.dispose();
    });
  }
}
