import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

BoxDecoration _statPillDecoration(WidgetTester tester, String keyName) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(of: _key(keyName), matching: find.byType(DecoratedBox))
        .first,
  );
  return box.decoration as BoxDecoration;
}

Future<void> _pumpTile(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = .light,
  int seed = 0xFF6B2D5C,
  Size size = const Size(390, 844),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    RealmApp(
      title: 'Example Realm',
      branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
      brightness: brightness,
      home: RealmPage(child: Center(child: child)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final baseChar = CardDefinition(
    id: 'TEST-001',
    name: 'Example Scout',
    type: .character,
    colors: const {.blue},
    cost: 4,
    power: 5000,
    counter: 1000,
    keywords: const {.blocker},
  );

  final leader = CardDefinition(
    id: 'TEST-L01',
    name: 'Example Captain',
    type: .leader,
    colors: const {.red},
    life: 5,
    power: 5000,
  );

  final triggerTextEvent = CardDefinition(
    id: 'TEST-E01',
    name: 'Example Surge',
    type: .event,
    colors: const {.yellow},
    cost: 2,
    triggerText: '[Trigger] Draw 1 card.',
  );

  final triggerAbilityChar = CardDefinition(
    id: 'TEST-002',
    name: 'Example Oracle',
    type: .character,
    colors: const {.purple},
    cost: 3,
    power: 4000,
    abilities: const [
      CardAbility(
        id: 'test_002_trigger',
        trigger: .lifeTrigger,
        effects: [DrawCardsEffect(1)],
      ),
    ],
  );

  testWidgets(
    'shows unmodified, lowered, and raised cost pills and keeps Leader life pill',
    (tester) async {
      final colors = RealmColors.of(const Color(0xFF6B2D5C), .light);

      // Unmodified cost.
      await _pumpTile(
        tester,
        BoardCardTile(definition: baseChar, words: const GameWords()),
      );
      expect(_key('corsair_tile_cost_pill'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('↓'), findsNothing);
      expect(find.text('↑'), findsNothing);
      expect(
        _statPillDecoration(tester, 'corsair_tile_cost_pill').color,
        colors.sunken,
      );

      // Lowered cost.
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: baseChar,
          words: const GameWords(),
          effectiveCost: 2,
        ),
      );
      expect(find.text('2'), findsOneWidget);
      expect(find.text('↓'), findsOneWidget);
      expect(
        _statPillDecoration(tester, 'corsair_tile_cost_pill').color,
        colors.leafSoft,
      );

      // Raised cost.
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: baseChar,
          words: const GameWords(),
          effectiveCost: 6,
        ),
      );
      expect(find.text('6'), findsOneWidget);
      expect(find.text('↑'), findsOneWidget);
      expect(
        _statPillDecoration(tester, 'corsair_tile_cost_pill').color,
        colors.emberSoft,
      );

      // Leader ignores effectiveCost and shows life pill.
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: leader,
          words: const GameWords(),
          effectiveCost: 2,
        ),
      );
      expect(_key('corsair_tile_life_pill'), findsOneWidget);
      expect(find.text('L5'), findsOneWidget);
      expect(_key('corsair_tile_cost_pill'), findsNothing);
    },
  );

  testWidgets(
    'shows unmodified, buffed, and debuffed power display with delta pill',
    (tester) async {
      final colors = RealmColors.of(const Color(0xFF6B2D5C), .light);

      // Unmodified power renders plain text, no power pill.
      await _pumpTile(
        tester,
        BoardCardTile(definition: baseChar, words: const GameWords()),
      );
      expect(_key('corsair_tile_power_pill'), findsNothing);
      expect(find.text('5000'), findsOneWidget);

      // Buffed power.
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: baseChar,
          words: const GameWords(),
          effectivePower: 7000,
        ),
      );
      expect(_key('corsair_tile_power_pill'), findsOneWidget);
      expect(find.text('7000'), findsOneWidget);
      expect(find.text('↑'), findsOneWidget);
      expect(
        _statPillDecoration(tester, 'corsair_tile_power_pill').color,
        colors.leafSoft,
      );

      // Debuffed power.
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: baseChar,
          words: const GameWords(),
          effectivePower: 3000,
        ),
      );
      expect(_key('corsair_tile_power_pill'), findsOneWidget);
      expect(find.text('3000'), findsOneWidget);
      expect(find.text('↓'), findsOneWidget);
      expect(
        _statPillDecoration(tester, 'corsair_tile_power_pill').color,
        colors.dangerSoft,
      );
    },
  );

  testWidgets(
    'prioritizes Rested over counter when rested and formats non-thousand counters',
    (tester) async {
      final restedWithCounter = CardInstance(
        instanceId: 'c_rst',
        cardId: baseChar.id,
        rested: true,
      );
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: baseChar,
          words: const GameWords(),
          instance: restedWithCounter,
        ),
      );
      expect(_key('corsair_tile_rested_pill'), findsOneWidget);
      expect(find.text('Rested'), findsOneWidget);
      expect(_key('corsair_tile_counter_pill'), findsNothing);
      expect(find.text('+1k'), findsNothing);

      for (final (counter, expected) in const [
        (1000, '+1k'),
        (2000, '+2k'),
        (500, '+500'),
        (1500, '+1500'),
      ]) {
        final def = CardDefinition(
          id: 'TEST-C$counter',
          name: 'Example Counter',
          type: .character,
          colors: const {.green},
          cost: 2,
          power: 2000,
          counter: counter,
        );
        await _pumpTile(
          tester,
          BoardCardTile(definition: def, words: const GameWords()),
        );
        expect(_key('corsair_tile_counter_pill'), findsOneWidget);
        expect(find.text(expected), findsOneWidget);
      }
    },
  );

  testWidgets(
    'shows TRG badge for non-rested counter-0 trigger cards and respects precedence',
    (tester) async {
      final colors = RealmColors.of(const Color(0xFF6B2D5C), .light);

      // Trigger from triggerText, unselected.
      await _pumpTile(
        tester,
        BoardCardTile(definition: triggerTextEvent, words: const GameWords()),
      );
      expect(_key('corsair_tile_trigger_pill'), findsOneWidget);
      expect(find.text('TRG'), findsOneWidget);
      expect(
        _statPillDecoration(tester, 'corsair_tile_trigger_pill').color,
        colors.brandSoft,
      );

      // Trigger from lifeTrigger ability, selected.
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: triggerAbilityChar,
          words: const GameWords(),
          selected: true,
        ),
      );
      expect(_key('corsair_tile_trigger_pill'), findsOneWidget);
      expect(find.text('TRG'), findsOneWidget);
      expect(
        _statPillDecoration(tester, 'corsair_tile_trigger_pill').color,
        colors.surface,
      );

      // Rested trigger card shows Rested instead of TRG.
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: triggerAbilityChar,
          words: const GameWords(),
          instance: CardInstance(
            instanceId: 'c_trig_rst',
            cardId: triggerAbilityChar.id,
            rested: true,
          ),
        ),
      );
      expect(_key('corsair_tile_rested_pill'), findsOneWidget);
      expect(_key('corsair_tile_trigger_pill'), findsNothing);

      // Trigger card with counter > 0 shows counter instead of TRG.
      final trigWithCounter = CardDefinition(
        id: 'TEST-TC1',
        name: 'Example Guard',
        type: .character,
        colors: const {.yellow},
        cost: 2,
        power: 3000,
        counter: 1000,
        triggerText: '[Trigger] Draw 1 card.',
      );
      await _pumpTile(
        tester,
        BoardCardTile(definition: trigWithCounter, words: const GameWords()),
      );
      expect(_key('corsair_tile_counter_pill'), findsOneWidget);
      expect(_key('corsair_tile_trigger_pill'), findsNothing);
    },
  );

  testWidgets(
    'reports enriched semantics for deltas, trigger, battle, resourceLabel, and selected state',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final richDef = CardDefinition(
          id: 'TEST-SEM',
          name: 'Example Sentinel',
          type: .character,
          colors: const {.blue},
          cost: 4,
          power: 5000,
          counter: 1000,
          keywords: const {.blocker},
          triggerText: '[Trigger] Draw 1 card.',
        );
        final instance = CardInstance(
          instanceId: 'c_sem',
          cardId: richDef.id,
          rested: true,
          attachedEnergy: 2,
        );

        await _pumpTile(
          tester,
          BoardCardTile(
            definition: richDef,
            words: const GameWords(energy: 'Mana'),
            instance: instance,
            effectiveCost: 2,
            effectivePower: 7000,
            grantedKeywords: const {.blocker, .rush},
            selected: true,
            inBattle: true,
            onTap: () {},
            onInspect: () {},
          ),
        );
        expect(
          tester.getSemantics(
            find.bySemanticsLabel(RegExp('Example Sentinel')),
          ),
          isSemantics(
            label:
                'Example Sentinel (TEST-SEM), character, cost 2 (base 4), '
                'power 7000 (base 5000), +2 Mana, counter 1000, trigger, '
                'Blocker, granted Rush, rested, in battle',
            isButton: true,
            hasSelectedState: true,
            isSelected: true,
            hasTapAction: true,
            hasLongPressAction: true,
          ),
        );

        await _pumpTile(
          tester,
          BoardCardTile(
            definition: baseChar,
            words: const GameWords(),
            // Default selected: false keeps hasSelectedState false.
            onTap: () {},
          ),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(RegExp('Example Scout'))),
          isSemantics(
            label:
                'Example Scout (TEST-001), character, cost 4, power 5000, '
                'counter 1000, Blocker',
            isButton: true,
            hasSelectedState: false,
            hasTapAction: true,
          ),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'fires onTap and onInspect callbacks and renders non-interactive tiles cleanly',
    (tester) async {
      var tapped = 0;
      var inspected = 0;

      await _pumpTile(
        tester,
        BoardCardTile(
          definition: baseChar,
          words: const GameWords(),
          onTap: () => tapped++,
          onInspect: () => inspected++,
        ),
      );
      await tester.tap(find.byType(BoardCardTile));
      await tester.pumpAndSettle();
      expect(tapped, 1);

      await tester.longPress(find.byType(BoardCardTile));
      await tester.pumpAndSettle();
      expect(inspected, 1);

      await _pumpTile(
        tester,
        BoardCardTile(definition: baseChar, words: const GameWords()),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('compact worst-case tile renders without overflow', (
    tester,
  ) async {
    final worstCase = CardDefinition(
      id: 'TEST-MAX-001',
      name: 'Example Extremely Long Vanguard Card Name',
      type: .character,
      colors: const {.red, .black},
      cost: 8,
      power: 9000,
      counter: 1500,
      keywords: const {.blocker, .rush, .evasive},
    );
    await _pumpTile(
      tester,
      BoardCardTile(
        definition: worstCase,
        words: const GameWords(),
        instance: CardInstance(
          instanceId: 'c_max',
          cardId: worstCase.id,
          rested: true,
          attachedEnergy: 10,
        ),
        effectiveCost: 5,
        effectivePower: 12000,
        grantedKeywords: const {.doubleAttack, .banish, .steadfast},
        compact: true,
        selected: true,
        inBattle: true,
        onTap: () {},
        onInspect: () {},
      ),
    );
    expect(tester.takeException(), isNull);
    expect(_key('corsair_tile_cost_pill'), findsOneWidget);
    expect(_key('corsair_tile_rested_pill'), findsOneWidget);
    expect(_key('corsair_tile_power_pill'), findsOneWidget);
    expect(find.text('12000'), findsOneWidget);
    expect(find.text('+10'), findsOneWidget);
  });

  testWidgets('the strip in the colors of the card can be seen', (
    tester,
  ) async {
    final twoColors = CardDefinition(
      id: 'TEST-DUO',
      name: 'Example Pair',
      type: .character,
      colors: const {.red, .blue},
      cost: 1,
    );
    await _pumpTile(
      tester,
      BoardCardTile(definition: twoColors, words: const GameWords()),
    );
    for (final color in twoColors.colors) {
      final part = find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox &&
            widget.color == cardColorAccent(color, .light),
      );
      expect(tester.getSize(part), const Size(57, 5));
    }
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets('meets accessibility guidelines in ${brightness.name} '
        'seed=0x${seed.toRadixString(16)} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _pumpTile(
          tester,
          SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                BoardCardTile(
                  definition: triggerTextEvent,
                  words: const GameWords(),
                  selected: true,
                  onTap: () {},
                  onInspect: () {},
                ),
                BoardCardTile(
                  definition: baseChar,
                  words: const GameWords(),
                  effectiveCost: 2,
                  effectivePower: 7000,
                  grantedKeywords: const {.rush},
                  onTap: () {},
                ),
                BoardCardTile(
                  definition: baseChar,
                  words: const GameWords(),
                  effectiveCost: 6,
                  effectivePower: 3000,
                  onTap: () {},
                ),
                BoardCardTile(
                  definition: baseChar,
                  words: const GameWords(),
                  instance: CardInstance(
                    instanceId: 'c_a11y_rst',
                    cardId: baseChar.id,
                    rested: true,
                    attachedEnergy: 1,
                  ),
                  onTap: () {},
                ),
                BoardCardTile(
                  definition: triggerAbilityChar,
                  words: const GameWords(),
                  onTap: () {},
                ),
                BoardCardTile(
                  definition: leader,
                  words: const GameWords(),
                  onTap: () {},
                ),
                const CardBackTile(width: 48, height: 64, label: '5'),
              ],
            ),
          ),
          brightness: brightness,
          seed: seed,
          size: size,
        );

        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        semantics.dispose();
      }
    });
  }
}
