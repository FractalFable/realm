import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  Future<void> pumpHost(
    WidgetTester tester, {
    required void Function(SoloSetupDraft? draft) onResult,
    CardCatalog? catalog,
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

  test('builtInSoloOpponentDecks lists all 6 EX01 starters plus EX02', () {
    final decks = builtInSoloOpponentDecks();
    expect(decks, hasLength(7));
    expect(decks.map((d) => d.leaderId), contains('EX02-001'));
    expect(decks.any((d) => d.name == 'Tidebreak Wayfarers'), isTrue);
    for (final color in CardColor.values) {
      final starter = buildStarterDeck(color);
      expect(decks.any((d) => d.leaderId == starter.leaderId), isTrue);
    }

    final ex01Only = builtInSoloOpponentDecks(catalog: buildStarterCatalog());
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
    expect(builtInSoloOpponentDecks(catalog: emptyCatalog), isEmpty);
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
        expect(find.text('Novice'), findsOneWidget);
        expect(find.text('Standard'), findsOneWidget);
        expect(find.text('Tactical'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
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
    await tester.tap(find.text('Tidebreak Wayfarers (EX02-001)').last);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('corsair_solo_setup_start_button')),
    );
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.difficulty, BotDifficulty.tactical);
    expect(result!.opponentDeck.leaderId, 'EX02-001');
  });

  testWidgets(
    'disables Start Match when active catalog has no legal built-in decks',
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

  testWidgets('satisfies Flutter accessibility guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await pumpHost(tester, onResult: (_) {});
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    } finally {
      handle.dispose();
    }
  });
}
