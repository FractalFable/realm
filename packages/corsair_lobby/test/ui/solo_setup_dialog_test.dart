import 'dart:math';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

void main() {
  Future<void> pumpHost(
    WidgetTester tester, {
    required void Function(SoloSetupDraft? draft) onResult,
    CardCatalog? catalog,
    List<DeckList> ownDecks = const [],
    DeckList? initialOpponentDeck,
    Brightness brightness = .light,
    int seedColorArgb = 0xFF0E6BA8,
    Size viewport = const Size(390, 844),
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Arena',
          primaryColorArgb: seedColorArgb,
        ),
        brightness: brightness,
        home: RealmPage(
          child: Builder(
            builder: (context) => Center(
              child: RealmButton(
                key: const ValueKey('open_solo_setup'),
                onPressed: () async {
                  final draft = await showSoloSetupDialog(
                    context,
                    catalog: catalog,
                    ownDecks: ownDecks,
                    initialOpponentDeck: initialOpponentDeck,
                  );
                  onResult(draft);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open_solo_setup')));
    await tester.pumpAndSettle();
  }

  test('soloOpponentDecks lists all 6 EX01 starters plus EX02', () {
    final decks = soloOpponentDecks();
    expect(decks, hasLength(7));
    expect(decks.map((d) => d.leaderId), contains('EX02-001'));
    expect(decks.any((d) => d.name == 'Tidebreak Wayfarers'), isTrue);
    for (final color in CardColor.values) {
      final starter = buildStarterDeck(color);
      expect(decks.any((d) => d.leaderId == starter.leaderId), isTrue);
    }

    final ex01Only = soloOpponentDecks(catalog: buildStarterCatalog());
    expect(ex01Only, hasLength(6));
    expect(ex01Only.any((d) => d.leaderId == 'EX02-001'), isFalse);

    final emptyCatalog = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'custom-empty',
        name: 'Custom Empty',
        version: '1.0.0',
        cards: const [],
      ),
    );
    expect(soloOpponentDecks(catalog: emptyCatalog), isEmpty);
  });

  test('soloDifficultyDescription returns distinct non-empty copy', () {
    final descriptions = [
      for (final difficulty in BotDifficulty.values)
        soloDifficultyDescription(difficulty),
    ];
    for (final text in descriptions) {
      expect(text.trim(), isNotEmpty);
    }
    expect(descriptions.toSet(), hasLength(BotDifficulty.values.length));
  });

  group('summarizeSoloOpponentDeck', () {
    test('summarizes EX02 starter deck with leader stats and keywords', () {
      final catalog = buildDefaultCorsairCatalog();
      final deck = buildEx02StarterDeck();
      final leader = catalog[deck.leaderId]!;

      final summary = summarizeSoloOpponentDeck(deck, catalog);

      expect(summary.deckName, deck.name);
      expect(summary.leaderId, deck.leaderId);
      expect(summary.leaderName, leader.nameWithId);
      expect(summary.leaderLife, leader.life);
      expect(summary.leaderPower, leader.power);
      expect(summary.leaderColors, [
        for (final color in CardColor.values)
          if (leader.colors.contains(color)) color,
      ]);
      expect(summary.leaderTraits, leader.traits);
      expect(summary.leaderEffectText, leader.effectText.trim());
      expect(summary.leaderEffectText, isNotEmpty);
      expect(summary.mainDeckCount, 50);
      expect(
        summary.characterCount + summary.eventCount + summary.stageCount,
        50,
      );
      expect(summary.averageCost, greaterThan(0));
      expect(summary.triggerCount, greaterThanOrEqualTo(0));
      expect(summary.counterCardCount, greaterThan(0));
      expect(
        summary.keywords.any((k) => k == .evasive || k == .steadfast),
        isTrue,
      );
      expect(
        summary.keywords.map((k) => k.index).toList(),
        orderedEquals(summary.keywords.map((k) => k.index).toList()..sort()),
      );
    });

    test('falls back safely when cards are missing from catalog', () {
      final emptyCatalog = CardCatalog.fromManifest(
        CardPackManifest(
          packId: 'custom-empty',
          name: 'Custom Empty',
          version: '1.0.0',
          cards: const [],
        ),
      );
      final deck = buildEx02StarterDeck();

      final summary = summarizeSoloOpponentDeck(deck, emptyCatalog);

      expect(summary.deckName, deck.name);
      expect(summary.leaderId, deck.leaderId);
      expect(summary.leaderName, isNull);
      expect(summary.leaderLife, isNull);
      expect(summary.leaderPower, isNull);
      expect(summary.leaderColors, isEmpty);
      expect(summary.leaderTraits, isEmpty);
      expect(summary.leaderEffectText, isEmpty);
      expect(summary.keywords, isEmpty);
      expect(summary.mainDeckCount, 50);
      expect(summary.averageCost, 0);
      expect(summary.characterCount, 0);
      expect(summary.eventCount, 0);
      expect(summary.stageCount, 0);
      expect(summary.triggerCount, 0);
      expect(summary.counterCardCount, 0);
    });
  });

  group('showSoloSetupDialog theming and responsive layout', () {
    const cases = <(String, Brightness, int, Size)>[
      ('light ocean compact', .light, 0xFF0E6BA8, Size(390, 844)),
      ('dark ocean expanded', .dark, 0xFF0E6BA8, Size(1280, 800)),
      ('light crimson expanded', .light, 0xFF8B2635, Size(1280, 800)),
      ('dark crimson compact', .dark, 0xFF8B2635, Size(390, 844)),
    ];

    for (final (label, brightness, seed, size) in cases) {
      testWidgets('renders cleanly in $label without overflow', (tester) async {
        await pumpHost(
          tester,
          onResult: (_) {},
          brightness: brightness,
          seedColorArgb: seed,
          viewport: size,
        );
        expect(
          find.byKey(const ValueKey('corsair_solo_setup_dialog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_solo_setup_difficulty_hint')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('corsair_solo_setup_preview')),
          findsOneWidget,
        );
        expect(find.text('Novice'), findsOneWidget);
        expect(find.text('Standard'), findsOneWidget);
        expect(find.text('Tactical'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('updates difficulty hint live when selecting chips', (
    tester,
  ) async {
    await pumpHost(tester, onResult: (_) {});

    Text hint() => tester.widget<Text>(
      find.byKey(const ValueKey('corsair_solo_setup_difficulty_hint')),
    );

    expect(hint().data, soloDifficultyDescription(.planning));

    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_difficulty_novice')),
    );
    await tester.pumpAndSettle();
    expect(hint().data, soloDifficultyDescription(.novice));

    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_difficulty_tactical')),
    );
    await tester.pumpAndSettle();
    expect(hint().data, soloDifficultyDescription(.tactical));

    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_difficulty_standard')),
    );
    await tester.pumpAndSettle();
    expect(hint().data, soloDifficultyDescription(.standard));
  });

  testWidgets('updates opponent preview live when changing deck', (
    tester,
  ) async {
    final catalog = buildDefaultCorsairCatalog();
    final blueSummary = summarizeSoloOpponentDeck(
      buildStarterDeck(.blue),
      catalog,
    );
    final ex02Summary = summarizeSoloOpponentDeck(
      buildEx02StarterDeck(),
      catalog,
    );

    await pumpHost(tester, catalog: catalog, onResult: (_) {});

    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('corsair_solo_setup_preview_leader')),
          )
          .data,
      blueSummary.leaderName,
    );

    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_opponent_deck')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      _deckRow('corsair_solo_setup_opponent_deck', 'Tidebreak Wayfarers'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      _deckRow('corsair_solo_setup_opponent_deck', 'Tidebreak Wayfarers'),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('corsair_solo_setup_preview_leader')),
          )
          .data,
      ex02Summary.leaderName,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('corsair_solo_setup_preview_life')),
        matching: find.text('Life ${ex02Summary.leaderLife}'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('corsair_solo_setup_preview_power')),
        matching: find.text('Power ${ex02Summary.leaderPower}'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('corsair_solo_setup_preview_avg_cost')),
        matching: find.text(
          'Avg Cost ${ex02Summary.averageCost.toStringAsFixed(1)}',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('corsair_solo_setup_preview_triggers')),
        matching: find.text('Triggers ${ex02Summary.triggerCount}'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('corsair_solo_setup_preview_keywords')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<EffectText>(
            find.byKey(
              const ValueKey('corsair_solo_setup_preview_leader_effect'),
            ),
          )
          .text,
      ex02Summary.leaderEffectText,
    );
  });

  testWidgets('picks Tactical difficulty and EX02 Tidebreak opponent deck', (
    tester,
  ) async {
    SoloSetupDraft? result;
    await pumpHost(tester, onResult: (draft) => result = draft);

    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_difficulty_tactical')),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_opponent_deck')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      _deckRow('corsair_solo_setup_opponent_deck', 'Tidebreak Wayfarers'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      _deckRow('corsair_solo_setup_opponent_deck', 'Tidebreak Wayfarers'),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_start_button')),
    );
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.difficulty, BotDifficulty.tactical);
    expect(result!.opponentDeck.leaderId, 'EX02-001');
  });

  testWidgets('offers play styles for the Planning bot only', (tester) async {
    SoloSetupDraft? result;
    Future<void> tap(String key) async {
      final control = find.byKey(ValueKey('corsair_solo_setup_$key'));
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    final styles = find.byKey(const ValueKey('corsair_solo_setup_style'));
    await pumpHost(tester, onResult: (draft) => result = draft);
    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_difficulty_standard')),
    );
    await tester.pumpAndSettle();
    expect(styles, findsNothing);
    await tap('difficulty_planning');
    expect(styles, findsOneWidget);
    await tap('style_careful');
    expect(
      find.text(soloStyleDescription(.careful, const GameWords())),
      findsOneWidget,
    );
    await tap('start_button');
    expect(result!.difficulty, BotDifficulty.planning);
    expect(result!.style, BotStyle.careful);

    // A style that was chosen and is out of sight again does not count.
    await pumpHost(tester, onResult: (draft) => result = draft);
    await tap('difficulty_planning');
    await tap('style_careful');
    await tap('difficulty_tactical');
    expect(styles, findsNothing);
    await tap('start_button');
    expect(result!.style, BotStyle.balanced);
  });

  testWidgets('everything can be reached on small phones', (tester) async {
    for (final size in const [Size(320, 568), Size(568, 320)]) {
      await pumpHost(tester, onResult: (_) {}, viewport: size);
      final planning = find.byKey(
        const ValueKey('corsair_solo_setup_difficulty_planning'),
      );
      await tester.ensureVisible(planning);
      await tester.tap(planning);
      await tester.pumpAndSettle();
      expect(
        await controlsOutOfReach(tester.pumpAndSettle),
        isEmpty,
        reason: '$size',
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_solo_setup_cancel_button')),
      );
      await tester.pumpAndSettle();
    }
  });

  test('the bot is called by its level and its style', () {
    expect(soloBotName(.planning, .balanced), 'Solo Bot');
    expect(soloBotName(.tactical, .balanced), 'Solo Bot (Tactical)');
    expect(soloBotName(.planning, .careful), 'Solo Bot (Careful)');
  });

  testWidgets(
    'disables Start Match and hides preview when active catalog has no legal '
    'built-in decks',
    (tester) async {
      final emptyCatalog = CardCatalog.fromManifest(
        CardPackManifest(
          packId: 'custom-empty',
          name: 'Custom Empty',
          version: '1.0.0',
          cards: const [],
        ),
      );
      await pumpHost(tester, catalog: emptyCatalog, onResult: (_) {});

      expect(
        find.byKey(const ValueKey('corsair_solo_setup_no_decks')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('corsair_solo_setup_preview')),
        findsNothing,
      );
      final startButton = tester.widget<RealmButton>(
        find.byKey(const ValueKey('corsair_solo_setup_start_button')),
      );
      expect(startButton.onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'falls back cleanly when initialOpponentDeck is missing from catalog',
    (tester) async {
      SoloSetupDraft? result;
      await pumpHost(
        tester,
        catalog: buildStarterCatalog(),
        initialOpponentDeck: buildEx02StarterDeck(),
        onResult: (draft) => result = draft,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_solo_setup_start_button')),
      );
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.opponentDeck.leaderId, buildStarterDeck(.blue).leaderId);
    },
  );

  testWidgets('offers the starter decks of a pack, also with one Leader', (
    tester,
  ) async {
    final [lights, _] = lanternPack().starterDecks;
    final catalog = buildDefaultCorsairCatalog(
      customPack: lanternPack({
        'starterDecks': [
          lights.toJson(),
          {...lights.toJson(), 'id': 'second', 'name': 'Second Lights'},
        ],
      }),
    );
    SoloSetupDraft? result;
    await pumpHost(
      tester,
      catalog: catalog,
      onResult: (draft) => result = draft,
    );
    expect(find.text('Wick 9'), findsOneWidget);
    expect(find.textContaining('20 Allies'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_opponent_deck')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      _deckRow('corsair_solo_setup_opponent_deck', 'Second Lights'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      _deckRow('corsair_solo_setup_opponent_deck', 'Second Lights'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_start_button')),
    );
    await tester.pumpAndSettle();
    expect(result?.opponentDeck.name, 'Second Lights');
  });

  test('own decks come first, without illegal ones and copies of starters', () {
    final catalog = buildDefaultCorsairCatalog();
    final red = buildStarterDeck(.red);
    DeckList own(String name, List<DeckEntry> cards) =>
        DeckList(name: name, leaderId: red.leaderId, mainDeck: cards);
    final names = soloOpponentDecks(
      catalog: catalog,
      ownDecks: [
        own('Mine', red.mainDeck),
        own('Too few cards', red.mainDeck.sublist(1)),
        own(red.name, red.mainDeck.reversed.toList()),
      ],
    ).map((deck) => deck.name).toList();
    expect(names.first, 'Mine');
    expect(names, isNot(contains('Too few cards')));
    expect(names.where((name) => name == red.name), hasLength(1));
    expect(names, hasLength(8));

    // Changed by the player, under the same name.
    final [first, second, ...rest] = red.mainDeck;
    final changed = own(red.name, [
      DeckEntry(cardId: first.cardId, count: first.count - 1),
      DeckEntry(cardId: second.cardId, count: second.count - 1),
      ...rest,
    ]);
    expect(soloOpponentDecks(ownDecks: [changed]).first, same(changed));
    expect(soloOpponentDecks(ownDecks: [changed]), hasLength(8));
  });

  test('a random opponent is any legal deck but the one it plays against', () {
    final catalog = buildDefaultCorsairCatalog();
    final red = buildStarterDeck(.red);
    final mine = DeckList(
      name: 'Mine',
      leaderId: red.leaderId,
      mainDeck: red.mainDeck,
    );
    final illegal = DeckList(
      name: 'Too few cards',
      leaderId: red.leaderId,
      mainDeck: red.mainDeck.sublist(1),
    );
    final random = Random(1);
    Set<String?> names(DeckList against) => {
      for (var i = 0; i < 300; i++)
        randomSoloOpponent(
          catalog: catalog,
          against: against,
          ownDecks: [mine, illegal],
          random: random,
        )?.name,
    };
    final starters = {for (final d in catalog.starterDecks) d.deck.name};
    expect(names(mine), starters);
    expect(names(red), {...starters, 'Mine'}..remove(red.name));
  });

  test('a random opponent is the same deck only if there is no other', () {
    final red = buildStarterDeck(.red);
    final catalog = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'only-red',
        name: 'Only Red',
        version: '1.0.0',
        cards: [
          for (final card in buildDefaultCorsairCatalog().search())
            if (card.id == red.leaderId ||
                red.mainDeck.any((entry) => entry.cardId == card.id))
              card,
        ],
      ),
    );
    expect(randomSoloOpponent(catalog: catalog, against: red)?.name, red.name);
  });

  testWidgets('gives the bot a deck of the player', (tester) async {
    final red = buildStarterDeck(.red);
    SoloSetupDraft? result;
    await pumpHost(
      tester,
      catalog: buildDefaultCorsairCatalog(),
      ownDecks: [
        DeckList(name: 'Mine', leaderId: red.leaderId, mainDeck: red.mainDeck),
      ],
      onResult: (draft) => result = draft,
    );
    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_opponent_deck')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      _deckRow('corsair_solo_setup_opponent_deck', 'Mine'),
    );
    await tester.pumpAndSettle();
    await tester.tap(_deckRow('corsair_solo_setup_opponent_deck', 'Mine'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_start_button')),
    );
    await tester.pumpAndSettle();
    expect(result?.opponentDeck.name, 'Mine');
  });

  testWidgets('starts with the asked deck, not another with its Leader', (
    tester,
  ) async {
    final red = buildStarterDeck(.red);
    SoloSetupDraft? result;
    await pumpHost(
      tester,
      catalog: buildDefaultCorsairCatalog(),
      ownDecks: [
        DeckList(name: 'Mine', leaderId: red.leaderId, mainDeck: red.mainDeck),
      ],
      initialOpponentDeck: red,
      onResult: (draft) => result = draft,
    );
    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_start_button')),
    );
    await tester.pumpAndSettle();
    expect(result?.opponentDeck.name, red.name);
  });

  testWidgets('cancel returns null without error', (tester) async {
    var called = false;
    SoloSetupDraft? result;
    await pumpHost(
      tester,
      onResult: (draft) {
        called = true;
        result = draft;
      },
    );

    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_cancel_button')),
    );
    await tester.pumpAndSettle();

    expect(called, isTrue);
    expect(result, isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'satisfies Flutter accessibility guidelines in ${brightness.name} mode',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await pumpHost(
            tester,
            catalog: buildDefaultCorsairCatalog(),
            brightness: brightness,
            onResult: (_) {},
          );
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          handle.dispose();
        }
      },
    );
  }
}

/// The row of the deck called [name] in the open choice of decks. Exactly one
/// has to fit.
Finder _deckRow(String field, String name) => find.descendant(
  of: find.byKey(ValueKey('${field}_picker')),
  matching: find.text(name),
);
