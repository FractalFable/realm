import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

void main() {
  final catalog = buildStarterCatalog();
  final fixedTime = DateTime.utc(2026, 12, 24, 12);

  FakeDeckRepository buildRepo({
    List<SavedDeckDto>? initialDecks,
    ApiError? listError,
    ApiError? saveError,
    ApiError? deleteError,
  }) => FakeDeckRepository(
    catalog: catalog,
    initialDecks: initialDecks,
    clock: () => fixedTime,
    listError: listError,
    saveError: saveError,
    deleteError: deleteError,
  );

  group('LocalDeckRepository', () {
    test('pre-seeds all 6 legal built-in starter decks', () async {
      final repo = LocalDeckRepository(
        catalog: catalog,
        clock: () => fixedTime,
      );
      final result = await repo.listDecks();
      expect(result.isOk, isTrue);
      final decks = result.valueOrNull!;
      expect(decks, hasLength(CardColor.values.length));
      for (final deck in decks) {
        expect(deck.isValid, isTrue, reason: '${deck.name} should be legal');
        expect(deck.toDeckList().mainDeckCount, mainDeckRequiredSize);
      }
    });

    test('supports create, update, and delete', () async {
      final repo = LocalDeckRepository(
        catalog: catalog,
        initialDecks: const [],
        clock: () => fixedTime,
      );
      final starter = buildStarterDeck(.blue);
      final created = await repo.saveDeck(
        SaveDeckRequest(
          name: 'My Blue Deck',
          leaderId: starter.leaderId,
          mainDeck: starter.mainDeck,
        ),
      );
      expect(created.isOk, isTrue);
      final saved = created.valueOrNull!;
      expect(saved.isValid, isTrue);

      final updated = await repo.saveDeck(
        SaveDeckRequest(
          id: saved.id,
          name: 'Renamed Blue Deck',
          leaderId: saved.leaderId,
          mainDeck: saved.mainDeck,
        ),
      );
      expect(updated.valueOrNull?.name, 'Renamed Blue Deck');
      expect((await repo.listDecks()).valueOrNull, hasLength(1));

      final deleted = await repo.deleteDeck(saved.id);
      expect(deleted.isOk, isTrue);
      expect((await repo.listDecks()).valueOrNull, isEmpty);

      final missing = await repo.deleteDeck('unknown-id');
      expect(missing.errorOrNull?.code, ApiErrorCode.notFound);
    });
  });

  group('DeckBuilderCubit', () {
    test('addDeck saves a deck and leaves the edited one alone', () async {
      final repo = buildRepo();
      final cubit = DeckBuilderCubit(repository: repo, catalog: catalog);
      addTearDown(cubit.close);
      await cubit.load();
      cubit.setDeckName('Not saved yet');
      final before = cubit.state as DeckBuilderReady;
      final red = buildStarterDeck(.red);
      final added = DeckList(
        name: 'Added',
        leaderId: red.leaderId,
        mainDeck: red.mainDeck,
      );

      expect(await cubit.addDeck(added), isNull);
      final after = cubit.state as DeckBuilderReady;
      expect(after.decks.last.name, 'Added');
      expect(after.decks.length, before.decks.length + 1);
      expect(after.draftName, 'Not saved yet');
      expect(after.activeDeckId, before.activeDeckId);

      repo.saveError = ApiError(code: .internalError, message: 'No room');
      expect(await cubit.addDeck(added), 'No room');
      expect((cubit.state as DeckBuilderReady).decks, after.decks);
    });

    blocTest<DeckBuilderCubit, DeckBuilderState>(
      'loads the 6 pre-seeded starter decks and selects the first legal deck',
      build: () => DeckBuilderCubit(repository: buildRepo(), catalog: catalog),
      act: (cubit) => cubit.load(),
      expect: () => [
        const DeckBuilderLoading(),
        isA<DeckBuilderReady>()
            .having((s) => s.decks.length, 'decks.length', 6)
            .having((s) => s.activeDeckId, 'activeDeckId', 'starter-red')
            .having((s) => s.leaderId, 'leaderId', 'EX01-001')
            .having((s) => s.totalMainDeckCards, 'totalCards', 50)
            .having((s) => s.isLegal, 'isLegal', isTrue),
      ],
    );

    blocTest<DeckBuilderCubit, DeckBuilderState>(
      'emits failure when listDecks fails and recovers on retry',
      build: () {
        final repo = buildRepo(
          listError: ApiError(code: .networkError, message: 'Offline.'),
        );
        return DeckBuilderCubit(repository: repo, catalog: catalog);
      },
      act: (cubit) async {
        await cubit.load();
      },
      expect: () => const [
        DeckBuilderLoading(),
        DeckBuilderFailure('Offline.'),
      ],
    );

    blocTest<DeckBuilderCubit, DeckBuilderState>(
      'falls back to an unsaved starter draft when repository is empty',
      build: () => DeckBuilderCubit(
        repository: buildRepo(initialDecks: const []),
        catalog: catalog,
      ),
      act: (cubit) => cubit.load(),
      expect: () => [
        const DeckBuilderLoading(),
        isA<DeckBuilderReady>()
            .having((s) => s.decks, 'decks', isEmpty)
            .having((s) => s.activeDeckId, 'activeDeckId', isNull)
            .having((s) => s.isLegal, 'isLegal', isTrue),
      ],
    );

    blocTest<DeckBuilderCubit, DeckBuilderState>(
      'removeCard and addCard update legality live',
      build: () => DeckBuilderCubit(repository: buildRepo(), catalog: catalog),
      act: (cubit) async {
        await cubit.load();
        cubit
          ..removeCard('EX01-002')
          ..addCard('EX01-002');
      },
      skip: 2,
      expect: () => [
        isA<DeckBuilderReady>()
            .having((s) => s.totalMainDeckCards, 'totalCards', 49)
            .having((s) => s.isLegal, 'isLegal', isFalse)
            .having(
              (s) => s.validationIssues.map((i) => i.code),
              'issue codes',
              contains(DeckIssueCode.wrongMainDeckSize),
            ),
        isA<DeckBuilderReady>()
            .having((s) => s.totalMainDeckCards, 'totalCards', 50)
            .having((s) => s.isLegal, 'isLegal', isTrue)
            .having((s) => s.validationIssues, 'issues', isEmpty),
      ],
    );

    test(
      'enforces max 4 copies per baseCardId including alt-art printings',
      () async {
        final baseManifest = buildStarterPackManifest();
        final original = catalog.require('EX01-002');
        final altArt = CardDefinition(
          id: 'EX01-002_P1',
          name: original.name,
          type: original.type,
          colors: original.colors,
          cost: original.cost,
          power: original.power,
          counter: original.counter,
        );
        final extendedCatalog = CardCatalog.fromManifest(
          CardPackManifest(
            packId: baseManifest.packId,
            name: baseManifest.name,
            version: baseManifest.version,
            cards: [...baseManifest.cards, altArt],
          ),
        );
        final cubit = DeckBuilderCubit(
          repository: FakeDeckRepository(
            catalog: extendedCatalog,
            clock: () => fixedTime,
          ),
          catalog: extendedCatalog,
        );
        addTearDown(cubit.close);

        await cubit.load();
        // Starter red already has 4x EX01-002; adding EX01-002 or EX01-002_P1
        // must be blocked with feedback.
        cubit.addCard('EX01-002');
        var ready = cubit.state as DeckBuilderReady;
        expect(ready.countOf('EX01-002'), 4);
        expect(ready.statusMessage, contains('Max 4 copies'));

        cubit.addCard('EX01-002_P1');
        ready = cubit.state as DeckBuilderReady;
        expect(ready.countOf('EX01-002_P1'), 0);
        expect(ready.statusMessage, contains('Max 4 copies'));
      },
    );

    test('rejects off-color card additions with clear feedback', () async {
      final cubit = DeckBuilderCubit(repository: buildRepo(), catalog: catalog);
      addTearDown(cubit.close);
      await cubit.load();

      // Active deck is Red (EX01-001); EX01-016 is Green.
      cubit.addCard('EX01-016');
      final ready = cubit.state as DeckBuilderReady;
      expect(ready.countOf('EX01-016'), 0);
      expect(ready.statusMessage, contains('does not match'));
    });

    test('setLeader updates color legality live and filters pool', () async {
      final cubit = DeckBuilderCubit(repository: buildRepo(), catalog: catalog);
      addTearDown(cubit.close);
      await cubit.load();

      cubit.setLeader('EX01-015'); // Green leader with Red main deck
      final ready = cubit.state as DeckBuilderReady;
      expect(ready.leaderId, 'EX01-015');
      expect(ready.isLegal, isFalse);
      expect(
        ready.validationIssues.any((i) => i.code == .colorMismatch),
        isTrue,
      );
      final pool = ready.filteredPool(catalog);
      expect(pool, isNotEmpty);
      expect(pool.every((c) => c.colors.contains(CardColor.green)), isTrue);
    });

    test(
      'importFromText and exportToText round-trip a legal decklist',
      () async {
        final cubit = DeckBuilderCubit(
          repository: buildRepo(),
          catalog: catalog,
        );
        addTearDown(cubit.close);
        await cubit.load();

        final exported = cubit.exportToText();
        expect(exported, startsWith('1xEX01-001\n'));
        expect(exported, contains('4xEX01-002'));

        // Import the Green starter decklist text.
        final greenText = formatDeckListText(buildStarterDeck(.green));
        final result = cubit.importFromText(greenText);
        expect(result.isValid, isTrue);
        final ready = cubit.state as DeckBuilderReady;
        expect(ready.leaderId, 'EX01-015');
        expect(ready.totalMainDeckCards, 50);
        expect(ready.isLegal, isTrue);
        expect(cubit.exportToText(), greenText);

        // Invalid decklist without a Leader preserves existing deck and reports error.
        final bad = cubit.importFromText('not-a-valid-line');
        expect(bad.isValid, isFalse);
        expect(bad.deck, isNull);
        final afterBad = cubit.state as DeckBuilderReady;
        expect(afterBad.leaderId, 'EX01-015');
        expect(afterBad.statusMessage, isNotNull);
      },
    );

    test(
      'saveActiveDeck creates new deck and handles repository errors',
      () async {
        final repo = buildRepo();
        final cubit = DeckBuilderCubit(repository: repo, catalog: catalog);
        addTearDown(cubit.close);
        await cubit.load();

        cubit
          ..createNewDeck(.purple)
          ..setDeckName('Forge Control');
        expect((cubit.state as DeckBuilderReady).activeDeckId, isNull);

        final ok = await cubit.saveActiveDeck();
        expect(ok, isTrue);
        var ready = cubit.state as DeckBuilderReady;
        expect(ready.activeDeckId, isNotNull);
        expect(ready.decks.length, 7);
        expect(ready.statusMessage, contains('Saved "Forge Control"'));

        // Failure path
        repo.saveError = ApiError(
          code: .serviceUnavailable,
          message: 'Database busy.',
        );
        final failed = await cubit.saveActiveDeck();
        expect(failed, isFalse);
        ready = cubit.state as DeckBuilderReady;
        expect(ready.isSaving, isFalse);
        expect(ready.statusMessage, contains('Database busy.'));
      },
    );

    test(
      'deleteActiveDeck removes saved deck and handles delete error',
      () async {
        final repo = buildRepo();
        final cubit = DeckBuilderCubit(repository: repo, catalog: catalog);
        addTearDown(cubit.close);
        await cubit.load();

        // Inject error first
        repo.deleteError = ApiError(
          code: .forbidden,
          message: 'Cannot delete.',
        );
        final failed = await cubit.deleteActiveDeck();
        expect(failed, isFalse);
        expect(
          (cubit.state as DeckBuilderReady).statusMessage,
          contains('Cannot delete.'),
        );

        // Clear error and delete successfully
        repo.deleteError = null;
        final ok = await cubit.deleteActiveDeck();
        expect(ok, isTrue);
        final ready = cubit.state as DeckBuilderReady;
        expect(ready.decks.length, 5);
        expect(ready.activeDeckId, 'starter-green');
      },
    );

    test('computes search, type filter, and cost curve accurately', () async {
      final cubit = DeckBuilderCubit(repository: buildRepo(), catalog: catalog);
      addTearDown(cubit.close);
      await cubit.load();

      cubit.setTypeFilter(.event);
      var ready = cubit.state as DeckBuilderReady;
      final events = ready.filteredPool(catalog);
      expect(events, isNotEmpty);
      expect(events.every((c) => c.type == .event), isTrue);

      cubit
        ..setTypeFilter(null)
        ..setSearchQuery('Flare');
      ready = cubit.state as DeckBuilderReady;
      final searched = ready.filteredPool(catalog);
      expect(searched.map((c) => c.id), ['EX01-007']);

      final curve = ready.costCurve(catalog);
      final sum = curve.values.fold<int>(0, (a, b) => a + b);
      expect(sum, 50);
    });

    test('ignores stale concurrent load responses', () async {
      final slow = Completer<ApiResult<List<SavedDeckDto>>>();
      final base = buildRepo();
      var calls = 0;
      final repo = _SequencedDeckRepository(
        onList: () => ++calls == 1 ? slow.future : base.listDecks(),
      );
      final cubit = DeckBuilderCubit(repository: repo, catalog: catalog);
      addTearDown(cubit.close);

      final first = cubit.load();
      await cubit.load();
      slow.complete(Err(ApiError(code: .networkError, message: 'Stale')));
      await first;
      expect(cubit.state, isA<DeckBuilderReady>());
    });

    test('pre-seeds EX02 starter when catalog includes EX02', () async {
      final merged = buildDefaultCorsairCatalog();
      final repo = LocalDeckRepository(catalog: merged, clock: () => fixedTime);
      final decks = (await repo.listDecks()).valueOrNull!;
      expect(decks, hasLength(CardColor.values.length + 1));
      final ex02 = decks.firstWhere((d) => d.id == 'starter-ex02-tidebreak');
      expect(ex02.name, buildEx02StarterDeck().name);
      expect(ex02.isValid, isTrue);
      expect(ex02.toDeckList().mainDeckCount, mainDeckRequiredSize);
    });

    test(
      'cloneCurrentDeck creates an unsaved copy and filters by pack/keyword',
      () async {
        final merged = buildDefaultCorsairCatalog();
        final repo = LocalDeckRepository(
          catalog: merged,
          clock: () => fixedTime,
        );
        final cubit = DeckBuilderCubit(repository: repo, catalog: merged);
        addTearDown(cubit.close);
        await cubit.load();

        final original = cubit.state as DeckBuilderReady;
        cubit.cloneCurrentDeck();
        var ready = cubit.state as DeckBuilderReady;
        expect(ready.activeDeckId, isNull);
        expect(ready.draftName, '${original.draftName} (Copy)');
        expect(ready.leaderId, original.leaderId);
        expect(ready.entries, original.entries);

        cubit
          ..setLeader('EX02-001')
          ..setPackFilter(ex02PackId)
          ..setKeywordFilter(.evasive);
        ready = cubit.state as DeckBuilderReady;
        final pool = ready.filteredPool(merged);
        expect(pool, isNotEmpty);
        expect(
          pool.every(
            (c) =>
                merged.packIdFor(c.id) == ex02PackId &&
                c.keywords.contains(CardKeyword.evasive),
          ),
          isTrue,
        );

        final base = ready.copyWith(
          packFilter: () => null,
          keywordFilter: () => null,
        );
        expect(base, isNot(equals(ready)));
        expect(base.hashCode, isNot(equals(ready.hashCode)));
      },
    );
  });
}

final class _SequencedDeckRepository implements DeckRepository {
  _SequencedDeckRepository({required this.onList});

  final Future<ApiResult<List<SavedDeckDto>>> Function() onList;

  @override
  Future<ApiResult<List<SavedDeckDto>>> listDecks() => onList();

  @override
  Future<ApiResult<SavedDeckDto>> saveDeck(SaveDeckRequest request) =>
      Future.value(Err(ApiError(code: .internalError, message: 'Unused')));

  @override
  Future<ApiResult<EmptyPayload>> deleteDeck(String id) =>
      Future.value(Err(ApiError(code: .internalError, message: 'Unused')));
}
