import 'dart:async';
import 'dart:convert';

import 'package:bloc_test/bloc_test.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:flutter_test/flutter_test.dart';

String _sampleCustomPackJson({
  String packId = 'custom-01',
  String name = 'Horizon Expansion',
  String resourceLabel = 'Aether',
}) => jsonEncode({
  'packId': packId,
  'name': name,
  'version': '2.1.0',
  'resourceLabel': resourceLabel,
  'cards': [
    {
      'id': 'CU01-001',
      'name': 'Captain Sterling',
      'type': 'leader',
      'colors': ['blue', 'yellow'],
      'life': 4,
      'power': 5000,
      'traits': ['Navigator', 'Fleet'],
      'effectText': 'Once per turn: Draw 1 card if you have 3 or fewer cards.',
    },
    {
      'id': 'CU01-002',
      'name': 'Gale Scout',
      'type': 'character',
      'colors': ['blue'],
      'cost': 2,
      'power': 3000,
      'counter': 1000,
      'keywords': ['rush'],
      'traits': ['Navigator'],
      'effectText': 'Swift vanguard unit.',
    },
    {
      'id': 'CU01-003',
      'name': 'Tidal Shield',
      'type': 'event',
      'colors': ['yellow'],
      'cost': 1,
      'effectText': 'Counter: +3000 power to your Leader.',
      'triggerText': 'Draw 1 card.',
    },
  ],
});

void main() {
  test('an imported pack brings its rules, or says what is wrong', () async {
    final cubit = CatalogCubit(const FakeCatalogRepository());
    addTearDown(cubit.close);
    await cubit.load();
    await cubit.importPackJson(
      jsonEncode(lanternPackJson({'starterDecks': null})),
    );
    var ready = cubit.state as CatalogReady;
    expect(ready.importError, contains('needs at least one deck'));
    expect(ready.isStarterPack, isTrue);
    await cubit.importPackJson(jsonEncode(lanternPackJson()));
    ready = cubit.state as CatalogReady;
    expect(ready.importError, isNull);
    expect(ready.catalog.rules.id, 'lanterns');
  });

  final starterCatalog = buildStarterCatalog();

  group('DefaultCatalogRepository', () {
    const repository = DefaultCatalogRepository();

    test('loads the built-in starter pack by default', () async {
      final catalog = await repository.loadInitialCatalog();
      expect(catalog.manifest.packId, starterPackId);
      expect(catalog.manifest.cards.length, 84);
      expect(catalog.manifest.imageBaseUrl, isNull);
    });

    test('parses a valid external JSON pack manifest', () async {
      final catalog = await repository.loadPackFromJson(
        _sampleCustomPackJson(),
      );
      expect(catalog.manifest.packId, 'custom-01');
      expect(catalog.manifest.name, 'Horizon Expansion');
      expect(catalog.manifest.resourceLabel, 'Aether');
      expect(catalog.manifest.cards, hasLength(3));
      expect(catalog['CU01-001']?.colors, {CardColor.blue, CardColor.yellow});
    });

    test('rejects empty, malformed, schema-invalid, and empty-card JSON', () {
      expect(
        () => repository.loadPackFromJson('   '),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => repository.loadPackFromJson('{not valid json'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => repository.loadPackFromJson('[1, 2, 3]'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => repository.loadPackFromJson(
          jsonEncode({
            'packId': 'empty-01',
            'name': 'Empty Pack',
            'version': '1.0.0',
            'cards': const <Object?>[],
          }),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => repository.loadPackFromJson(
          jsonEncode({
            'packId': '',
            'name': 'Broken Pack',
            'version': '1.0.0',
            'cards': [
              {
                'id': 'BR01-001',
                'name': 'Test',
                'type': 'character',
                'colors': ['red'],
                'cost': 1,
              },
            ],
          }),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => repository.loadPackFromJson(
          jsonEncode({
            'packId': 'bad-color',
            'name': 'Bad Color',
            'version': '1.0.0',
            'cards': [
              {
                'id': 'BR01-002',
                'name': 'Test',
                'type': 'character',
                'colors': ['magenta'],
                'cost': 1,
              },
            ],
          }),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('resetToStarterPack returns the starter catalog', () {
      final reset = repository.resetToStarterPack();
      expect(reset.manifest.packId, starterPackId);
      expect(reset.manifest.cards, hasLength(84));
    });
  });

  group('CatalogCubit', () {
    blocTest<CatalogCubit, CatalogState>(
      'loads the initial starter catalog',
      build: () =>
          CatalogCubit(FakeCatalogRepository(initialCatalog: starterCatalog)),
      act: (cubit) => cubit.load(),
      expect: () => [
        const CatalogLoading(),
        isA<CatalogReady>()
            .having((s) => s.catalog.manifest.packId, 'packId', starterPackId)
            .having((s) => s.filteredCards.length, 'filteredCards.length', 84)
            .having((s) => s.hasActiveFilters, 'hasActiveFilters', isFalse)
            .having((s) => s.importError, 'importError', isNull),
      ],
    );

    blocTest<CatalogCubit, CatalogState>(
      'filters by search query (ID, name, trait) and clears',
      build: () =>
          CatalogCubit(FakeCatalogRepository(initialCatalog: starterCatalog)),
      seed: () => CatalogReady(
        catalog: starterCatalog,
        filteredCards: starterCatalog.manifest.cards,
      ),
      act: (cubit) => cubit
        ..setSearchQuery('EX01-001')
        ..setSearchQuery('  ex01-015  ')
        ..clearFilters(),
      expect: () => [
        isA<CatalogReady>().having((s) => s.query, 'query', 'EX01-001').having(
          (s) => s.filteredCards.map((c) => c.id),
          'ids',
          ['EX01-001'],
        ),
        isA<CatalogReady>()
            .having((s) => s.query, 'query', '  ex01-015  ')
            .having((s) => s.filteredCards.map((c) => c.id), 'ids', [
              'EX01-015',
            ]),
        isA<CatalogReady>()
            .having((s) => s.query, 'query', '')
            .having((s) => s.filteredCards.length, 'count', 84),
      ],
    );

    blocTest<CatalogCubit, CatalogState>(
      'combines color, type, and cost filters and clears individually or all',
      build: () =>
          CatalogCubit(FakeCatalogRepository(initialCatalog: starterCatalog)),
      seed: () => CatalogReady(
        catalog: starterCatalog,
        filteredCards: starterCatalog.manifest.cards,
      ),
      act: (cubit) => cubit
        ..setColorFilter(.red)
        ..setTypeFilter(.character)
        ..setCostFilter(2)
        ..setCostFilter(null)
        ..clearFilters(),
      expect: () => [
        isA<CatalogReady>()
            .having((s) => s.selectedColor, 'selectedColor', CardColor.red)
            .having(
              (s) => s.filteredCards.every(
                (c) => c.colors.contains(CardColor.red),
              ),
              'all red',
              isTrue,
            )
            .having((s) => s.filteredCards.length, 'red count', 14),
        isA<CatalogReady>()
            .having((s) => s.selectedType, 'selectedType', CardType.character)
            .having(
              (s) => s.filteredCards.every(
                (c) => c.colors.contains(CardColor.red) && c.type == .character,
              ),
              'all red characters',
              isTrue,
            ),
        isA<CatalogReady>()
            .having((s) => s.selectedCost, 'selectedCost', 2)
            .having(
              (s) => s.filteredCards.every(
                (c) =>
                    c.colors.contains(CardColor.red) &&
                    c.type == .character &&
                    c.cost == 2,
              ),
              'all red cost-2 characters',
              isTrue,
            ),
        isA<CatalogReady>()
            .having((s) => s.selectedCost, 'selectedCost', isNull)
            .having((s) => s.selectedColor, 'selectedColor', CardColor.red)
            .having((s) => s.selectedType, 'selectedType', CardType.character),
        isA<CatalogReady>()
            .having((s) => s.hasActiveFilters, 'hasActiveFilters', isFalse)
            .having((s) => s.filteredCards.length, 'all cards', 84),
      ],
    );

    blocTest<CatalogCubit, CatalogState>(
      'imports a valid custom JSON pack, replaces catalog, and resets',
      build: () =>
          CatalogCubit(FakeCatalogRepository(initialCatalog: starterCatalog)),
      seed: () => CatalogReady(
        catalog: starterCatalog,
        filteredCards: starterCatalog.search(color: .green),
        selectedColor: .green,
      ),
      act: (cubit) async {
        await cubit.importPackJson(_sampleCustomPackJson());
        cubit.resetToStarter();
      },
      expect: () => [
        isA<CatalogReady>()
            .having((s) => s.catalog.manifest.packId, 'packId', 'custom-01')
            .having((s) => s.catalog.manifest.resourceLabel, 'label', 'Aether')
            .having((s) => s.filteredCards.length, 'imported count', 3)
            .having((s) => s.selectedColor, 'cleared color filter', isNull)
            .having((s) => s.importError, 'no error', isNull)
            .having((s) => s.isStarterPack, 'isStarterPack', isFalse),
        isA<CatalogReady>()
            .having((s) => s.catalog.manifest.packId, 'packId', starterPackId)
            .having((s) => s.filteredCards.length, 'starter count', 84)
            .having((s) => s.importError, 'no error', isNull)
            .having((s) => s.isStarterPack, 'isStarterPack', isTrue),
      ],
    );

    blocTest<CatalogCubit, CatalogState>(
      'preserves catalog on invalid JSON import and clears error on dismiss',
      build: () =>
          CatalogCubit(FakeCatalogRepository(initialCatalog: starterCatalog)),
      seed: () => CatalogReady(
        catalog: starterCatalog,
        filteredCards: starterCatalog.manifest.cards,
      ),
      act: (cubit) async {
        await cubit.importPackJson('{"packId": "broken", "cards": []}');
        cubit.clearImportError();
      },
      expect: () => [
        isA<CatalogReady>()
            .having((s) => s.catalog.manifest.packId, 'packId', starterPackId)
            .having((s) => s.filteredCards.length, 'preserved cards', 84)
            .having((s) => s.importError, 'importError', isNotNull),
        isA<CatalogReady>()
            .having((s) => s.catalog.manifest.packId, 'packId', starterPackId)
            .having((s) => s.importError, 'importError cleared', isNull),
      ],
    );

    test('ignores a stale load superseded by resetToStarter', () async {
      final slow = Completer<CardCatalog>();
      final cubit = CatalogCubit(
        FakeCatalogRepository(
          starterCatalog: starterCatalog,
          onLoadInitial: () => slow.future,
        ),
      );
      addTearDown(cubit.close);

      final pendingLoad = cubit.load();
      expect(cubit.state, const CatalogLoading());

      cubit.resetToStarter();
      expect(
        cubit.state,
        isA<CatalogReady>().having(
          (s) => s.catalog.manifest.packId,
          'packId',
          starterPackId,
        ),
      );

      final customCatalog = await const DefaultCatalogRepository()
          .loadPackFromJson(_sampleCustomPackJson());
      slow.complete(customCatalog);
      await pendingLoad;

      expect(
        cubit.state,
        isA<CatalogReady>().having(
          (s) => s.catalog.manifest.packId,
          'still starter pack',
          starterPackId,
        ),
      );
    });

    test('does not emit after cubit is closed during load', () async {
      final slow = Completer<CardCatalog>();
      final cubit = CatalogCubit(
        FakeCatalogRepository(onLoadInitial: () => slow.future),
      );
      final pending = cubit.load();
      await cubit.close();
      slow.complete(starterCatalog);
      await expectLater(pending, completes);
    });

    test('only a pack that the player imported counts as imported', () async {
      final server = buildDefaultCorsairCatalog(
        customPack: CardPackManifest.parse(
          '{"packId": "own", "name": "Own", "version": "1", "cards": [{"id": '
          '"OWN-1", "name": "Card", "type": "event", "colors": ["red"], '
          '"cost": 1}]}',
        ),
      );
      final cubit = CatalogCubit(
        FakeCatalogRepository(initialCatalog: server, starterCatalog: server),
      );
      addTearDown(cubit.close);
      await cubit.load();
      expect((cubit.state as CatalogReady).isImported, isFalse);
      await cubit.importPackJson(
        jsonEncode(buildEx02PackManifest().toJson()..['packId'] = 'other'),
      );
      expect((cubit.state as CatalogReady).isImported, isTrue);
      cubit.resetToStarter();
      expect((cubit.state as CatalogReady).isImported, isFalse);
    });

    test('distinguishes isBuiltInCatalog from isStarterPack', () async {
      final merged = buildDefaultCorsairCatalog();
      final ex02Only = CardCatalog.fromManifest(buildEx02PackManifest());
      final custom = await const DefaultCatalogRepository().loadPackFromJson(
        _sampleCustomPackJson(),
      );
      final mixed = CardCatalog.merge([
        buildStarterPackManifest(),
        custom.manifest,
      ]);
      final spoofed = await const DefaultCatalogRepository().loadPackFromJson(
        _sampleCustomPackJson(packId: starterPackId),
      );

      final starterState = CatalogReady(
        catalog: starterCatalog,
        filteredCards: starterCatalog.manifest.cards,
      );
      final mergedState = CatalogReady(
        catalog: merged,
        filteredCards: merged.manifest.cards,
      );
      final ex02State = CatalogReady(
        catalog: ex02Only,
        filteredCards: ex02Only.manifest.cards,
      );
      final customState = CatalogReady(
        catalog: custom,
        filteredCards: custom.manifest.cards,
      );
      final mixedState = CatalogReady(
        catalog: mixed,
        filteredCards: mixed.manifest.cards,
      );
      final spoofedState = CatalogReady(
        catalog: spoofed,
        filteredCards: spoofed.manifest.cards,
      );

      expect(starterState.isStarterPack, isTrue);
      expect(starterState.isBuiltInCatalog, isTrue);
      expect(mergedState.isStarterPack, isFalse);
      expect(mergedState.isBuiltInCatalog, isTrue);
      expect(ex02State.isStarterPack, isFalse);
      expect(ex02State.isBuiltInCatalog, isTrue);
      expect(customState.isStarterPack, isFalse);
      expect(customState.isBuiltInCatalog, isFalse);
      expect(mixedState.isStarterPack, isFalse);
      expect(mixedState.isBuiltInCatalog, isFalse);
      expect(spoofedState.isStarterPack, isTrue);
      expect(spoofedState.isBuiltInCatalog, isFalse);
      expect(mergedState.availablePackIds, [starterPackId, ex02PackId]);
      expect(mergedState.availableKeywords, contains(CardKeyword.evasive));
      expect(mergedState.availableTraits, contains('Crimson Fleet'));
    });

    test('filters by attribute, and clears it', () async {
      final cubit = CatalogCubit(
        FakeCatalogRepository(initialCatalog: buildDefaultCorsairCatalog()),
      );
      addTearDown(cubit.close);
      await cubit.load();
      CatalogReady ready() => cubit.state as CatalogReady;
      final all = ready().filteredCards;
      expect(ready().availableAttributes, CardAttribute.values);

      cubit.setAttributeFilter(.wisdom);
      expect(ready().hasActiveFilters, isTrue);
      expect(ready().filteredCards, [
        for (final card in all)
          if (card.attributes.contains(CardAttribute.wisdom)) card,
      ]);
      // It stays while another one is added.
      cubit.setTypeFilter(.leader);
      expect(ready().selectedAttribute, CardAttribute.wisdom);

      cubit.clearFilters();
      expect(ready().filteredCards, all);
    });

    blocTest<CatalogCubit, CatalogState>(
      'filters traits case-insensitively and ignores surrounding whitespace',
      build: () => CatalogCubit(
        FakeCatalogRepository(initialCatalog: buildDefaultCorsairCatalog()),
      ),
      act: (cubit) async {
        await cubit.load();
        cubit.setTraitFilter('  crimson fleet  ');
      },
      expect: () => [
        const CatalogLoading(),
        isA<CatalogReady>().having((s) => s.filteredCards.length, 'all', 124),
        isA<CatalogReady>()
            .having((s) => s.filteredCards, 'matching', isNotEmpty)
            .having(
              (s) => s.filteredCards.every(
                (c) => c.traits.any(
                  (t) => t.trim().toLowerCase() == 'crimson fleet',
                ),
              ),
              'all crimson fleet',
              isTrue,
            ),
      ],
    );

    blocTest<CatalogCubit, CatalogState>(
      'filters by pack, keyword, and trait, preserves across errors, and clears',
      build: () => CatalogCubit(
        FakeCatalogRepository(initialCatalog: buildDefaultCorsairCatalog()),
      ),
      act: (cubit) async {
        await cubit.load();
        cubit
          ..setPackFilter(ex02PackId)
          ..setKeywordFilter(.evasive)
          ..setTraitFilter('Wayfarer');
        await cubit.importPackJson('{"packId":"bad","cards":[]}');
        cubit
          ..clearImportError()
          ..setKeywordFilter(null)
          ..setTraitFilter(null)
          ..clearFilters();
      },
      expect: () => [
        const CatalogLoading(),
        isA<CatalogReady>()
            .having((s) => s.isBuiltInCatalog, 'built-in', isTrue)
            .having((s) => s.isStarterPack, 'starter', isFalse)
            .having((s) => s.filteredCards.length, 'merged count', 124),
        isA<CatalogReady>()
            .having((s) => s.selectedPackId, 'packId', ex02PackId)
            .having((s) => s.filteredCards.length, 'ex02 count', 40)
            .having(
              (s) => s.filteredCards.every(
                (c) => s.catalog.packIdFor(c.id) == ex02PackId,
              ),
              'all ex02',
              isTrue,
            ),
        isA<CatalogReady>()
            .having((s) => s.selectedKeyword, 'keyword', CardKeyword.evasive)
            .having((s) => s.filteredCards, 'filteredCards', isNotEmpty)
            .having(
              (s) => s.filteredCards.every(
                (c) => c.keywords.contains(CardKeyword.evasive),
              ),
              'all evasive',
              isTrue,
            ),
        isA<CatalogReady>()
            .having((s) => s.selectedTrait, 'trait', 'Wayfarer')
            .having(
              (s) => s.filteredCards.every(
                (c) =>
                    s.catalog.packIdFor(c.id) == ex02PackId &&
                    c.keywords.contains(CardKeyword.evasive) &&
                    c.traits.contains('Wayfarer'),
              ),
              'all matching facets',
              isTrue,
            ),
        isA<CatalogReady>()
            .having((s) => s.selectedPackId, 'preserved pack', ex02PackId)
            .having(
              (s) => s.selectedKeyword,
              'preserved keyword',
              CardKeyword.evasive,
            )
            .having((s) => s.selectedTrait, 'preserved trait', 'Wayfarer')
            .having((s) => s.importError, 'importError', isNotNull),
        isA<CatalogReady>()
            .having((s) => s.selectedPackId, 'still pack', ex02PackId)
            .having(
              (s) => s.selectedKeyword,
              'still keyword',
              CardKeyword.evasive,
            )
            .having((s) => s.selectedTrait, 'still trait', 'Wayfarer')
            .having((s) => s.importError, 'cleared error', isNull),
        isA<CatalogReady>()
            .having((s) => s.selectedKeyword, 'keyword cleared', isNull)
            .having((s) => s.selectedTrait, 'trait still set', 'Wayfarer'),
        isA<CatalogReady>()
            .having((s) => s.selectedTrait, 'trait cleared', isNull)
            .having((s) => s.filteredCards.length, 'ex02 count', 40),
        isA<CatalogReady>()
            .having((s) => s.hasActiveFilters, 'no active filters', isFalse)
            .having((s) => s.filteredCards.length, 'all merged cards', 124),
      ],
    );

    test('CatalogReady equality accounts for pack, keyword, and trait', () {
      final merged = buildDefaultCorsairCatalog();
      final base = CatalogReady(
        catalog: merged,
        filteredCards: merged.manifest.cards,
      );
      final withPack = CatalogReady(
        catalog: merged,
        filteredCards: merged.manifest.cards,
        selectedPackId: ex02PackId,
      );
      final withKeyword = CatalogReady(
        catalog: merged,
        filteredCards: merged.manifest.cards,
        selectedKeyword: .evasive,
      );
      final withTrait = CatalogReady(
        catalog: merged,
        filteredCards: merged.manifest.cards,
        selectedTrait: 'Crimson Fleet',
      );
      expect(base, isNot(equals(withPack)));
      expect(base, isNot(equals(withKeyword)));
      expect(base, isNot(equals(withTrait)));
      expect(withPack.hashCode, isNot(equals(base.hashCode)));
    });
  });
}
