import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_activity/src/ui/activity_strings.dart';
import 'package:tavern_activity/tavern_activity.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample_activity.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_activity_$name'));

void main() {
  late FakeActivityRepository repository;
  setUp(
    () => repository = FakeActivityRepository(
      entries: sampleEntries(),
      people: people,
      pageSize: 100, // All of them.
    ),
  );

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.localeTestValue = locale;
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final cubit = ActivityCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            child: BlocProvider.value(
              value: cubit,
              child: ActivityScreen(clock: () => now),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('says who did what, and what it cost', (tester) async {
    await pump(tester, size: const Size(800, 9000));
    for (final text in [
      ...['Today', 'Yesterday', '20% off 5 items', '-€4.40'],
      ...['Discount taken back: 2 × Lager', '+€0.76', 'Removed 1 × Lager'],
      ...['Table 12, Terrace, order 41', 'Order cancelled'],
      ...['Takeaway: Eva, order 40', 'Payment undone', 'By card', 'Refund'],
      ...['Reason: Cold soup', 'In cash', '€22.00', 'Counted: Lager keg'],
      ...['Full ones: −1, in the open one: −4.5 l', 'As expected'],
      ...['Opened the next: Lager keg', 'Delivery: Cola bottles'],
      ...['Pieces: +24', 'API key saved: Online payments'],
      ...['API key deleted: AI assistant', 'Ana, 19:38', 'Bor, 18:01'],
      ...['Added to the menu: Lager', 'Price: €3.80', 'Before: Pale lager'],
      ...['Changed on the menu: Lager', 'Price: €4.00, before: €3.80'],
      'Changed: description, category, allergens, choices and extras',
      ...['Deleted from the menu: Lager', 'Category added: Drinks'],
      ...['Category changed: Drinks', 'Changed: who makes it'],
      ...['Category deleted: Drinks', 'Choices added: Milk'],
      ...['Choices changed: Milk', 'Choices deleted: Milk'],
      'Changed: how many to pick, what to pick from',
      ...['Sold out: Lager', 'Available again: Lager'],
      ...['Menu imported from a spreadsheet', 'Changed: 3, removed: 1'],
      ...['Happy hour added: 50% off', 'Happy hour changed: 50% off'],
      ...['Mon, Fri, 17:00–19:00, the whole menu'],
      ...['Mon, Fri, 17:00–19:00, some categories'],
      'Happy hour deleted: 50% off',
      ...['Turned on: Takeaway', 'Changed: time zone', 'Turned off: Quiz'],
      ...['Changed: Weather forecast', 'Changed: place, weather service'],
      'Branding changed: Example Venue',
      ...['Before: Example Bar', 'Changed: color, tagline'],
      ...['Branding changed: Example Bar', 'Changed: name, color'],
      ...['New logo', 'Logo removed', 'Floor plan changed'],
      'Opening hours of the normal week changed',
      'Opening hours of special days changed',
      ...[
        'Table added: 12, Terrace',
        'Table changed: 12, Terrace',
        'Before: 7',
      ],
      ...['Table deleted: 12, Terrace', 'New QR code for table 12, Terrace'],
      ...['New code for guests', 'Till settings changed'],
      ...['Account added: Cene', 'Not an admin', 'Name changed: Cene K.'],
      ...['Before: Cene', 'Rights changed: Cene K.', 'Admin'],
      ...['Blocked from signing in: Cene K.', 'Can sign in again: Cene K.'],
      ...['New invite link: Cene K.', 'Sign-out time changed'],
      'After 60 minutes',
    ]) {
      expect(find.text(text), findsAtLeast(1), reason: text);
    }
    expect(find.textContaining('Unknown, '), findsOneWidget);
    expect(find.textContaining(' and 2 more'), findsOneWidget);
    expect(_key('more_button'), findsNothing);
  });

  testWidgets('in Slovenian too', (tester) async {
    await pump(tester, size: const Size(800, 9000), locale: const Locale('sl'));
    for (final text in [
      ...['Dejavnost', 'Danes', 'Včeraj', '20 % popusta: 5 postavk'],
      ...['Odstranjeno: 1 × Pivo', 'Miza 12, Terrace, naročilo 41'],
      ...['Polnih: −1, v načetem: −4,5 l', 'Razlog: Cold soup'],
      ...['Novo na meniju: Pivo', 'Spremenjeni: 3, odstranjeni: 1'],
      'Spremenjeno: ime, barva',
    ]) {
      expect(find.text(text), findsAtLeast(1), reason: text);
    }
    expect(find.textContaining(' in še 2'), findsOneWidget);
    // Only the English name is another one.
    expect(find.textContaining('ime v drugem jeziku, opis'), findsOneWidget);
  });

  test('has a text for everything that people do', () {
    final entries = sampleEntries();
    expect({for (final entry in entries) entry.kind}, {...ActivityKind.values});
    for (final strings in ActivityStrings.values) {
      for (final entry in entries) {
        final what = strings.what(entry);
        expect(what, isNot(entry.kind.name));
        expect(what, isNot(contains('?')));
      }
    }
  });

  testWidgets('shows one person, one kind of thing, or neither', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, _key('person_field'));
    await tap(tester, _key('person_a2'));
    expect(find.textContaining('Bor, '), findsAtLeast(1));
    expect(find.textContaining('Ana, '), findsNothing);
    await tap(tester, _key('group_field'));
    await tap(tester, _key('group_stock'));
    expect(find.text('There is nothing like this.'), findsOneWidget);
    await tap(tester, _key('person_field'));
    await tap(tester, _key('person_all'));
    expect(find.text('Delivery: Cola bottles'), findsOneWidget);
    expect(repository.requests.last.group?.name, 'stock');
    expect(repository.requests.last.accountId, isNull);
  });

  testWidgets('empty, unreachable, and older ones', (tester) async {
    final entries = repository.entries;
    repository = FakeActivityRepository(people: people, pageSize: 2)
      ..errors.add(offline);
    await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, _key('retry_button'));
    expect(find.textContaining('Nothing here yet.'), findsOneWidget);
    repository.entries = entries;
    await tap(tester, _key('refresh_button'));
    expect(find.text('20% off 5 items'), findsOneWidget);
    expect(find.text('Removed 1 × Lager'), findsNothing);
    repository.errors.add(offline);
    await tap(tester, _key('more_button'));
    expect(find.byKey(const ValueKey('realm_toast')), findsOneWidget);
    expect(find.text('20% off 5 items'), findsOneWidget);
    await tap(tester, _key('more_button'));
    expect(find.text('Removed 1 × Lager'), findsOneWidget);
  });

  for (final (brightness, seed, size, textScale, locale) in [
    (Brightness.light, 0xFF6B2D5C, const Size(390, 844), 1.0, 'en'),
    (Brightness.dark, 0xFF6B2D5C, const Size(1280, 800), 1.0, 'en'),
    (Brightness.light, 0xFFFFD54F, const Size(1280, 800), 1.0, 'sl'),
    (Brightness.dark, 0xFFFFD54F, const Size(320, 640), 2.0, 'sl'),
    (Brightness.light, 0xFF6B2D5C, const Size(640, 320), 2.0, 'sl'),
  ]) {
    testWidgets('is accessible: $brightness, $seed, $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        textScale: textScale,
        locale: Locale(locale),
      );
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await check();
      await tester.scrollUntilVisible(
        _key('explanation'),
        300,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 200,
      );
      await tester.pumpAndSettle();
      await check();
      semantics.dispose();
    });
  }
}
