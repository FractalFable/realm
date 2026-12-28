import 'dart:async';
import 'dart:convert';

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

CardCatalog _smallCatalog() => CardCatalog.fromManifest(
  CardPackManifest(
    packId: 'test-pack',
    name: 'Test Horizons Pack',
    version: '1.0.0',
    resourceLabel: 'Spark',
    cards: [
      CardDefinition(
        id: 'TP01-001',
        name: 'Aurelia Vanguard',
        type: .leader,
        colors: const {.red, .blue},
        life: 4,
        power: 5000,
        attributes: const {.slash, .wisdom},
        traits: const ['Vanguard', 'Skyship'],
        effectText: 'Once per turn: Give 1 Character +1000 power.',
      ),
      CardDefinition(
        id: 'TP01-002',
        name: 'Ironclad Sentinel',
        type: .character,
        colors: const {.green},
        cost: 3,
        power: 4000,
        counter: 1000,
        attributes: const {.strike},
        traits: const ['Warden'],
        keywords: const {.blocker, .rush},
        effectText: 'Intercepts incoming attacks.',
        triggerText: 'Play this card rested.',
      ),
      CardDefinition(
        id: 'TP01-003',
        name: 'Arcane Surge',
        type: .event,
        colors: const {.yellow},
        cost: 2,
        traits: const ['Tempest'],
        effectText: 'Look at the top 3 cards of your deck.',
      ),
    ],
  ),
);

String _customImportJson() => jsonEncode({
  'packId': 'imported-01',
  'name': 'Custom Corsair Pack',
  'version': '3.0.0',
  'resourceLabel': 'Aether',
  'cards': [
    {
      'id': 'IM01-001',
      'name': 'Captain Zephyr',
      'type': 'leader',
      'colors': ['purple'],
      'life': 5,
      'power': 5000,
      'traits': ['Corsair'],
      'effectText': 'Manual custom rule text.',
    },
    {
      'id': 'IM01-002',
      'name': 'Storm Runner',
      'type': 'character',
      'colors': ['purple'],
      'cost': 2,
      'power': 3000,
      'counter': 2000,
      'keywords': ['rush', 'doubleAttack', 'banish'],
      'traits': ['Corsair'],
    },
  ],
});

void main() {
  Future<CatalogCubit> pumpCatalogScreen(
    WidgetTester tester, {
    CatalogRepository? repository,
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
    bool autoLoad = true,
  }) async {
    final cubit = CatalogCubit(repository ?? const FakeCatalogRepository());
    addTearDown(cubit.close);
    if (autoLoad) {
      unawaited(cubit.load());
    }
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Corsair', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(value: cubit, child: const CatalogScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  /// Opens the filter called [name], and picks [choice] there.
  Future<void> pick(WidgetTester tester, String name, String choice) async {
    await tester.tap(find.byKey(ValueKey('corsair_catalog_filter_$name')));
    await tester.pumpAndSettle();
    final option = find.byKey(ValueKey('corsair_catalog_$choice'));
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
  }

  Future<void> openPackMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('corsair_catalog_pack_menu')));
    await tester.pumpAndSettle();
  }

  testWidgets('uses the words of the game', (tester) async {
    final catalog = buildDefaultCorsairCatalog(customPack: lanternPack());
    await pumpCatalogScreen(
      tester,
      repository: FakeCatalogRepository(
        initialCatalog: catalog,
        starterCatalog: catalog,
      ),
    );
    expect(find.textContaining('KEEPER • Leader'), findsOneWidget);
    expect(find.textContaining('MOTH • Ally'), findsOneWidget);
    expect(find.text('Wick 9'), findsNWidgets(2));
    expect(find.textContaining('Character'), findsNothing);
  });

  bool canReset(WidgetTester tester) =>
      tester
          .widget<RealmPressable>(
            find.byKey(const ValueKey('corsair_catalog_reset_button')),
          )
          .onPressed !=
      null;

  Future<void> closeMenu(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  group('CorsairCardFrame', () {
    testWidgets('renders badges, keywords, energy, rested, and triggers tap', (
      tester,
    ) async {
      final catalog = _smallCatalog();
      final leader = catalog.require('TP01-001');
      final sentinel = catalog.require('TP01-002');
      var tapped = false;

      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Corsair',
            primaryColorArgb: 0xFF1565C0,
          ),
          home: RealmPage(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                spacing: 12,
                children: [
                  SizedBox(
                    width: 260,
                    child: CorsairCardFrame(
                      key: const ValueKey('leader_frame'),
                      card: leader,
                      catalog: catalog,
                      attachedEnergy: 2,
                      effectivePower: 7000,
                      selected: true,
                      onTap: () => tapped = true,
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: CorsairCardFrame(
                      key: const ValueKey('compact_frame'),
                      card: sentinel,
                      catalog: catalog,
                      rested: true,
                      compact: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Aurelia Vanguard'), findsOneWidget);
      expect(find.text('Life 4'), findsOneWidget);
      expect(find.text('7000'), findsOneWidget);
      expect(find.text('+2 Spark'), findsOneWidget);
      expect(find.text('Ironclad Sentinel'), findsOneWidget);
      expect(find.text('Cost 3'), findsOneWidget);
      expect(find.text('+1000'), findsOneWidget);
      expect(find.text('Rested'), findsOneWidget);
      expect(find.text('Blocker'), findsOneWidget);
      expect(find.text('Rush'), findsOneWidget);
      expect(find.byType(Image), findsNothing);

      await tester.tap(find.byKey(const ValueKey('leader_frame')));
      expect(tapped, isTrue);
    });
  });

  group('CatalogScreen interactions', () {
    testWidgets('shows loading indicator before load completes', (
      tester,
    ) async {
      final completer = Completer<CardCatalog>();
      final cubit = CatalogCubit(
        FakeCatalogRepository(onLoadInitial: () => completer.future),
      );
      addTearDown(cubit.close);
      unawaited(cubit.load());

      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Corsair',
            primaryColorArgb: 0xFF1565C0,
          ),
          home: RealmPage(
            child: BlocProvider.value(
              value: cubit,
              child: const CatalogScreen(),
            ),
          ),
        ),
      );

      expect(find.byType(RealmSpinner), findsOneWidget);

      completer.complete(_smallCatalog());
      await tester.pumpAndSettle();
      expect(find.text('Test Horizons Pack'), findsOneWidget);
    });

    testWidgets(
      'filters by search, color, type, cost, and opens detail sheet',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await pumpCatalogScreen(
          tester,
          repository: FakeCatalogRepository(initialCatalog: _smallCatalog()),
        );

        expect(find.text('Test Horizons Pack'), findsOneWidget);
        expect(find.text('Aurelia Vanguard'), findsOneWidget);
        expect(find.text('Ironclad Sentinel'), findsOneWidget);
        expect(find.text('Arcane Surge'), findsOneWidget);

        // Filter by Green color.
        await tester.tap(
          find.byKey(const ValueKey('corsair_catalog_color_green')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ironclad Sentinel'), findsOneWidget);
        expect(find.text('Aurelia Vanguard'), findsNothing);

        // Clear filters via clear button.
        await tester.tap(
          find.byKey(const ValueKey('corsair_catalog_clear_filters')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Aurelia Vanguard'), findsOneWidget);

        // Filter by Event type and cost 2.
        await tester.tap(
          find.byKey(const ValueKey('corsair_catalog_type_event')),
        );
        await tester.pumpAndSettle();
        await pick(tester, 'cost', 'cost_2');
        expect(find.text('Arcane Surge'), findsOneWidget);
        expect(find.text('Ironclad Sentinel'), findsNothing);

        // Clear filters again.
        await tester.tap(
          find.byKey(const ValueKey('corsair_catalog_clear_filters')),
        );
        await tester.pumpAndSettle();

        // Search for a non-existent card -> empty state -> recover.
        await tester.enterText(
          find.byKey(const ValueKey('corsair_catalog_search_field')),
          'nonexistent-card',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_catalog_empty_message')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('corsair_catalog_empty_clear_filters')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Arcane Surge'), findsOneWidget);

        // Tap unscripted card (Arcane Surge has effectText, no abilities/keywords)
        // to open CardDetailSheet and verify unscripted banner.
        await tester.tap(
          find.byKey(const ValueKey('corsair_catalog_card_TP01-003')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_card_unscripted_banner')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(CardDetailSheet),
            matching: find.text('Look at the top 3 cards of your deck.'),
          ),
          findsOneWidget,
        );

        // Close sheet.
        await tester.tap(
          find.byKey(const ValueKey('corsair_card_detail_close')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_card_unscripted_banner')),
          findsNothing,
        );
      },
    );

    testWidgets('imports valid & invalid JSON pack and resets to built-in', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await pumpCatalogScreen(tester);
      expect(find.text('Corsair Horizons Starter Set'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_catalog_custom_pack_banner')),
        findsNothing,
      );
      await openPackMenu(tester);
      expect(canReset(tester), isFalse);
      await closeMenu(tester);

      // Open import dialog and submit invalid JSON.
      await openPackMenu(tester);
      await tester.tap(
        find.byKey(const ValueKey('corsair_catalog_import_button')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('corsair_catalog_import_input')),
        '{broken',
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_catalog_import_confirm')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('corsair_catalog_import_error')),
        findsOneWidget,
      );
      // Dismiss error banner.
      await tester.tap(
        find.byKey(const ValueKey('corsair_catalog_dismiss_error')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_catalog_import_error')),
        findsNothing,
      );

      // Import a valid custom JSON pack.
      await openPackMenu(tester);
      await tester.tap(
        find.byKey(const ValueKey('corsair_catalog_import_button')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('corsair_catalog_import_input')),
        _customImportJson(),
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_catalog_import_confirm')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Custom Corsair Pack'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_catalog_custom_pack_banner')),
        findsOneWidget,
      );
      expect(find.text('Captain Zephyr'), findsOneWidget);
      expect(find.text('Storm Runner'), findsOneWidget);
      final stormRunnerCard = find.byKey(
        const ValueKey('corsair_catalog_card_IM01-002'),
      );
      expect(
        find.descendant(
          of: stormRunnerCard,
          matching: find.text('Double Attack'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stormRunnerCard, matching: find.text('Banish')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_catalog_filter_keyword')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_catalog_keyword_doubleAttack')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('corsair_catalog_keyword_banish')),
        findsOneWidget,
      );

      await closeMenu(tester);

      // Reset to built-in starter pack.
      await openPackMenu(tester);
      await tester.tap(
        find.byKey(const ValueKey('corsair_catalog_reset_button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Corsair Horizons Starter Set'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_catalog_custom_pack_banner')),
        findsNothing,
      );
    });

    testWidgets('filters merged default catalog by pack, keyword, and trait', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final merged = buildDefaultCorsairCatalog();
      await pumpCatalogScreen(
        tester,
        repository: FakeCatalogRepository(
          initialCatalog: merged,
          starterCatalog: merged,
        ),
      );

      // Built-in merged catalog has reset disabled and no custom banner.
      expect(
        find.byKey(const ValueKey('corsair_catalog_custom_pack_banner')),
        findsNothing,
      );
      await openPackMenu(tester);
      expect(canReset(tester), isFalse);
      await closeMenu(tester);

      // Filter by EX02 pack.
      await pick(tester, 'pack', 'pack_$ex02PackId');
      expect(find.textContaining('40 of 124 cards'), findsOneWidget);

      // Filter by Evasive keyword.
      await pick(tester, 'keyword', 'keyword_evasive');
      final evasiveEx02Count = merged.manifest.cards
          .where(
            (c) =>
                merged.packIdFor(c.id) == ex02PackId &&
                c.keywords.contains(CardKeyword.evasive),
          )
          .length;
      expect(
        find.textContaining('$evasiveEx02Count of 124 cards'),
        findsOneWidget,
      );

      // No card of EX02 has this trait.
      await pick(tester, 'trait', 'trait_crimson_fleet');
      expect(
        find.byKey(const ValueKey('corsair_catalog_empty_message')),
        findsOneWidget,
      );

      // Clear filters recovers all 124 cards.
      await tester.tap(
        find.byKey(const ValueKey('corsair_catalog_clear_filters')),
      );
      await tester.pumpAndSettle();
      expect(find.text('124 cards'), findsOneWidget);
    });

    testWidgets(
      'disambiguates colliding trait chip keys and enables reset on spoofed ID',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final spoofed = CardCatalog.fromManifest(
          CardPackManifest(
            packId: starterPackId,
            name: 'Spoofed Starter Pack',
            version: '1.0.0',
            cards: [
              CardDefinition(
                id: 'SP01-001',
                name: 'Tide Rover',
                type: .character,
                colors: const {.blue},
                cost: 2,
                power: 3000,
                traits: const [
                  'Sea Dog',
                  'Sea-Dog',
                  'Sea Dog 2',
                  '!!!',
                  'Trait 1',
                  'Any',
                  'Filter',
                ],
              ),
            ],
          ),
        );
        await pumpCatalogScreen(
          tester,
          repository: FakeCatalogRepository(
            initialCatalog: spoofed,
            starterCatalog: buildStarterCatalog(),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('corsair_catalog_custom_pack_banner')),
          findsOneWidget,
        );
        await openPackMenu(tester);
        expect(canReset(tester), isTrue);
        await closeMenu(tester);
        await tester.tap(
          find.byKey(const ValueKey('corsair_catalog_filter_trait')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('corsair_catalog_trait_sea_dog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_catalog_trait_sea_dog_2')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_catalog_trait_trait_1')),
          findsOneWidget,
        );
        for (final id in [
          'any_trait',
          'filter_trait',
          'trait_any',
          'trait_filter',
          'trait_sea_dog_3',
          'trait_trait_1_2',
        ]) {
          expect(find.byKey(ValueKey('corsair_catalog_$id')), findsOneWidget);
        }
        await closeMenu(tester);

        await openPackMenu(tester);
        await tester.tap(
          find.byKey(const ValueKey('corsair_catalog_reset_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Corsair Horizons Starter Set'), findsOneWidget);
      },
    );
  });

  group('Theme, branding seed, responsive width & accessibility matrix', () {
    for (final (label, brightness, seed, size) in [
      (
        'light_blue_compact',
        Brightness.light,
        0xFF1565C0,
        const Size(390, 844),
      ),
      (
        'dark_plum_expanded',
        Brightness.dark,
        0xFF6B2D5C,
        const Size(1280, 800),
      ),
      (
        'light_forest_expanded',
        Brightness.light,
        0xFF1B5E20,
        const Size(1280, 800),
      ),
      ('dark_amber_compact', Brightness.dark, 0xFFE65100, const Size(390, 844)),
    ]) {
      testWidgets('CatalogScreen meets guidelines ($label)', (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await pumpCatalogScreen(tester, brightness: brightness, seed: seed);

        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        semantics.dispose();
      });
    }

    for (final (label, brightness, seed) in [
      ('light_teal_merged', Brightness.light, 0xFF00695C),
      ('dark_indigo_merged', Brightness.dark, 0xFF3949AB),
    ]) {
      testWidgets('Multi-pack CatalogScreen meets guidelines ($label)', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await tester.binding.setSurfaceSize(const Size(1280, 860));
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
            branding: VenueBranding(
              name: 'Example Venue',
              primaryColorArgb: seed,
            ),
            brightness: brightness,
            home: RealmPage(
              child: BlocProvider.value(
                value: cubit,
                child: const CatalogScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        semantics.dispose();
      });
    }
  });
}
