import 'dart:async';

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// With the real letters, because those of tests are far too wide to say what
/// fits.
Future<void> loadRealmFonts() async {
  final loader = FontLoader(RealmTexts.sans);
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    loader.addFont(
      rootBundle.load('packages/realm_ui/fonts/RealmSans-$weight.ttf'),
    );
  }
  await loader.load();
}

void main() {
  group('CatalogScreen with the real letters', () {
    setUpAll(loadRealmFonts);

    Finder key(String name) => find.byKey(ValueKey('corsair_catalog_$name'));

    Future<void> pumpPhone(
      WidgetTester tester, {
      Size size = const Size(390, 844),
    }) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final merged = buildDefaultCorsairCatalog();
      final cubit = CatalogCubit(
        FakeCatalogRepository(initialCatalog: merged, starterCatalog: merged),
      );
      addTearDown(cubit.close);
      unawaited(cubit.load());
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example', primaryColorArgb: 0xFF1565C0),
          home: RealmPage(
            child: BlocProvider.value(
              value: cubit,
              child: CatalogScreen(
                headerAction: RealmButton.soft(
                  key: const ValueKey('corsair_catalog_action'),
                  onPressed: () {},
                  icon: const Icon(RealmIcons.listChecks),
                  child: const Text('My Lists'),
                ),
                cardActions: (card) => Text('Actions for ${card.id}'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the search and a full row of cards at once', (
      tester,
    ) async {
      await pumpPhone(tester);
      expect(key('search_field').hitTestable(), findsOneWidget);
      expect(key('color_red'), findsNothing);
      // 126 pixels go to the bars of the app.
      for (final id in ['EX01-001', 'EX01-002']) {
        expect(tester.getRect(key('card_$id')).bottom, lessThan(844 - 126));
      }
    });

    testWidgets('shows what the app adds to the details of a card', (
      tester,
    ) async {
      await pumpPhone(tester);
      await tester.tap(key('card_EX01-001'));
      await tester.pumpAndSettle();
      expect(find.text('Actions for EX01-001'), findsOneWidget);
    });

    testWidgets('counts active filters and removes them one by one', (
      tester,
    ) async {
      await pumpPhone(tester);
      expect(find.text('Filters'), findsOneWidget);
      await tester.tap(key('filters_button'));
      await tester.pumpAndSettle();
      await tester.tap(key('color_blue'));
      await tester.tap(key('type_event'));
      await tester.pumpAndSettle();
      final merged = buildDefaultCorsairCatalog().manifest.cards;
      final blue = merged.where((card) => card.colors.contains(CardColor.blue));
      final events = blue.where((card) => card.type == .event).length;
      expect(find.text('Show cards ($events)'), findsOneWidget);
      await tester.tap(key('filters_done'));
      await tester.pumpAndSettle();

      expect(find.text('Filters (2)'), findsOneWidget);
      expect(find.textContaining('$events of 124 cards'), findsOneWidget);
      await tester.tap(key('active_type'));
      await tester.pumpAndSettle();
      expect(find.text('Filters (1)'), findsOneWidget);
      expect(key('active_type'), findsNothing);
      expect(
        find.textContaining('${blue.length} of 124 cards'),
        findsOneWidget,
      );
      await tester.tap(key('clear_filters'));
      await tester.pumpAndSettle();
      expect(find.text('Filters'), findsOneWidget);
      expect(find.text('124 cards'), findsOneWidget);
    });

    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      Size(667, 375),
      Size(1280, 800),
    ]) {
      testWidgets('fits doubled text at $size, to the last card', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpPhone(tester, size: size);
        expect(key('action').hitTestable(), findsOneWidget);
        expect(tester.getSize(key('pack_name')).width, greaterThan(100));
        for (var i = 0; i < 40; i++) {
          await tester.drag(key('scroll'), const Offset(0, -2000));
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
        await tester.drag(key('scroll'), const Offset(0, 90000));
        await tester.pumpAndSettle();
        if (size.width < 900) {
          await tester.tap(key('filters_button'));
          await tester.pumpAndSettle();
          expect(key('filters_done').hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('keeps the search and the filters in sight on a computer', (
      tester,
    ) async {
      const window = Size(1920, 1080);
      tester.view
        ..physicalSize = window
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpPhone(tester, size: window);
      final cards = tester.getRect(key('card_EX01-001'));
      expect(cards.width / cards.height, closeTo(cardAspectRatio, 0.001));
      expect(tester.getRect(key('filter_trait')).bottom, lessThan(cards.top));
      expect(
        tester.getRect(key('filter_trait')).center.dy,
        closeTo(tester.getRect(key('search_field')).center.dy, 1),
      );
      await tester.drag(key('scroll'), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(key('card_EX01-001'), findsNothing);
      expect(key('search_field').hitTestable(), findsOneWidget);

      // The chip of a filter says what is chosen, and its menu takes it away.
      await tester.tap(key('filter_cost'));
      await tester.pumpAndSettle();
      await tester.tap(key('cost_2'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: key('filter_cost'), matching: find.text('Cost 2')),
        findsOneWidget,
      );
      expect(find.text('124 cards'), findsNothing);
      await tester.tap(key('filter_cost'));
      await tester.pumpAndSettle();
      await tester.tap(key('any_cost'));
      await tester.pumpAndSettle();
      expect(find.text('124 cards'), findsOneWidget);
      expect(key('clear_filters'), findsNothing);
    });

    testWidgets('chooses a trait in the sheet of a phone', (tester) async {
      await pumpPhone(tester);
      await tester.tap(key('filters_button'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('filter_trait'));
      await tester.pumpAndSettle();
      await tester.tap(key('filter_trait'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('trait_crimson_fleet'));
      await tester.tap(key('trait_crimson_fleet'));
      await tester.pumpAndSettle();
      await tester.tap(key('filters_done'));
      await tester.pumpAndSettle();
      expect(key('active_trait'), findsOneWidget);
      expect(find.text('Filters (1)'), findsOneWidget);
    });

    testWidgets('no card is too long for its place in the grid', (
      tester,
    ) async {
      for (final size in const [Size(320, 568), Size(1280, 800)]) {
        await pumpPhone(tester, size: size);
        for (var i = 0; i < 60; i++) {
          await tester.drag(key('scroll'), const Offset(0, -500));
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
      }
    });
  });
}
