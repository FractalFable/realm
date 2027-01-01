import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

/// What a card does, in the look of a printed one.
Finder _cardText(String text) => find.byWidgetPredicate(
  (widget) => switch (widget) {
    EffectText(text: final shown) ||
    TriggerText(text: final shown) => shown == text,
    _ => false,
  },
);

void main() {
  final defaultCatalog = buildDefaultCorsairCatalog();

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
    RealmFinish finish = .leaf,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        finish: finish,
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
    for (final (from, isUpgrade) in [
      ('an effect', false),
      ('an upgrade', true),
    ]) {
      testWidgets('explains Taunt once, on a phone, from $from', (
        tester,
      ) async {
        await pumpDialogTrigger(
          tester,
          size: const Size(390, 844),
          onOpen: (context) => showCardInspectorDialog(
            context,
            definition: isUpgrade
                ? upgradedCard(freeMainCard, const [
                    CardUpgrade(
                      id: 'taunt',
                      name: 'Loud',
                      text: 'It is loud.',
                      keywords: {.drawsAttacks},
                    ),
                  ])
                : freeMainCard,
            words: const GameWords(),
            grantedKeywords: isUpgrade ? const {} : const {.drawsAttacks},
          ),
        );
        // An upgrade makes it a keyword of the card itself.
        expect(find.text(isUpgrade ? 'Taunt' : '+Taunt'), findsOneWidget);
        expect(
          find.text(
            "On this card's side, only cards with Taunt can be attacked.",
          ),
          findsOneWidget,
        );
      });
    }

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
      expect(_cardText('[Activate Main] Draw 1 card.'), findsOneWidget);
      expect(_cardText('Draw 1 card.'), findsOneWidget);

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

  group('showCardInspectorDialog with pictures', () {
    Future<void> open(
      WidgetTester tester,
      Size size, {
      Brightness brightness = .light,
      RealmFinish finish = .ink,
    }) {
      // The size of the surface alone is not what a MediaQuery says.
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      return pumpDialogTrigger(
        tester,
        size: size,
        brightness: brightness,
        finish: finish,
        onOpen: (context) => showCardInspectorDialog(
          context,
          definition: freeMainCard,
          words: const GameWords(),
          artBuilder: (_, _, fallback) => fallback,
          canActivateAbilities: true,
          onActivateAbility: (_) {},
        ),
      );
    }

    for (final (size, least) in const [
      (Size(1920, 1080), 550.0),
      (Size(1280, 800), 380.0),
      (Size(844, 390), 240.0),
    ]) {
      testWidgets('the card is large, beside its text, on $size', (
        tester,
      ) async {
        await open(tester, size);
        expect(tester.takeException(), isNull);
        final card = tester.getRect(find.byType(LargeCard));
        final tag = tester.getRect(_key('corsair_inspector_cost_tag'));
        expect(card.width, greaterThanOrEqualTo(least));
        expect(tag.left, greaterThan(card.right));
        if (size.height >= 800) {
          // All of it is in sight without scrolling.
          final close = tester.getRect(_key('corsair_inspector_close'));
          expect(card.bottom, lessThanOrEqualTo(close.top));
        }
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      });
    }

    for (final size in const [Size(390, 844), Size(280, 568)]) {
      testWidgets('the card is above its text on $size', (tester) async {
        await open(tester, size);
        expect(tester.takeException(), isNull);
        final card = tester.getRect(find.byType(LargeCard));
        final tag = tester.getRect(_key('corsair_inspector_cost_tag'));
        expect(card.left, greaterThanOrEqualTo(0));
        expect(card.right, lessThanOrEqualTo(size.width));
        expect(card.height / card.width, closeTo(88 / 63, 0.02));
        expect(tag.top, greaterThan(card.bottom));
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      });
    }

    for (final (brightness, finish) in [
      for (final finish in RealmFinish.values)
        for (final brightness in Brightness.values) (brightness, finish),
    ]) {
      testWidgets('the line below the name can be read: $finish, $brightness', (
        tester,
      ) async {
        await open(
          tester,
          const Size(1280, 800),
          brightness: brightness,
          finish: finish,
        );
        final line = find.textContaining(' · CHARACTER · ');
        final style = RealmStyle.of(tester.element(line));
        final color = tester.widget<Text>(line).style!.color!;
        final ground = style.isInk ? style.colors.night : style.colors.raised;
        final lights = [color.computeLuminance(), ground.computeLuminance()]
          ..sort();
        expect(
          (lights.last + 0.05) / (lights.first + 0.05),
          greaterThanOrEqualTo(4.5),
        );
      });
    }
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
        expect(
          find.descendant(
            of: find.byType(RealmButton),
            matching: find.text('Activate Main'),
          ),
          findsOneWidget,
        );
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
        expect(find.text('2 Characters · 1 Event'), findsOneWidget);

        // Newest card (t3 = rushCharCard) appears before oldest (t1 = otherCharCard).
        final newest = tester.getTopLeft(find.text(rushCharCard.name));
        final oldest = tester.getTopLeft(find.text(otherCharCard.name));
        expect(
          newest.dy < oldest.dy - 50 || newest.dx < oldest.dx,
          isTrue,
          reason: '$newest $oldest',
        );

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

  group('the filters of the trash', () {
    final catalog = buildStarterCatalog();
    final cards = [
      for (final (index, entry) in buildStarterDeck(.red).mainDeck.indexed)
        for (var i = 0; i < 2; i++)
          CardInstance(instanceId: 't${index}_$i', cardId: entry.cardId),
    ];
    int costOf(CardInstance card) => catalog.require(card.cardId).cost!;
    List<String> shown() => [
      for (final element
          in find
              .byWidgetPredicate(
                (widget) =>
                    widget.key.toString().contains('corsair_trash_card_'),
              )
              .evaluate())
        (element.widget.key! as ValueKey<String>).value.substring(19),
    ];
    Future<void> open(
      WidgetTester tester,
      Size size, {
      List<CardInstance>? of,
    }) {
      // What the dialog asks for its size.
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      return pumpDialogTrigger(
        tester,
        size: size,
        onOpen: (context) => showTrashViewerDialog(
          context,
          title: 'Your Trash',
          cards: of ?? cards,
          catalog: catalog,
        ),
      );
    }

    for (final size in const [
      Size(1920, 1080),
      Size(390, 844),
      Size(844, 390),
      Size(280, 653),
    ]) {
      testWidgets('leave the order, and stay in their place at $size', (
        tester,
      ) async {
        await open(tester, size);
        Future<void> tap(String key) async {
          await tester.ensureVisible(_key(key));
          await tester.pumpAndSettle();
          await tester.tap(_key(key));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await tap('corsair_trash_sort_cost');
        if (size.width < 1000) {
          expect(_key('corsair_trash_filter_cost_1'), findsNothing);
          await tap('corsair_trash_filters');
        } else {
          expect(_key('corsair_trash_filters'), findsNothing);
        }
        final chip = _key('corsair_trash_filter_cost_2');
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        final place = tester.getTopLeft(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        // A second click on the same spot takes it back, also in a page that is
        // scrolled down.
        expect(tester.getTopLeft(chip), place);
        final two = [
          for (final card in cards)
            if (costOf(card) == 2) card.instanceId,
        ];
        expect(two, isNotEmpty);
        expect(shown(), unorderedEquals(two));
        expect(
          find.text('Showing ${two.length} of ${cards.length} cards.'),
          findsOneWidget,
        );
        await tap('corsair_trash_filter_cost_1');
        final costs = [
          for (final id in shown())
            costOf(cards.firstWhere((card) => card.instanceId == id)),
        ];
        expect(costs.toSet(), {1, 2});
        expect(costs, [...costs]..sort());
        await tap('corsair_trash_clear_filters');
        expect(shown(), hasLength(cards.length));
        expect(_key('corsair_trash_clear_filters').hitTestable(), findsNothing);
      });
    }

    testWidgets('say so when no card fits', (tester) async {
      await open(tester, const Size(1920, 1080));
      final events = {
        for (final card in cards)
          if (catalog.require(card.cardId).type == .event) costOf(card),
      };
      final cost = cards.map(costOf).firstWhere((c) => !events.contains(c));
      final dialog = tester.getRect(_key('corsair_trash_close'));
      for (final name in ['type_${CardType.event.index}', 'cost_$cost']) {
        await tester.tap(_key('corsair_trash_filter_$name'));
        await tester.pumpAndSettle();
      }
      expect(shown(), isEmpty);
      // Without a row of cards, it is still as wide and as high.
      expect(tester.getRect(_key('corsair_trash_close')), dialog);
      expect(find.text('No card fits all of these filters.'), findsOneWidget);
    });

    testWidgets('are not there for cards that are all alike', (tester) async {
      await open(
        tester,
        const Size(390, 844),
        of: [
          for (var i = 0; i < 4; i++)
            CardInstance(instanceId: 's$i', cardId: cards.first.cardId),
        ],
      );
      expect(_key('corsair_trash_filters'), findsNothing);
    });
  });

  group('the width of the trash', () {
    for (final (count, inFirstRow) in [(4, 4), (7, 7), (10, 7)]) {
      testWidgets('$inFirstRow of $count cards are in the first row', (
        tester,
      ) async {
        await pumpDialogTrigger(
          tester,
          size: const Size(1920, 1080),
          onOpen: (context) => showTrashViewerDialog(
            context,
            title: 'Your Trash',
            cards: [
              for (var i = 0; i < count; i++)
                CardInstance(instanceId: 't$i', cardId: eventCard.id),
            ],
            catalog: defaultCatalog,
          ),
        );

        final tops = [
          for (var i = 0; i < count; i++)
            tester.getTopLeft(_key('corsair_trash_card_t$i')).dy,
        ];
        expect(tops.where((top) => top == tops.last), hasLength(inFirstRow));
        expect(tester.takeException(), isNull);
      });
    }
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
      expect(find.text('Give Mana to a card'), findsOneWidget);
      expect(find.text('Take all Mana from the pool'), findsOneWidget);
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
