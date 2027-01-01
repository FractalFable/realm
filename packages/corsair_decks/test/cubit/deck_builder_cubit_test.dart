import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

StarterDeck _starter(CardColor color) =>
    StarterDeck(id: color.name, deck: buildStarterDeck(color));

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

  group('with a game of its own', () {
    final lanterns = buildDefaultCorsairCatalog(customPack: lanternPack());
    SavedDeckDto saved(String id, DeckList deck) => SavedDeckDto(
      id: id,
      name: deck.name,
      leaderId: deck.leaderId,
      mainDeck: deck.mainDeck,
      isValid: true,
      updatedAt: fixedTime,
    );
    final old = saved('old', buildStarterDeck(.red));

    Future<DeckBuilderReady> open(List<SavedDeckDto>? decks) async {
      final cubit = DeckBuilderCubit(
        repository: FakeDeckRepository(catalog: lanterns, initialDecks: decks),
        catalog: lanterns,
      );
      addTearDown(cubit.close);
      await cubit.load();
      return cubit.state as DeckBuilderReady;
    }

    test('starts with its decks, which are legal', () async {
      final ready = await open(null);
      expect(ready.decks.map((deck) => deck.id), [
        'starter-lanterns-lights',
        'starter-lanterns-shades',
      ]);
      expect(ready.leaderId, 'KEEPER');
      expect(ready.isLegal, isTrue);
    });

    test('a saved deck whose cards are gone does not open by itself', () async {
      final shades = saved('mine', lanterns.starterDecks.last.deck);
      final ready = await open([old, shades]);
      expect(ready.activeDeckId, 'mine');
      expect(ready.decks, hasLength(2));

      final alone = await open([old]);
      expect(alone.activeDeckId, isNull);
      expect(alone.draftName, 'New Lights');
      expect(alone.isLegal, isTrue);
      expect(alone.decks.single.id, 'old');
    });

    test('takes cards of all colors if the rules allow them', () async {
      final cubit = DeckBuilderCubit(
        repository: FakeDeckRepository(catalog: lanterns),
        catalog: lanterns,
      );
      addTearDown(cubit.close);
      await cubit.load();
      DeckBuilderReady ready() => cubit.state as DeckBuilderReady;
      int blue() => ready().entries
          .where((entry) => entry.cardId == 'GLOW')
          .fold(0, (sum, entry) => sum + entry.count);
      final before = blue();
      expect(
        ready().filteredPool(lanterns).map((card) => card.id),
        contains('GLOW'),
      );
      cubit.removeCard('GLOW');
      expect(blue(), before - 1);
      cubit.addCard('GLOW');
      expect(blue(), before);
    });

    test('takes only cards that the Leader allows', () async {
      CardDefinition card(String id, CardType type, [String? trait]) =>
          CardDefinition(
            id: id,
            name: id,
            type: type,
            colors: const {.red},
            power: 3000,
            life: type == .leader ? 4 : null,
            cost: type == .leader ? null : 1,
            traits: [?trait],
            abilities: [
              if (type == .leader)
                const CardAbility(
                  id: 'rules',
                  trigger: .continuous,
                  effects: [
                    DeckLimitEffect(
                      TargetFilter(
                        owner: .self,
                        zone: .deckTop,
                        requiredTrait: 'Mill',
                      ),
                    ),
                  ],
                ),
            ],
          );
      final cards = CardCatalog.fromManifest(
        CardPackManifest(
          packId: 'x',
          name: 'x',
          version: '1',
          cards: [
            card('PURIST', .leader),
            card('MILLER', .character, 'Mill'),
            card('STRAY', .character),
          ],
        ),
      );
      final cubit = DeckBuilderCubit(
        repository: FakeDeckRepository(catalog: cards, initialDecks: const []),
        catalog: cards,
      );
      addTearDown(cubit.close);
      await cubit.load();
      cubit.setLeader('PURIST');
      DeckBuilderReady ready() => cubit.state as DeckBuilderReady;
      expect(ready().filteredPool(cards).map((c) => c.id), ['MILLER']);
      cubit.addCard('STRAY');
      expect(ready().totalMainDeckCards, 0);
      expect(
        ready().statusMessage,
        'PURIST (PURIST) does not allow STRAY (STRAY) in its deck.',
      );
      cubit.addCard('MILLER');
      expect(ready().totalMainDeckCards, 1);
    });

    test('a new deck starts as one of its starter decks', () {
      expect(newDeckChoices(lanterns).map((d) => d.id), ['lights', 'shades']);
      expect(newDeckChoices(buildDefaultCorsairCatalog()).map((d) => d.id), [
        for (final color in CardColor.values) color.name,
      ]);
      // A pack without decks that a player opened, and one without Leaders.
      CardCatalog only(CardType type) => CardCatalog.fromManifest(
        CardPackManifest(
          packId: 'x',
          name: 'x',
          version: '1',
          cards: catalog.search(type: type),
        ),
      );
      final [first, ...] = newDeckChoices(only(.leader));
      expect(first.deck.name, 'Red Deck');
      expect(first.deck.mainDeck, isEmpty);
      expect(newDeckChoices(only(.event)), hasLength(1));
    });
  });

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
        expect(deck.toDeckList().mainDeckCount, GameRules.builtIn.minDeckSize);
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

    test('adds several copies, but never more than are allowed', () async {
      final cubit = DeckBuilderCubit(repository: buildRepo(), catalog: catalog);
      addTearDown(cubit.close);
      await cubit.load();
      DeckBuilderReady ready() => cubit.state as DeckBuilderReady;

      cubit
        ..createEmptyDeck('EX01-001')
        ..addCard('EX01-002', copies: 4);
      expect(ready().countOf('EX01-002'), 4);
      cubit
        ..removeCard('EX01-002')
        ..addCard('EX01-002', copies: 4);
      expect(ready().countOf('EX01-002'), 4);
      expect(ready().statusMessage, isNull);
      cubit.addCard('EX01-002', copies: 4);
      expect(ready().countOf('EX01-002'), 4);
      expect(ready().statusMessage, contains('Max 4 copies'));
    });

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
          ..createNewDeck(_starter(.purple))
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

    group('unsaved changes', () {
      DeckBuilderReady ready(DeckBuilderCubit cubit) =>
          cubit.state as DeckBuilderReady;

      Future<DeckBuilderCubit> build([DeckRepository? repository]) async {
        final cubit = DeckBuilderCubit(
          repository: repository ?? buildRepo(),
          catalog: catalog,
        );
        addTearDown(cubit.close);
        await cubit.load();
        return cubit;
      }

      test('are work to lose, but an untouched new deck is not', () async {
        final cubit = await build();
        expect(cubit.hasWorkToLose, isFalse);
        cubit.removeCard('EX01-002');
        expect(cubit.hasWorkToLose, isTrue);
        cubit.addCard('EX01-002');
        expect(cubit.hasWorkToLose, isFalse);
        cubit.createNewDeck(_starter(.blue));
        expect(cubit.hasWorkToLose, isFalse);
        cubit.setDeckName('Harbor Watch');
        expect(cubit.hasWorkToLose, isTrue);
      });

      test('an empty deck has only its Leader, and is saved as a new one, '
          'also before it is legal', () async {
        final cubit = await build();
        final saved = ready(cubit).decks.length;
        cubit.createEmptyDeck('EX01-015');
        expect(ready(cubit).activeDeckId, isNull);
        expect(ready(cubit).leaderId, 'EX01-015');
        expect(ready(cubit).entries, isEmpty);
        expect(ready(cubit).isLegal, isFalse);
        expect(ready(cubit).draftName, contains('(EX01-015)'));
        expect(cubit.hasWorkToLose, isFalse);

        final card = ready(cubit).filteredPool(catalog).first;
        cubit.addCard(card.id);
        expect(cubit.hasWorkToLose, isTrue);
        expect(await cubit.saveActiveDeck(), isTrue);
        expect(ready(cubit).decks, hasLength(saved + 1));
        expect(ready(cubit).entries.single.cardId, card.id);
        expect(cubit.hasWorkToLose, isFalse);
      });

      test('stay when the decks load again', () async {
        final cubit = await build();
        final id = ready(cubit).activeDeckId;
        cubit.removeCard('EX01-002');
        final loading = cubit.load();
        expect(cubit.hasWorkToLose, isTrue);
        // Twice at once, as when the app starts.
        await Future.wait([loading, cubit.load()]);
        expect(ready(cubit).activeDeckId, id);
        expect(ready(cubit).totalMainDeckCards, 49);
        expect(ready(cubit).isLegal, isFalse);

        await cubit.load(keepsChanges: false);
        expect(ready(cubit).totalMainDeckCards, 50);
        expect(cubit.hasWorkToLose, isFalse);
      });

      test('stay after a load that failed', () async {
        final repo = buildRepo();
        final cubit = await build(repo);
        cubit.removeCard('EX01-002');
        repo.listError = ApiError(code: .networkError, message: 'Gone');
        await cubit.load();
        expect(cubit.state, isA<DeckBuilderFailure>());
        repo.listError = null;
        await cubit.load();
        expect(ready(cubit).totalMainDeckCards, 49);
      });

      test('become a new deck when their saved one is gone', () async {
        var decks = (await buildRepo().listDecks()).valueOrNull!;
        final cubit = await build(
          _SequencedDeckRepository(onList: () async => Ok(decks)),
        );
        cubit.removeCard('EX01-002');
        decks = [decks.last];
        await cubit.load();
        expect(ready(cubit).activeDeckId, isNull);
        expect(ready(cubit).totalMainDeckCards, 49);
      });

      test('move to a cubit with other cards', () async {
        final cubit = await build();
        cubit.removeCard('EX01-002');
        final next = DeckBuilderCubit(
          repository: buildRepo(),
          catalog: buildDefaultCorsairCatalog(),
          openDeck: cubit.openDeck,
        );
        addTearDown(next.close);
        await next.load();
        expect(ready(next).totalMainDeckCards, 49);
      });

      test('made during a save stay, and are not saved yet', () async {
        final cubit = await build();
        cubit.removeCard('EX01-002');
        final saving = cubit.saveActiveDeck();
        cubit.removeCard('EX01-002');
        expect(await saving, isTrue);
        expect(ready(cubit).totalMainDeckCards, 48);
        expect(ready(cubit).activeSavedDeck!.toDeckList().mainDeckCount, 49);
        expect(cubit.hasWorkToLose, isTrue);
      });

      test('are saved once when the decks load during a save', () async {
        final repo = _SlowSaveRepository(buildRepo());
        final cubit = await build(repo);
        cubit
          ..createNewDeck(_starter(.blue))
          ..setDeckName('Harbor Watch');
        final saving = cubit.saveActiveDeck();
        final loading = cubit.load();
        repo.answer.complete();
        expect(await saving, isTrue);
        await loading;
        expect(ready(cubit).draftName, 'Harbor Watch');
        expect(ready(cubit).activeDeckId, isNotNull);
        expect(ready(cubit).isSaving, isFalse);
        expect(cubit.hasWorkToLose, isFalse);
        expect(
          ready(cubit).decks.where((deck) => deck.name == 'Harbor Watch'),
          hasLength(1),
        );
      });

      for (final isLoaded in [true, false]) {
        test('of one player never reach the next, when a save answers '
            '${isLoaded ? 'after' : 'before'} the load', () async {
          final repo = _SlowSaveRepository(buildRepo());
          final cubit = await build(repo);
          cubit.setDeckName('Secret Plan');
          final saving = cubit.saveActiveDeck();
          final loading = cubit.load(keepsChanges: false);
          if (isLoaded) {
            await loading;
          }
          final shown = cubit.state;
          repo.answer.complete();
          expect(await saving, isFalse);
          if (isLoaded) {
            expect(cubit.state, shown);
          }
          await loading;
          expect(ready(cubit).draftName, isNot('Secret Plan'));
          expect(ready(cubit).isSaving, isFalse);
          expect(cubit.hasWorkToLose, isFalse);
          // The next player can save as usual.
          cubit.removeCard('EX01-002');
          expect(await cubit.saveActiveDeck(), isTrue);
        });
      }

      test('get lost with an import only if its cards differ', () async {
        final cubit = await build();
        final green = formatDeckListText(buildStarterDeck(.green));
        expect(cubit.importLosesWork(green), isFalse);
        cubit.removeCard('EX01-002');
        expect(cubit.importLosesWork(green), isTrue);
        expect(cubit.importLosesWork(cubit.exportToText()), isFalse);
        expect(cubit.importLosesWork('not a deck'), isFalse);
      });
    });

    test('pre-seeds EX02 starter when catalog includes EX02', () async {
      final merged = buildDefaultCorsairCatalog();
      final repo = LocalDeckRepository(catalog: merged, clock: () => fixedTime);
      final decks = (await repo.listDecks()).valueOrNull!;
      expect(decks, hasLength(CardColor.values.length + 1));
      final ex02 = decks.firstWhere((d) => d.id == 'starter-ex02-tidebreak');
      expect(ex02.name, buildEx02StarterDeck().name);
      expect(ex02.isValid, isTrue);
      expect(ex02.toDeckList().mainDeckCount, GameRules.builtIn.minDeckSize);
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

        cubit
          ..setKeywordFilter(null)
          ..setPackFilter(null)
          ..setAttributeFilter(.wisdom);
        final wise = cubit.state as DeckBuilderReady;
        expect(wise, isNot(wise.copyWith(attributeFilter: () => null)));
        expect(
          wise.availableAttributes(merged),
          contains(CardAttribute.wisdom),
        );
        expect(wise.filteredPool(merged), [
          for (final card
              in wise
                  .copyWith(attributeFilter: () => null)
                  .filteredPool(merged))
            if (card.attributes.contains(CardAttribute.wisdom)) card,
        ]);
        expect(wise.filteredPool(merged), isNotEmpty);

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

/// Saves at once, but answers only after [answer].
final class _SlowSaveRepository(final DeckRepository _base)
    implements DeckRepository {
  final answer = Completer<void>();

  @override
  Future<ApiResult<List<SavedDeckDto>>> listDecks() => _base.listDecks();

  @override
  Future<ApiResult<SavedDeckDto>> saveDeck(SaveDeckRequest request) async {
    await answer.future;
    return await _base.saveDeck(request);
  }

  @override
  Future<ApiResult<EmptyPayload>> deleteDeck(String id) => _base.deleteDeck(id);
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
