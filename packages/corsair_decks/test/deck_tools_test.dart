import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

CardCatalog _catalogWithFormats() {
  final starter = buildStarterPackManifest();
  final restrictedCard = starter.cards
      .firstWhere((c) => c.colors.contains(CardColor.red) && c.type != .leader)
      .id;
  return CardCatalog.fromManifest(
    CardPackManifest(
      packId: starter.packId,
      name: starter.name,
      version: starter.version,
      cards: starter.cards,
      formats: [
        GameFormat(
          id: 'strict',
          name: 'Strict Red',
          restrictedBaseIds: {restrictedCard: 1},
        ),
        GameFormat(id: 'open', name: 'Open'),
      ],
    ),
  );
}

void main() {
  final fixedTime = DateTime.utc(2026, 12, 25, 12);

  group('deck share code', () {
    test('round-trips starter deck with CSR1. prefix', () {
      final red = buildStarterDeck(.red);
      final code = encodeDeckShareCode(red);
      expect(code, startsWith(deckShareCodePrefix));
      expect(code, isNot(contains('=')));
      expect(looksLikeDeckShareCode(code), isTrue);

      final decodedText = decodeDeckShareCode(code);
      expect(decodedText, equals(formatDeckListText(red)));

      final wrapped = '${code.substring(0, 12)}\n  ${code.substring(12)}';
      expect(decodeDeckShareCode(wrapped), equals(decodedText));

      final reparsed = parseDeckListText(
        decodedText,
        catalog: buildStarterCatalog(),
      );
      expect(reparsed.isValid, isTrue);
      expect(reparsed.deck!.leaderId, red.leaderId);
      expect(reparsed.deck!.mainDeckCount, 50);
    });

    test('rejects malformed and unsupported version codes', () {
      expect(looksLikeDeckShareCode('1xEX01-001\n4xEX01-002'), isFalse);
      expect(looksLikeDeckShareCode('CSR2.abc'), isTrue);

      final badUtf8 = base64UrlEncode([0xFF, 0xFE, 0xFD]).replaceAll('=', '');
      final blank = base64UrlEncode(utf8.encode('   \n  ')).replaceAll('=', '');
      for (final bad in [
        '',
        '1xEX01-001',
        'CSR2.abc',
        'CSR1.',
        'CSR1.***bad***',
        'CSR1.$badUtf8',
        'CSR1.$blank',
      ]) {
        expect(
          () => decodeDeckShareCode(bad),
          throwsA(isA<FormatException>()),
          reason: 'Should reject "$bad"',
        );
      }
    });
  });

  group('computeDeckStats', () {
    test(
      'aggregates colors (dual included), types, counters, and triggers',
      () {
        final dualCatalog = CardCatalog.fromManifest(
          CardPackManifest(
            packId: 'stats-test',
            name: 'Stats Test',
            version: '1.0.0',
            cards: [
              CardDefinition(
                id: 'S-L1',
                name: 'Leader',
                type: .leader,
                colors: const {.red, .blue},
                power: 5000,
                life: 4,
              ),
              CardDefinition(
                id: 'S-01',
                name: 'Dual Crew',
                type: .character,
                colors: const {.red, .blue},
                cost: 2,
                power: 3000,
                counter: 1000,
                triggerText: '[Trigger] Draw 1.',
              ),
              CardDefinition(
                id: 'S-02',
                name: 'Spell',
                type: .event,
                colors: const {.blue},
                cost: 1,
                abilities: const [
                  CardAbility(
                    id: 'trig',
                    trigger: .lifeTrigger,
                    effects: [DrawCardsEffect(1)],
                  ),
                ],
              ),
              CardDefinition(
                id: 'S-03',
                name: 'Ship',
                type: .stage,
                colors: const {.red},
                cost: 1,
                counter: 2000,
              ),
            ],
          ),
        );
        final stats = computeDeckStats(const [
          DeckEntry(cardId: 'S-01', count: 3),
          DeckEntry(cardId: 'S-02', count: 2),
          DeckEntry(cardId: 'S-03', count: 1),
        ], dualCatalog);

        expect(stats.totalCards, 6);
        expect(stats.colorCounts, {CardColor.red: 4, CardColor.blue: 5});
        expect(stats.typeCounts, {
          CardType.character: 3,
          CardType.event: 2,
          CardType.stage: 1,
        });
        expect(stats.counterCounts, {0: 2, 1000: 3, 2000: 1});
        expect(stats.triggerCount, 5);
      },
    );
  });

  group('DeckBuilderCubit format & share code', () {
    test(
      'setFormat re-validates deck and enforces format copy limits',
      () async {
        final catalog = _catalogWithFormats();
        final repo = FakeDeckRepository(
          catalog: catalog,
          clock: () => fixedTime,
        );
        final cubit = DeckBuilderCubit(repository: repo, catalog: catalog);
        addTearDown(cubit.close);
        await cubit.load();

        var ready = cubit.state as DeckBuilderReady;
        expect(ready.isLegal, isTrue);

        cubit.setFormat('strict');
        ready = cubit.state as DeckBuilderReady;
        expect(ready.selectedFormatId, 'strict');
        expect(ready.isLegal, isFalse);
        expect(
          ready.validationIssues.any((i) => i.code == .restrictedExceeded),
          isTrue,
        );

        // Adding another copy of the restricted card is blocked.
        final restrictedId = catalog
            .formatById('strict', now: DateTime.now())!
            .restrictedBaseIds
            .keys
            .first;
        final before = ready.countOf(restrictedId);
        cubit.addCard(restrictedId);
        ready = cubit.state as DeckBuilderReady;
        expect(ready.countOf(restrictedId), before);

        // Switching back to open restores legality.
        cubit.setFormat('open');
        ready = cubit.state as DeckBuilderReady;
        expect(ready.isLegal, isTrue);
      },
    );

    test('a card that is too old says so, not that it is forbidden', () async {
      final pack = buildStarterPackManifest();
      final catalog = CardCatalog.fromManifest(
        CardPackManifest(
          packId: pack.packId,
          name: pack.name,
          version: pack.version,
          cards: pack.cards,
          formats: [
            GameFormat(
              id: 'standard',
              name: 'Standard',
              rotations: [
                FormatRotation(
                  from: DateTime.utc(2020),
                  baseIds: const {'EX01-002'},
                ),
              ],
            ),
          ],
        ),
      );
      final cubit = DeckBuilderCubit(
        repository: FakeDeckRepository(catalog: catalog),
        catalog: catalog,
      );
      addTearDown(cubit.close);
      await cubit.load();
      cubit
        ..setFormat('standard')
        ..addCard('EX01-002');
      expect(
        (cubit.state as DeckBuilderReady).statusMessage,
        '${catalog.require('EX01-002').nameWithId} is too old for Standard: '
        'its block has rotated out.',
      );
    });

    test(
      'imports CSR1 share code and rejects malformed code cleanly',
      () async {
        final catalog = buildStarterCatalog();
        final repo = FakeDeckRepository(
          catalog: catalog,
          clock: () => fixedTime,
        );
        final cubit = DeckBuilderCubit(repository: repo, catalog: catalog);
        addTearDown(cubit.close);
        await cubit.load();

        final blueCode = encodeDeckShareCode(buildStarterDeck(.blue));
        final ok = cubit.importFromText(blueCode);
        expect(ok.isValid, isTrue);
        expect(
          (cubit.state as DeckBuilderReady).leaderId,
          buildStarterDeck(.blue).leaderId,
        );

        final bad = cubit.importFromText('CSR9.notvalid');
        expect(bad.isValid, isFalse);
        expect(
          bad.issues.single.message,
          contains('Unsupported deck share code'),
        );
        expect(
          (cubit.state as DeckBuilderReady).leaderId,
          buildStarterDeck(.blue).leaderId,
        );
      },
    );
  });

  group('DeckBuilderScreen deck tools widgets', () {
    Future<void> pump(
      WidgetTester tester,
      CardCatalog catalog, {
      Brightness brightness = .light,
      int seed = 0xFF1565C0,
      Size size = const Size(1280, 800),
    }) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = FakeDeckRepository(catalog: catalog, clock: () => fixedTime);
      final cubit = DeckBuilderCubit(repository: repo, catalog: catalog);
      addTearDown(cubit.close);
      unawaited(cubit.load());
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Arena', primaryColorArgb: seed),
          brightness: brightness,
          home: RealmPage(
            child: BlocProvider.value(
              value: cubit,
              child: DeckBuilderScreen(catalog: catalog),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows stats, format picker legality, and share code errors', (
      tester,
    ) async {
      final catalog = _catalogWithFormats();
      await pump(tester, catalog);
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_stats_button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_stats_panel')),
        findsOneWidget,
      );
      expect(find.textContaining('Triggers:'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('corsair_decks_stats_close')));
      await tester.pumpAndSettle();

      expect(find.text('Format: All Packs'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_format_picker')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_format_all')),
        findsOneWidget,
      );

      // Select Strict Red format -> red starter becomes illegal, and says why.
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_format_strict')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Format: Strict Red'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_decks_legality_banner')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('corsair_decks_more_button')));
      await tester.pumpAndSettle();
      // Open Import/Export dialog, check CSR1 field, test malformed code error.
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_import_export_button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_share_code_field')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('corsair_decks_share_code_field')),
        'CSR2.badpayload',
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_import_code_button')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Unsupported deck share code'), findsWidgets);
    });

    for (final (brightness, seed, size, label) in [
      (Brightness.light, 0xFF1565C0, const Size(390, 844), 'light 390 blue'),
      (Brightness.dark, 0xFF2E7D32, const Size(1280, 800), 'dark 1280 green'),
    ]) {
      testWidgets('stats and format picker meet accessibility ($label)', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pump(
          tester,
          _catalogWithFormats(),
          brightness: brightness,
          seed: seed,
          size: size,
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        semantics.dispose();
      });
    }
  });
}
