import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  final defaultCatalog = buildDefaultCorsairCatalog();
  final manaCatalog = CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'test-mana-pack',
      name: 'Example Mana Pack',
      version: '1.0.0',
      resourceLabel: 'Mana',
      cards: defaultCatalog.manifest.cards,
    ),
  );

  final leaderCard = defaultCatalog.require('EX01-001');
  final stageRestSelfCard = defaultCatalog.require('EX02-015');
  final conditionLeaderCard = defaultCatalog.require('EX02-002');
  final rushCharCard = defaultCatalog.require('EX01-006');
  final eventCard = defaultCatalog.require('EX01-007');
  final otherCharCard = defaultCatalog.require('EX01-002');

  final freeMainCard = CardDefinition(
    id: 'TST-001',
    name: 'Beacon Keeper',
    type: .character,
    colors: const {.blue},
    cost: 4,
    power: 5000,
    counter: 1000,
    traits: const ['Harbor'],
    keywords: const {.blocker},
    effectText: '[Activate Main] Draw 1 card.',
    triggerText: 'Draw 1 card.',
    abilities: const [
      CardAbility(
        id: 'tst_001_free_main',
        trigger: .activateMain,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  );

  Future<void> pumpDialogTrigger(
    WidgetTester tester, {
    required Future<void> Function(BuildContext context) onOpen,
    Brightness brightness = .light,
    int seed = 0xFF00695C,
    Size size = const Size(1280, 800),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: Builder(
            builder: (context) => Center(
              child: RealmButton(
                key: const ValueKey('open_dialog'),
                onPressed: () {
                  // Dialog lifecycle is managed by Navigator in the test.
                  // ignore: discarded_futures
                  onOpen(context);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(_key('open_dialog'));
    await tester.pumpAndSettle();
  }

  group('showCardInspectorDialog stats, modifiers, and keywords', () {
    testWidgets('shows modified cost/power deltas and deduplicates keywords', (
      tester,
    ) async {
      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showCardInspectorDialog(
          context,
          definition: freeMainCard,
          words: const GameWords(energy: 'Mana', character: 'Ally'),
          instance: CardInstance(
            instanceId: 'c1',
            cardId: freeMainCard.id,
            attachedEnergy: 2,
            rested: true,
          ),
          effectiveCost: 2,
          effectivePower: 7000,
          grantedKeywords: const {.blocker, .rush},
        ),
      );

      expect(find.textContaining(' · ALLY · '), findsOneWidget);
      expect(_key('corsair_card_inspector_dialog'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('corsair_inspector_cost_tag'),
          matching: find.text('Cost: 2'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('corsair_inspector_cost_tag'),
          matching: find.text('(base 4)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('corsair_inspector_power_tag'),
          matching: find.text('Power: 7000'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('corsair_inspector_power_tag'),
          matching: find.text('(base 5000)'),
        ),
        findsOneWidget,
      );
      expect(find.text('+2 Mana'), findsOneWidget);
      expect(find.text('Rested'), findsOneWidget);
      expect(find.text('Blocker'), findsOneWidget);
      expect(_key('corsair_inspector_granted_blocker'), findsNothing);
      expect(_key('corsair_inspector_granted_rush'), findsOneWidget);
      expect(find.text('+Rush'), findsOneWidget);
      expect(find.text('[Activate Main] Draw 1 card.'), findsOneWidget);
      expect(find.text('[Trigger] Draw 1 card.'), findsOneWidget);

      await tester.tap(_key('corsair_inspector_close'));
      await tester.pumpAndSettle();
      expect(_key('corsair_card_inspector_dialog'), findsNothing);
    });

    testWidgets(
      'shows debuffed power tone and omits base delta when unchanged',
      (tester) async {
        await pumpDialogTrigger(
          tester,
          onOpen: (context) => showCardInspectorDialog(
            context,
            definition: freeMainCard,
            words: const GameWords(),
            effectiveCost: 4,
            effectivePower: 3000,
          ),
        );

        expect(
          find.descendant(
            of: _key('corsair_inspector_cost_tag'),
            matching: find.text('Cost: 4'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('corsair_inspector_cost_tag'),
            matching: find.textContaining('(base'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: _key('corsair_inspector_power_tag'),
            matching: find.text('Power: 3000'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _key('corsair_inspector_power_tag'),
            matching: find.text('(base 5000)'),
          ),
          findsOneWidget,
        );

        final costTag = tester.widget<RealmTag>(
          _key('corsair_inspector_cost_tag'),
        );
        final powerTag = tester.widget<RealmTag>(
          _key('corsair_inspector_power_tag'),
        );
        expect(costTag.tone, RealmTone.calm);
        expect(powerTag.tone, RealmTone.bad);
      },
    );

    testWidgets('guards Leader null cost even if effectiveCost is passed', (
      tester,
    ) async {
      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showCardInspectorDialog(
          context,
          definition: leaderCard,
          words: const GameWords(),
          effectiveCost: 0,
          effectivePower: 6000,
        ),
      );

      expect(find.textContaining('Cost:'), findsOneWidget);
      expect(find.textContaining('(base null)'), findsNothing);
      expect(
        find.descendant(
          of: _key('corsair_inspector_power_tag'),
          matching: find.text('Power: 6000'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('corsair_inspector_power_tag'),
          matching: find.text('(base 5000)'),
        ),
        findsOneWidget,
      );
      final costTag = tester.widget<RealmTag>(
        _key('corsair_inspector_cost_tag'),
      );
      expect(costTag.tone, RealmTone.calm);

      await tester.tap(_key('corsair_inspector_close'));
      await tester.pumpAndSettle();

      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showCardInspectorDialog(
          context,
          definition: leaderCard,
          words: const GameWords(),
        ),
      );
      expect(find.textContaining('Cost:'), findsNothing);
      expect(_key('corsair_inspector_cost_tag'), findsNothing);
    });
  });

  group('showCardInspectorDialog Activate: Main labels and gating', () {
    testWidgets('gates Leader ability by attached energy and oncePerTurn', (
      tester,
    ) async {
      String? activated;

      // Insufficient energy -> disabled button with custom resource label.
      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showCardInspectorDialog(
          context,
          definition: leaderCard,
          words: const GameWords(energy: 'Mana'),
          instance: CardInstance(instanceId: 'l0', cardId: leaderCard.id),
          canActivateAbilities: true,
          onActivateAbility: (id) => activated = id,
        ),
      );
      expect(find.text('Activate (Mana x1)'), findsOneWidget);
      expect(
        tester
            .widget<RealmButton>(_key('corsair_activate_ex01_001_main'))
            .onPressed,
        isNull,
      );
      await tester.tap(_key('corsair_inspector_close'));
      await tester.pumpAndSettle();

      // Enough energy -> enabled, dispatches callback and closes dialog.
      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showCardInspectorDialog(
          context,
          definition: leaderCard,
          words: const GameWords(energy: 'Mana'),
          instance: CardInstance(
            instanceId: 'l1',
            cardId: leaderCard.id,
            attachedEnergy: 1,
          ),
          canActivateAbilities: true,
          onActivateAbility: (id) => activated = id,
        ),
      );
      expect(find.text('Activate (Mana x1)'), findsOneWidget);
      await tester.tap(_key('corsair_activate_ex01_001_main'));
      await tester.pumpAndSettle();
      expect(activated, 'ex01_001_main');
      expect(_key('corsair_card_inspector_dialog'), findsNothing);

      // Already used once-per-turn -> disabled with "· Used" suffix.
      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showCardInspectorDialog(
          context,
          definition: leaderCard,
          words: const GameWords(energy: 'Mana'),
          instance: CardInstance(
            instanceId: 'l2',
            cardId: leaderCard.id,
            attachedEnergy: 1,
            usedOncePerTurnAbilityIds: const {'ex01_001_main'},
          ),
          canActivateAbilities: true,
          onActivateAbility: (id) => activated = id,
        ),
      );
      expect(find.text('Activate (Mana x1) · Used'), findsOneWidget);
      expect(
        tester
            .widget<RealmButton>(_key('corsair_activate_ex01_001_main'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('gates Rest Self cost by rested state', (tester) async {
      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showCardInspectorDialog(
          context,
          definition: stageRestSelfCard,
          words: const GameWords(),
          instance: CardInstance(
            instanceId: 's1',
            cardId: stageRestSelfCard.id,
            rested: true,
          ),
          canActivateAbilities: true,
          onActivateAbility: (_) {},
        ),
      );
      expect(find.text('Activate (Rest Self)'), findsOneWidget);
      expect(
        tester
            .widget<RealmButton>(_key('corsair_activate_ex02_015_main'))
            .onPressed,
        isNull,
      );
      await tester.tap(_key('corsair_inspector_close'));
      await tester.pumpAndSettle();

      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showCardInspectorDialog(
          context,
          definition: stageRestSelfCard,
          words: const GameWords(),
          instance: CardInstance(
            instanceId: 's2',
            cardId: stageRestSelfCard.id,
          ),
          canActivateAbilities: true,
          onActivateAbility: (_) {},
        ),
      );
      expect(
        tester
            .widget<RealmButton>(_key('corsair_activate_ex02_015_main'))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets(
      'formats condition-only, free, and hidden Activate: Main abilities',
      (tester) async {
        await pumpDialogTrigger(
          tester,
          onOpen: (context) => showCardInspectorDialog(
            context,
            definition: conditionLeaderCard,
            words: const GameWords(),
            canActivateAbilities: true,
            onActivateAbility: (_) {},
          ),
        );
        expect(find.text('Activate (Hand <=5)'), findsOneWidget);
        await tester.tap(_key('corsair_inspector_close'));
        await tester.pumpAndSettle();

        await pumpDialogTrigger(
          tester,
          onOpen: (context) => showCardInspectorDialog(
            context,
            definition: freeMainCard,
            words: const GameWords(),
            canActivateAbilities: true,
            onActivateAbility: (_) {},
          ),
        );
        expect(find.text('Activate Main'), findsOneWidget);
        await tester.tap(_key('corsair_inspector_close'));
        await tester.pumpAndSettle();

        await pumpDialogTrigger(
          tester,
          onOpen: (context) => showCardInspectorDialog(
            context,
            definition: freeMainCard,
            words: const GameWords(),
            onActivateAbility: (_) {},
          ),
        );
        expect(find.text('Activate Abilities'), findsNothing);
        expect(_key('corsair_activate_tst_001_free_main'), findsNothing);
      },
    );
  });

  group('showReplaceCharacterDialog', () {
    testWidgets(
      'differentiates duplicate copies, handles unknown card IDs, and returns chosen ID or null',
      (tester) async {
        String? chosen = 'sentinel';
        final characters = [
          CardInstance(
            instanceId: 'copy_a',
            cardId: otherCharCard.id,
            attachedEnergy: 2,
          ),
          CardInstance(
            instanceId: 'copy_b',
            cardId: otherCharCard.id,
            rested: true,
          ),
          CardInstance(instanceId: 'rush_1', cardId: rushCharCard.id),
          CardInstance(instanceId: 'mystery_1', cardId: 'UNKNOWN-999'),
        ];

        await pumpDialogTrigger(
          tester,
          onOpen: (context) async {
            chosen = await showReplaceCharacterDialog(
              context,
              characters: characters,
              catalog: manaCatalog,
            );
          },
        );

        expect(_key('corsair_replace_character_dialog'), findsOneWidget);
        expect(
          find.text(
            'Select which of your Characters to replace. Attached Mana '
            'returns rested.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Active · +2 Mana'), findsOneWidget);
        expect(find.textContaining('Rested'), findsOneWidget);
        expect(
          find.textContaining(
            'Cost ${rushCharCard.cost} · ${rushCharCard.power} Power · Active · Rush',
          ),
          findsOneWidget,
        );
        expect(find.text('UNKNOWN-999'), findsOneWidget);

        await tester.tap(_key('corsair_replace_character_copy_b'));
        await tester.pumpAndSettle();
        expect(chosen, 'copy_b');

        await tester.tap(_key('open_dialog'));
        await tester.pumpAndSettle();
        await tester.tap(_key('corsair_replace_character_cancel'));
        await tester.pumpAndSettle();
        expect(chosen, isNull);
      },
    );
  });

  group('showTrashViewerDialog', () {
    testWidgets('shows empty state without summary header', (tester) async {
      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showTrashViewerDialog(
          context,
          title: 'Your Trash',
          cards: const [],
          catalog: defaultCatalog,
        ),
      );

      expect(_key('corsair_trash_dialog'), findsOneWidget);
      expect(find.text('Your Trash (0)'), findsOneWidget);
      expect(find.text('Trash: no cards.'), findsOneWidget);
      expect(_key('corsair_trash_summary'), findsNothing);
    });

    testWidgets(
      'lists cards newest first with type summary and opens inspector on tap',
      (tester) async {
        final cards = [
          CardInstance(instanceId: 't1', cardId: otherCharCard.id),
          CardInstance(instanceId: 't2', cardId: eventCard.id),
          CardInstance(instanceId: 't3', cardId: rushCharCard.id),
        ];
        await pumpDialogTrigger(
          tester,
          onOpen: (context) => showTrashViewerDialog(
            context,
            title: 'Your Trash',
            cards: cards,
            catalog: defaultCatalog,
          ),
        );

        expect(find.text('Your Trash (3)'), findsOneWidget);
        expect(
          find.text(
            '2 Characters · 1 Event · Newest first · Tap a card to inspect',
          ),
          findsOneWidget,
        );

        // Newest card (t3 = rushCharCard) appears before oldest (t1 = otherCharCard).
        final newestTop = tester.getTopLeft(find.text(rushCharCard.name)).dx;
        final oldestTop = tester.getTopLeft(find.text(otherCharCard.name)).dx;
        expect(newestTop, lessThan(oldestTop));

        await tester.tap(find.text(rushCharCard.name));
        await tester.pumpAndSettle();
        expect(_key('corsair_card_inspector_dialog'), findsOneWidget);
        expect(find.text(rushCharCard.name), findsWidgets);

        await tester.tap(_key('corsair_inspector_close'));
        await tester.pumpAndSettle();
        await tester.tap(_key('corsair_trash_close'));
        await tester.pumpAndSettle();
        expect(_key('corsair_trash_dialog'), findsNothing);
      },
    );
  });

  group('confirmConcedeDialog and showShortcutsHelpDialog', () {
    testWidgets(
      'confirmConcedeDialog returns true on Concede and false on Cancel',
      (tester) async {
        bool? result;
        await pumpDialogTrigger(
          tester,
          onOpen: (context) async {
            result = await confirmConcedeDialog(context);
          },
        );
        await tester.tap(_key('corsair_concede_cancel'));
        await tester.pumpAndSettle();
        expect(result, isFalse);

        await tester.tap(_key('open_dialog'));
        await tester.pumpAndSettle();
        await tester.tap(_key('corsair_concede_confirm'));
        await tester.pumpAndSettle();
        expect(result, isTrue);
      },
    );

    testWidgets('showShortcutsHelpDialog interpolates custom resourceLabel', (
      tester,
    ) async {
      await pumpDialogTrigger(
        tester,
        onOpen: (context) => showShortcutsHelpDialog(
          context,
          catalog: CardCatalog.fromManifest(
            CardPackManifest.fromJson({
              ...buildStarterPackManifest().toJson(),
              'resourceLabel': 'Mana',
            }),
          ),
        ),
      );
      expect(_key('corsair_shortcuts_dialog'), findsOneWidget);
      expect(find.text('Toggle Attach +1 Mana mode'), findsOneWidget);
      expect(
        find.text('End Turn (Main) / Pass Counter (Defending)'),
        findsOneWidget,
      );
      await tester.tap(_key('corsair_shortcuts_close'));
      await tester.pumpAndSettle();
      expect(_key('corsair_shortcuts_dialog'), findsNothing);
    });
  });

  for (final (label, brightness, seed, size) in [
    ('light_teal_compact', Brightness.light, 0xFF00695C, const Size(390, 844)),
    ('dark_amber_expanded', Brightness.dark, 0xFFE65100, const Size(1280, 800)),
  ]) {
    testWidgets('dialogs meet accessibility guidelines ($label)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        // Card Inspector with modified stats + enabled Activate button.
        await pumpDialogTrigger(
          tester,
          brightness: brightness,
          seed: seed,
          size: size,
          onOpen: (context) => showCardInspectorDialog(
            context,
            definition: leaderCard,
            words: const GameWords(energy: 'Mana'),
            instance: CardInstance(
              instanceId: 'l_a11y',
              cardId: leaderCard.id,
              attachedEnergy: 1,
            ),
            effectivePower: 7000,
            grantedKeywords: const {.rush},
            canActivateAbilities: true,
            onActivateAbility: (_) {},
          ),
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.tap(_key('corsair_inspector_close'));
        await tester.pumpAndSettle();

        // Replace Character dialog with 5 characters including attached Energy.
        await pumpDialogTrigger(
          tester,
          brightness: brightness,
          seed: seed,
          size: size,
          onOpen: (context) => showReplaceCharacterDialog(
            context,
            catalog: manaCatalog,
            characters: [
              CardInstance(
                instanceId: 'r1',
                cardId: otherCharCard.id,
                attachedEnergy: 1,
              ),
              CardInstance(
                instanceId: 'r2',
                cardId: otherCharCard.id,
                rested: true,
              ),
              CardInstance(instanceId: 'r3', cardId: rushCharCard.id),
              CardInstance(instanceId: 'r4', cardId: rushCharCard.id),
              CardInstance(instanceId: 'r5', cardId: otherCharCard.id),
            ],
          ),
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.tap(_key('corsair_replace_character_cancel'));
        await tester.pumpAndSettle();

        // Trash Viewer with multiple cards.
        await pumpDialogTrigger(
          tester,
          brightness: brightness,
          seed: seed,
          size: size,
          onOpen: (context) => showTrashViewerDialog(
            context,
            title: 'Your Trash',
            catalog: defaultCatalog,
            cards: [
              CardInstance(instanceId: 'tr1', cardId: otherCharCard.id),
              CardInstance(instanceId: 'tr2', cardId: eventCard.id),
              CardInstance(instanceId: 'tr3', cardId: rushCharCard.id),
            ],
          ),
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.tap(_key('corsair_trash_close'));
        await tester.pumpAndSettle();
      } finally {
        semantics.dispose();
      }
    });
  }
}
