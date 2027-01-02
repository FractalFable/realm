import 'dart:typed_data';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_ground.dart';
import 'package:corsair_table/src/ui/coach.dart';
import 'package:corsair_table/src/ui/color_wheel.dart';
import 'package:corsair_table/src/ui/table_zones.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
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

  for (final brightness in Brightness.values) {
    for (final seed in [0xFF6B2D5C, 0xFF1F7A4D]) {
      testWidgets('a cost that is too high is red ($brightness, $seed)', (
        tester,
      ) async {
        Future<void> show({int? cost, bool lacksEnergy = false}) => _pumpTile(
          tester,
          BoardCardTile(
            definition: baseChar,
            words: const GameWords(),
            artBuilder: (_, _, _) => const SizedBox.expand(),
            effectiveCost: cost,
            dimmed: true,
            lacksEnergy: lacksEnergy,
          ),
          brightness: brightness,
          seed: seed,
        );
        await show();
        expect(_key('corsair_tile_dimmed'), findsOneWidget);
        // One that can be paid has the usual color.
        expect(
          _statPillDecoration(tester, 'corsair_tile_cost_pill').color,
          RealmColors.of(Color(seed), brightness).surface,
        );
        expect(
          find.bySemanticsLabel(RegExp('not playable now')),
          findsOneWidget,
        );

        // Also where the cost is lower than what is printed.
        for (final (cost, text) in [(4, '4'), (3, '3')]) {
          await show(cost: cost, lacksEnergy: true);
          expect(find.text(text), findsOneWidget);
          expect(find.text('↓'), cost < 4 ? findsOneWidget : findsNothing);
          expect(
            _statPillDecoration(tester, 'corsair_tile_cost_pill').color,
            const Color(0xFF2B2224),
          );
          expect(
            tester.widget<Text>(find.text(text)).style!.color,
            const Color(0xFFFF9D94),
          );
        }
      });
    }
  }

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
        colors.surface,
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
        colors.dangerSoft,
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
    'a card in the hand has its counter on it, and one in play has not',
    (tester) async {
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: baseChar,
          words: const GameWords(),
          inPlay: true,
          instance: CardInstance(
            instanceId: 'c_rst',
            cardId: baseChar.id,
            rested: true,
          ),
        ),
      );
      expect(_key('corsair_tile_rested'), findsOneWidget);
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

  testWidgets('shows a TRG badge for cards with a trigger in the hand', (
    tester,
  ) async {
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

    // Trigger from lifeTrigger ability.
    await _pumpTile(
      tester,
      BoardCardTile(definition: triggerAbilityChar, words: const GameWords()),
    );
    expect(_key('corsair_tile_trigger_pill'), findsOneWidget);

    // In play, it does not count any more.
    await _pumpTile(
      tester,
      BoardCardTile(
        definition: triggerAbilityChar,
        words: const GameWords(),
        inPlay: true,
      ),
    );
    expect(_key('corsair_tile_trigger_pill'), findsNothing);

    // With a counter, it has both.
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
    expect(_key('corsair_tile_trigger_pill'), findsOneWidget);
  });

  testWidgets('only what is not on the card itself has a label', (
    tester,
  ) async {
    const words = GameWords();
    CardDefinition rock({required bool always}) => CardDefinition(
      id: 'TEST-ROCK',
      name: 'Example Rock',
      type: .character,
      colors: const {.black},
      cost: 5,
      power: 5000,
      effectText: 'Effects of the opponent cannot remove this card.',
      abilities: [
        CardAbility(
          id: 'always',
          trigger: .continuous,
          conditions: [if (!always) const OpponentTurnCondition()],
          effects: const [
            GrantKeywordEffect(
              target: TargetFilter(
                zone: .character,
                owner: .self,
                onlySelf: true,
              ),
              keyword: .effectProof,
              duration: .continuous,
            ),
          ],
        ),
      ],
    );
    final label = find.text('+${words.keyword(.effectProof)}'.toUpperCase());
    for (final always in [true, false]) {
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: rock(always: always),
          words: words,
          instance: CardInstance(instanceId: 'c', cardId: 'TEST-ROCK'),
          grantedKeywords: const {.effectProof},
          onTap: () {},
        ),
      );
      expect(label, always ? findsNothing : findsOneWidget);
    }
  });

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
    expect(_key('corsair_tile_rested'), findsOneWidget);
    expect(_key('corsair_tile_power_pill'), findsOneWidget);
    expect(find.text('12000'), findsOneWidget);
    expect(find.text('+10'), findsOneWidget);
  });

  testWidgets('the cost and the power are on every card at all times', (
    tester,
  ) async {
    CardDefinition other(CardType type, {int? cost, int? power}) =>
        CardDefinition(
          id: 'TEST-${type.name}',
          name: 'Example Other',
          type: type,
          colors: const {.red},
          cost: cost,
          power: power,
        );
    Widget picture(BuildContext _, CardDefinition _, Widget _) =>
        const SizedBox.expand();
    final cards = [
      (other(.character, cost: 4, power: 5000), ['4', '5000']),
      (leader, ['${leader.power}']),
      (other(.event, cost: 0), ['0']),
      (other(.stage, cost: 3), ['3']),
    ];
    for (final (card, numbers) in cards) {
      void expectNumbers(String where) => expect(
        tester.widgetList<Text>(find.byType(Text)).map((text) => text.data),
        numbers,
        reason: '${card.type.name} $where',
      );
      // Whatever can be done with it.
      for (final inPlay in [true, false]) {
        for (final (highlighted, dimmed) in [
          (false, false),
          (true, false),
          (false, true),
        ]) {
          await _pumpTile(
            tester,
            BoardCardTile(
              definition: card,
              words: const GameWords(),
              artBuilder: picture,
              inPlay: inPlay,
              highlighted: highlighted,
              dimmed: dimmed,
              cue: .play,
            ),
          );
          expectNumbers('inPlay: $inPlay, $highlighted, $dimmed');
        }
      }
      await _pumpTile(
        tester,
        LargeCard(
          definition: card,
          words: const GameWords(),
          width: 240,
          artBuilder: picture,
        ),
      );
      expectNumbers('large');
      // On top of the trash, and in Life that is face up.
      await _pumpTile(
        tester,
        CardArtScope(
          builder: picture,
          child: SizedBox(
            width: 60,
            height: 84,
            child: CardFace(card: card, isMine: true, words: const GameWords()),
          ),
        ),
      );
      expectNumbers('small');
    }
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

  testWidgets('what is granted or changed is below the printed cost', (
    tester,
  ) async {
    await _pumpTile(
      tester,
      BoardCardTile(
        definition: baseChar,
        words: const GameWords(),
        counter: 2000,
        grantedKeywords: const {.rush},
      ),
    );
    final cost = tester.getRect(_key('corsair_tile_cost_pill'));
    for (final key in [
      'corsair_tile_changed_counter_pill',
      'corsair_granted_keyword_rush',
    ]) {
      expect(tester.getRect(_key(key)).overlaps(cost), isFalse, reason: key);
    }
    // The new counter is there once.
    expect(_key('corsair_tile_counter_pill'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    for (final seed in const [0xFF6B2D5C, 0xFF0B6E4F]) {
      testWidgets('stands out below the mouse pointer in ${brightness.name} '
          'with $seed', (tester) async {
        final ring = _key('corsair_tile_pointer_ring');
        final card = _key('card');
        await _pumpTile(
          tester,
          BoardCardTile(
            key: const ValueKey('card'),
            definition: baseChar,
            words: const GameWords(),
            highlighted: true,
            cue: .play,
            onTap: () {},
          ),
          brightness: brightness,
          seed: seed,
        );
        CardGroundPainter glow() =>
            tester
                    .widget<CustomPaint>(
                      find.descendant(
                        of: card,
                        matching: find.byWidgetPredicate(
                          (widget) =>
                              widget is CustomPaint &&
                              widget.painter is CardGroundPainter,
                        ),
                      ),
                    )
                    .painter!
                as CardGroundPainter;
        final before = glow();
        expect(before.isBright, isTrue);
        expect(before.pointed, isNull);
        expect(ring, findsNothing);
        final mouse = await tester.createGesture(kind: .mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(card));
        await tester.pump();
        expect(ring, findsOneWidget);
        expect(glow().pointed, isNotNull);
        expect(glow().shouldRepaint(before), isTrue);
        // The border that says that it can be played stays free.
        expect(tester.widget<Padding>(ring).padding, const EdgeInsets.all(3));
        await mouse.moveTo(Offset.zero);
        await tester.pump();
        expect(ring, findsNothing);
        expect(glow().shouldRepaint(before), isFalse);
      });
    }
  }

  testWidgets('a picture itself is gray while its card cannot be played', (
    tester,
  ) async {
    Color? tint;
    Future<void> show({required bool dimmed, bool hasPicture = true}) =>
        _pumpTile(
          tester,
          BoardCardTile(
            definition: baseChar,
            words: const GameWords(),
            artBuilder: (context, _, fallback) {
              tint = CardArtTint.maybeOf(context);
              return hasPicture ? const _Picture() : fallback;
            },
            dimmed: dimmed,
          ),
        );
    Iterable<DecoratedBox> blends() => tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .where(
          (box) => switch (box.decoration) {
            BoxDecoration(:final backgroundBlendMode) =>
              backgroundBlendMode != null,
            _ => false,
          },
        );

    await show(dimmed: false);
    expect(tint, isNull);
    final picture = tester.state(find.byType(_Picture));
    await show(dimmed: true);
    expect(tint, CardArtTint.gray);
    // Nothing lies on it that a browser would have to mix with it.
    expect(blends(), isEmpty);
    // A picture that starts again would be gone for a moment.
    expect(tester.state(find.byType(_Picture)), same(picture));

    // A drawing cannot be tinted.
    await show(dimmed: true, hasPicture: false);
    expect(blends(), hasLength(1));
    await show(dimmed: false, hasPicture: false);
    expect(blends(), isEmpty);
  });

  testWidgets('a card that does nothing has no ring', (tester) async {
    await _pumpTile(
      tester,
      BoardCardTile(
        key: const ValueKey('card'),
        definition: baseChar,
        words: const GameWords(),
      ),
    );
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(_key('card')));
    await tester.pump();
    expect(_key('corsair_tile_pointer_ring'), findsNothing);
  });

  testWidgets('names a printed Blocker on the board while it has it', (
    tester,
  ) async {
    final label = _key('corsair_printed_blocker');
    final given = _key('corsair_granted_keyword_blocker');
    final plain = CardDefinition(
      id: 'TEST-002',
      name: 'Example Cook',
      type: .character,
      colors: const {.blue},
      cost: 4,
      power: 5000,
    );
    Future<void> show(
      CardDefinition card, {
      Set<CardKeyword> granted = const {},
      bool inPlay = true,
      bool rested = false,
    }) => _pumpTile(
      tester,
      BoardCardTile(
        definition: card,
        words: const GameWords(),
        width: 100,
        inPlay: inPlay,
        instance: CardInstance(
          instanceId: 'i',
          cardId: card.id,
          rested: rested,
        ),
        grantedKeywords: granted,
        isBlocker: !rested,
      ),
    );

    await show(baseChar);
    expect(label, findsOneWidget);
    expect(
      find.descendant(of: label, matching: find.text('BLOCKER')),
      findsOneWidget,
    );
    // It still has it, and only cannot use it now.
    await show(baseChar, rested: true);
    expect(label, findsOneWidget);
    // Given once more, it is nothing new.
    await show(baseChar, granted: {.blocker});
    expect(label, findsOneWidget);
    expect(given, findsNothing);

    await show(baseChar, granted: {.silenced});
    expect(label, findsNothing);
    expect(find.bySemanticsLabel(RegExp('Blocker')), findsNothing);
    await show(baseChar, granted: {.silenced, .blocker});
    expect(label, findsOneWidget);
    // These only stop it from blocking, and have labels of their own.
    for (final keyword in const <CardKeyword>[.cannotBlock, .cannotBeRested]) {
      await show(baseChar, granted: {keyword});
      expect(label, findsOneWidget);
      expect(_key('corsair_granted_keyword_${keyword.name}'), findsOneWidget);
    }
    await show(baseChar, inPlay: false);
    expect(label, findsNothing);

    await show(plain);
    expect(label, findsNothing);
    await show(plain, granted: {.blocker});
    expect(label, findsNothing);
    expect(find.text('+BLOCKER'), findsOneWidget);
    // From an upgrade, as in a voyage.
    final upgraded = upgradedCard(plain, [
      standardUpgrades.firstWhere((upgrade) => upgrade.id == 'blocker'),
    ]);
    await show(upgraded);
    expect(label, findsNothing);
    expect(given, findsOneWidget);
    await show(upgraded, granted: {.silenced});
    expect(given, findsNothing);
  });

  testWidgets('names a printed Double Attack on the board while it has it', (
    tester,
  ) async {
    final label = _key('corsair_printed_doubleAttack');
    final given = _key('corsair_granted_keyword_doubleAttack');
    CardDefinition card(CardType type, Set<CardKeyword> keywords) =>
        CardDefinition(
          id: 'TEST-003',
          name: 'Example Captain',
          type: type,
          colors: const {.blue},
          cost: type == .leader ? null : 4,
          life: type == .leader ? 5 : null,
          power: 5000,
          keywords: keywords,
        );
    Future<void> show(
      CardDefinition card, {
      Set<CardKeyword> granted = const {},
      bool inPlay = true,
      bool rested = false,
      double width = 100,
    }) => _pumpTile(
      tester,
      BoardCardTile(
        definition: card,
        words: const GameWords(),
        width: width,
        inPlay: inPlay,
        instance: CardInstance(
          instanceId: 'i',
          cardId: card.id,
          rested: rested,
        ),
        grantedKeywords: granted,
      ),
    );

    for (final type in const <CardType>[.leader, .character]) {
      final printed = card(type, const {.doubleAttack});
      for (final rested in [false, true]) {
        await show(printed, rested: rested);
        expect(
          find.descendant(of: label, matching: find.text('DOUBLE ATTACK')),
          findsOneWidget,
        );
      }
      // Given once more, it is nothing new.
      await show(printed, granted: {.doubleAttack});
      expect(label, findsOneWidget);
      expect(given, findsNothing);
      await show(printed, granted: {.silenced});
      expect(label, findsNothing);
      await show(printed, inPlay: false);
      expect(label, findsNothing);

      final plain = card(type, const {});
      await show(plain);
      expect(label, findsNothing);
      await show(plain, granted: {.doubleAttack});
      expect(label, findsNothing);
      expect(find.text('+DOUBLE ATTACK'), findsOneWidget);
    }

    // Both labels of a card with both, one below the other.
    for (final width in [48.0, 66.0, 100.0, 194.0]) {
      await show(
        card(.character, const {.blocker, .doubleAttack}),
        width: width,
      );
      expect(tester.takeException(), isNull);
      final tile = tester.getRect(find.byType(BoardCardTile));
      final blocker = tester.getRect(_key('corsair_printed_blocker'));
      final attack = tester.getRect(label);
      expect(attack.deflate(1).overlaps(blocker), isFalse);
      expect(tile.expandToInclude(attack), tile);
    }
  });

  testWidgets('has a shield if the player wants it, at every size', (
    tester,
  ) async {
    BoardCardTile tile({
      required double width,
      bool isBlocker = true,
      bool isAsked = false,
    }) => BoardCardTile(
      definition: baseChar,
      words: const GameWords(),
      width: width,
      inPlay: true,
      // As much as there can be on a card.
      instance: CardInstance(
        instanceId: 'i',
        cardId: 'TEST-001',
        attachedEnergy: 12,
      ),
      effectivePower: 17000,
      grantedKeywords: const {.rush, .banish, .doubleAttack},
      isBlocker: isBlocker,
      highlighted: isAsked,
      cue: .block,
      onTap: () {},
    );
    Widget withShield(Widget child) {
      final looks = PlayerLooks(MemoryAppStorage())
        ..look = const PlayerLook(showsBlockSign: true);
      addTearDown(looks.dispose);
      return LookScope(looks: looks, child: child);
    }

    for (final width in [48.0, 66.0, 100.0, 194.0]) {
      await _pumpTile(tester, withShield(tile(width: width)));
      expect(tester.takeException(), isNull);
      final shield = tester.getRect(_key('corsair_tile_shield'));
      final card = tester.getRect(find.byType(BoardCardTile));
      expect(shield.width, greaterThanOrEqualTo(18));
      for (final sign in [
        'corsair_tile_energy_pill',
        'corsair_tile_power_pill',
        'corsair_printed_blocker',
        for (final name in ['rush', 'banish', 'doubleAttack'])
          'corsair_granted_keyword_$name',
      ]) {
        expect(tester.getRect(_key(sign)).deflate(1).overlaps(shield), isFalse);
      }
      expect(card.expandToInclude(shield), card);
      expect(find.bySemanticsLabel(RegExp('can block')), findsOneWidget);
    }
    // What is printed is no reason for one.
    await _pumpTile(tester, withShield(tile(width: 100, isBlocker: false)));
    expect(_key('corsair_tile_shield'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('can block')), findsNothing);
    // The large sign of the question says the same.
    await _pumpTile(tester, withShield(tile(width: 100, isAsked: true)));
    expect(_key('corsair_tile_shield'), findsNothing);
    expect(_key('corsair_tile_cue'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('can block')), findsOneWidget);

    // As the app comes, the label of the card is enough, also in the question.
    for (final isAsked in const [false, true]) {
      await _pumpTile(tester, tile(width: 100, isAsked: isAsked));
      expect(_key('corsair_tile_shield'), findsNothing);
      expect(_key('corsair_tile_cue'), findsNothing);
      expect(_key('corsair_printed_blocker'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('can block')), findsOneWidget);
    }
  });

  testWidgets('covers the printed cost and power at every size', (
    tester,
  ) async {
    const words = GameWords();
    for (final width in [48.0, 66.0, 85.0, 114.0, 194.0, 480.0]) {
      for (final child in [
        LargeCard(
          definition: baseChar,
          words: words,
          width: width,
          cost: 3,
          power: 6000,
        ),
        BoardCardTile(
          definition: baseChar,
          words: words,
          width: width,
          effectiveCost: 3,
          effectivePower: 6000,
        ),
      ]) {
        await _pumpTile(tester, child, size: const Size(600, 844));
        final card = tester.getRect(find.byWidget(child));
        // Where a printed card has them, as parts of its width.
        Rect printed(double left, double top, double right, double bottom) =>
            Rect.fromLTRB(
              card.left + width * left,
              card.top + width * top,
              card.left + width * right,
              card.top + width * bottom,
            );
        for (final (sign, number) in [
          ('corsair_tile_cost_pill', printed(0.05, 0.05, 0.13, 0.13)),
          ('corsair_tile_power_pill', printed(0.67, 0.03, 0.86, 0.11)),
        ]) {
          final pill = tester.getRect(_key(sign));
          expect(
            pill.expandToInclude(number),
            pill,
            reason: '$sign on ${child.runtimeType} at $width',
          );
        }
      }
    }
  });

  group('a card that counts as a Counter', () {
    WaitingRing ring(WidgetTester tester) =>
        tester.widget<WaitingRing>(find.byType(WaitingRing));

    BoardCardTile inHand({
      double width = 114,
      CardDefinition? definition,
      int? counter,
      CardCue cue = .counter,
      bool isUsedAtOnce = true,
      bool isIdea = false,
      bool isSelected = false,
      bool isMarked = false,
      VoidCallback? onTap,
    }) => BoardCardTile(
      definition: definition ?? baseChar,
      words: const GameWords(counter: 'Defense'),
      width: width,
      counter: counter,
      cue: cue,
      highlighted: true,
      isUsedAtOnce: isUsedAtOnce,
      isIdea: isIdea,
      selected: isSelected,
      effectiveCost: isMarked ? 9 : null,
      effectivePower: isMarked ? 12000 : null,
      grantedKeywords: isMarked ? const {.rush, .banish} : const {},
      onTap: onTap,
    );

    /// With the Counter at the left edge of a card.
    Widget atEdge(Widget child) {
      final looks = PlayerLooks(MemoryAppStorage())
        ..look = const PlayerLook().withSign(.edge);
      addTearDown(looks.dispose);
      return LookScope(looks: looks, child: child);
    }

    testWidgets('has its mark beside all else, at every size', (tester) async {
      for (final brightness in Brightness.values) {
        for (final width in [48.0, 66.0, 114.0, 194.0]) {
          await _pumpTile(
            tester,
            atEdge(
              inHand(
                width: width,
                counter: 3000,
                isMarked: true,
                isIdea: true,
                onTap: () {},
              ),
            ),
            brightness: brightness,
            seed: brightness == .dark ? 0xFF0B6E4F : 0xFF6B2D5C,
          );
          expect(tester.takeException(), isNull);
          final card = tester.getRect(find.byType(BoardCardTile));
          final mark = tester.getRect(_key('corsair_tile_counter_mark'));
          // The printed text begins below it.
          expect(mark.bottom, lessThanOrEqualTo(card.top + card.height * 0.61));
          for (final sign in [
            'corsair_tile_cost_pill',
            'corsair_tile_power_pill',
            'corsair_granted_keyword_rush',
            'corsair_granted_keyword_banish',
          ]) {
            expect(
              tester.getRect(_key(sign)).deflate(1).overlaps(mark),
              isFalse,
              reason: '$sign at $width',
            );
          }
          // It says what counts now, and nothing says it again.
          expect(find.text('+3000'), findsOneWidget);
          expect(_key('corsair_tile_changed_counter_pill'), findsNothing);
          expect(_key('corsair_tile_cue'), findsNothing);
          expect(
            find.text('DEFENSE'),
            width > 150 ? findsOneWidget : findsNothing,
          );
          // The coach is above the border.
          expect(
            find.ancestor(
              of: find.byType(WaitingRing),
              matching: find.byType(CoachMark),
            ),
            findsOneWidget,
          );
        }
      }
    });

    testWidgets('says only the word if it adds nothing', (tester) async {
      for (final width in [48.0, 114.0, 194.0]) {
        await _pumpTile(
          tester,
          atEdge(
            inHand(width: width, definition: triggerTextEvent, onTap: () {}),
          ),
        );
        expect(tester.takeException(), isNull);
        final mark = _key('corsair_tile_counter_mark');
        expect(mark, findsOneWidget);
        expect(
          find.descendant(of: mark, matching: find.textContaining('+')),
          findsNothing,
        );
        expect(find.text('DEFENSE'), width > 60 ? findsOne : findsNothing);
      }
    });

    testWidgets('warns only if one tap uses it', (tester) async {
      final handle = tester.ensureSemantics();
      final warning = find.bySemanticsLabel(RegExp('a tap uses it at once'));
      await _pumpTile(tester, inHand(onTap: () {}));
      expect(ring(tester).isOn, isTrue);
      expect(ring(tester).place, BorderPlace.counter);
      expect(ring(tester).color, CounterMark.bright);
      expect(warning, findsOneWidget);
      // All of a beat is painted.
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);

      for (final (tile, hasMark) in [
        // The first tap only chooses it.
        (inHand(isUsedAtOnce: false, onTap: () {}), true),
        // Nothing can be tapped, as in a replay.
        (inHand(), true),
        // It is played, which is no surprise.
        (inHand(cue: .play, onTap: () {}), false),
        (inHand(cue: .target, onTap: () {}), false),
        (inHand(isSelected: true, onTap: () {}), false),
      ]) {
        await _pumpTile(tester, tile);
        expect(ring(tester).isOn, isFalse);
        expect(ring(tester).place, isNot(BorderPlace.counter));
        expect(warning, findsNothing);
        expect(
          _key('corsair_tile_counter_mark'),
          hasMark ? findsOneWidget : findsNothing,
        );
      }
      handle.dispose();
    });

    testWidgets('can be tapped on its mark', (tester) async {
      var taps = 0;
      await _pumpTile(tester, inHand(onTap: () => taps++));
      await tester.tapAt(tester.getCenter(_key('corsair_tile_counter_mark')));
      expect(taps, 1);
    });

    testWidgets('is red without motion, too', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _pumpTile(tester, inHand(onTap: () {}));
      expect(ring(tester).isOn, isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(seconds: 3));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('a card of a voyage', () {
    Widget picture(BuildContext _, CardDefinition _, Widget _) =>
        const SizedBox.expand();
    BoardCardTile inHand(CardDefinition card, {int? cost}) => BoardCardTile(
      definition: card,
      words: const GameWords(),
      artBuilder: picture,
      effectiveCost: cost,
    );
    CardUpgrade standard(String id) =>
        standardUpgrades.firstWhere((upgrade) => upgrade.id == id);
    final better = upgradedCard(baseChar, [
      standard('cost'),
      standard('power'),
      standard('counter'),
      standard('rush'),
      standard('draw'),
    ]);

    testWidgets('shows in the hand what its upgrades changed', (tester) async {
      await _pumpTile(tester, inHand(better));
      Finder within(String key, String text) =>
          find.descendant(of: _key(key), matching: find.text(text));
      expect(within('corsair_tile_cost_pill', '3'), findsOneWidget);
      expect(within('corsair_tile_cost_pill', '↓'), findsOneWidget);
      expect(within('corsair_tile_power_pill', '6000'), findsOneWidget);
      expect(
        within('corsair_tile_changed_counter_pill', '+2K'),
        findsOneWidget,
      );
      expect(find.text('+RUSH'), findsOneWidget);
      expect(find.text('CLEVER'), findsOneWidget);
      // It is printed on the picture, and true.
      expect(
        find.textContaining(RegExp('blocker', caseSensitive: false)),
        findsNothing,
      );
      expect(_key('corsair_tile_true_text'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(r'cost 3 \(base 4\).*Clever')),
        findsOneWidget,
      );

      // An effect that takes the upgrade back makes the picture right.
      await _pumpTile(tester, inHand(better, cost: 4));
      expect(within('corsair_tile_cost_pill', '4'), findsOneWidget);
      expect(within('corsair_tile_cost_pill', '↓'), findsNothing);
    });

    testWidgets('has its name and numbers on a drawing of the player', (
      tester,
    ) async {
      final pictures = CardPictures(
        MemoryCardPictureStore(),
        files: FakePictureFiles(),
      );
      addTearDown(pictures.dispose);
      Future<void> pump(Widget tile) =>
          _pumpTile(tester, CardPicturesScope(pictures: pictures, child: tile));
      final number = CardPictures.numberOf(baseChar);
      await pictures.add(number, Uint8List(1));
      await pump(inHand(baseChar));
      expect(_key('corsair_tile_changed_counter_pill'), findsNothing);
      expect(_key('corsair_tile_true_text'), findsNothing);

      pictures.mark(number, isMarked: true);
      await tester.pumpAndSettle();
      for (final (name, text) in [
        ('cost_pill', '4'),
        ('printed_counter', 'COUNTER +1000'),
        ('true_text', baseChar.name),
      ]) {
        expect(
          find.descendant(
            of: _key('corsair_tile_$name'),
            matching: find.text(text),
          ),
          findsOneWidget,
        );
      }
      expect(find.text('5000'), findsOneWidget);
      expect(find.text('BLOCKER'), findsOneWidget);

      // On top of the trash and in Life that is face up, too. Only a card of a
      // voyage has a frame.
      for (final isMarked in [true, false]) {
        pictures.mark(number, isMarked: isMarked);
        for (final face in [
          CardPile(
            label: 'Trash',
            count: 1,
            words: const GameWords(),
            width: 80,
            height: 120,
            top: baseChar,
          ),
          SizedBox(
            width: 80,
            height: 112,
            child: CardFace(
              card: baseChar,
              isMine: true,
              isMarked: true,
              words: const GameWords(),
            ),
          ),
        ]) {
          await pump(face);
          expect(
            _key('corsair_tile_name'),
            isMarked ? findsOneWidget : findsNothing,
          );
          expect(_key('corsair_custom_border'), findsNothing);
        }
      }

      // Nothing is left from the picture of another card, and what a card got
      // still looks new.
      final custom = CardDefinition(
        id: 'VOY-009',
        name: 'Example Hero',
        type: .character,
        colors: const {.red},
        cost: 2,
        power: 3000,
      ).asCustom(pictured: baseChar);
      await pictures.add(CardPictures.numberOf(custom), Uint8List(1));
      pictures.mark(CardPictures.numberOf(custom), isMarked: true);
      await pump(
        BoardCardTile(
          definition: custom,
          words: const GameWords(),
          grantedKeywords: const {.rush},
        ),
      );
      expect(tester.widget<Text>(_key('corsair_tile_name')).data, custom.name);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('+RUSH'), findsOneWidget);
      expect(_key('corsair_lost_counter'), findsNothing);
      expect(_key('corsair_lost_keyword_blocker'), findsNothing);

      await pictures.add(CardPictures.numberOf(leader), Uint8List(1));
      pictures.mark(CardPictures.numberOf(leader), isMarked: true);
      await pump(inHand(leader));
      expect(_key('corsair_tile_changed_life_pill'), findsOneWidget);
    });

    testWidgets('has its name and numbers on art that comes with it', (
      tester,
    ) async {
      final pictures = CardPictures(
        MemoryCardPictureStore(),
        files: FakePictureFiles(),
      );
      addTearDown(pictures.dispose);
      final card = baseChar.asCustom(isBare: true);
      Future<void> pump(Widget tile) =>
          _pumpTile(tester, CardPicturesScope(pictures: pictures, child: tile));
      void expectWords(Matcher matcher) {
        expect(_key('corsair_tile_printed_counter'), matcher);
        expect(_key('corsair_tile_true_text'), matcher);
      }

      // Also where the player has no own pictures at all.
      await _pumpTile(tester, inHand(card));
      expectWords(findsOneWidget);
      expect(find.text('BLOCKER'), findsOneWidget);
      expect(_key('corsair_custom_border'), findsOneWidget);
      await pump(inHand(card));
      expectWords(findsOneWidget);

      // The player's own picture can be a whole card.
      final number = CardPictures.numberOf(card);
      await pictures.add(number, Uint8List(1));
      await pump(inHand(card));
      expectWords(findsNothing);
      pictures.mark(number, isMarked: true);
      await pump(inHand(card));
      expectWords(findsOneWidget);
    });

    for (final type in CardType.values) {
      testWidgets('says that it is a ${type.name}, at every size', (
        tester,
      ) async {
        const words = GameWords(character: 'Sailor');
        final label = words.cardType(type).toUpperCase();
        final card = CardDefinition(
          id: 'VOY-002',
          name: 'Example Ship',
          type: type,
          colors: const {.red},
          cost: type == .leader ? null : 3,
          power: type == .leader || type == .character ? 5000 : null,
          life: type == .leader ? 5 : null,
        );
        for (final width in [48.0, 92.0, 240.0]) {
          for (final custom in [
            card.asCustom(isBare: true),
            card.asCustom(pictured: baseChar),
          ]) {
            await _pumpTile(
              tester,
              BoardCardTile(
                definition: custom,
                words: words,
                width: width,
                artBuilder: picture,
              ),
            );
            expect(find.text(label), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
          // Without any picture, it is drawn.
          for (final drawn in [
            card.asCustom(),
            upgradedCard(card.asCustom(), [standardUpgrades.first]),
          ]) {
            await _pumpTile(
              tester,
              BoardCardTile(definition: drawn, words: words, width: width),
            );
            expect(find.text(label), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
        }
      });
    }

    testWidgets('has its words where printed cards have them', (tester) async {
      final card = CardDefinition(
        id: 'VOY-004',
        name: 'Example Ship',
        type: .character,
        colors: const {.blue},
        cost: 3,
        power: 5000,
        counter: 1000,
        traits: const ['Example Crew'],
        keywords: const {.blocker},
        effectText: '[Blocker] It floats.',
        triggerText: '[Trigger] Draw 1 card.',
      ).asCustom(isBare: true);
      final better = upgradedCard(card, [
        standardUpgrades.firstWhere((upgrade) => upgrade.id == 'rally'),
      ]);
      for (final width in [64.0, 114.0, 240.0]) {
        for (final (shown, name) in [
          (card, 'Example Ship'),
          (better, better.name),
        ]) {
          await _pumpTile(
            tester,
            BoardCardTile(
              definition: shown,
              words: const GameWords(),
              width: width,
              artBuilder: picture,
              grantedKeywords: {if (shown == better) .rush},
            ),
          );
          expect(tester.takeException(), isNull);
          Rect rect(String key) => tester.getRect(_key('corsair_tile_$key'));
          final whole = tester.getRect(find.byType(BoardCardTile));
          final type = rect('type');
          final title = rect('name');
          expect(find.text(name), findsWidgets);
          final number = rect('number');
          expect(rect('effect_text').bottom, lessThan(type.top + 0.1));
          expect(rect('trigger_text').top, rect('effect_text').bottom);
          expect(rect('trigger_text').bottom, lessThan(type.top + 0.1));
          expect(type.bottom, lessThan(title.bottom));
          expect(title.bottom, lessThan(number.bottom));
          expect(title.center.dx, moreOrLessEquals(whole.center.dx));
          // Small, in the corner, and without what an upgrade adds to it.
          expect(find.text('VOY-004'), findsOneWidget);
          expect(number.height, lessThan(title.height * 0.8));
          expect(whole.right - number.right, lessThan(width * 0.1));
          expect(rect('printed_counter').left - whole.left, lessThan(8));
          // The text says it already.
          expect(_key('corsair_granted_keyword_blocker'), findsNothing);
          if (shown == better) {
            expect(find.text('+RUSH'), findsOneWidget);
            expect(
              tester.getRect(find.text('ROUSING')).bottom,
              // Nobody can read the text of a tiny card, but the labels.
              lessThan(rect('effect_text').top + (width == 64 ? 16 : 0)),
            );
          }
        }
      }
    });

    testWidgets('lets its art through behind its text', (tester) async {
      final plain = CardDefinition(
        id: 'VOY-004',
        name: 'Example Ship',
        type: .stage,
        colors: const {.red},
        cost: 3,
        effectText: 'It floats.',
      );
      for (final (card, hidesPicture) in [
        (plain.asCustom(isBare: true), false),
        // The text of the other card would shine through.
        (plain.asCustom(pictured: baseChar), true),
      ]) {
        await _pumpTile(tester, inHand(card));
        final below = tester.widget<Container>(_key('corsair_tile_true_text'));
        expect(below.color, hidesPicture ? const Color(0xFFFFFFFF) : null);
        final ground =
            tester
                    .widget<Container>(_key('corsair_tile_effect_text'))
                    .decoration!
                as BoxDecoration;
        expect(ground.color!.a, lessThan(0.8));
      }
    });

    testWidgets('has a sign for a Counter that changed in the match', (
      tester,
    ) async {
      final card = baseChar.asCustom(isBare: true);
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: card,
          words: const GameWords(),
          artBuilder: picture,
          counter: 3000,
        ),
      );
      expect(find.text('COUNTER +1000'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('corsair_tile_changed_counter_pill'),
          matching: find.text('+3K'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('can be read in every color', (tester) async {
      for (final colors in [
        for (final color in CardColor.values) {color},
        for (final color in CardColor.values) {color, CardColor.yellow},
      ]) {
        final card = CardDefinition(
          id: 'VOY-004',
          name: 'Example Ship',
          type: .stage,
          colors: colors,
          cost: 3,
        ).asCustom(isBare: true);
        await _pumpTile(tester, inHand(card));
        final type = _key('corsair_tile_type');
        final ink = tester.widget<Text>(type).style!.color!;
        final ground =
            tester
                    .widget<Container>(
                      find
                          .ancestor(of: type, matching: find.byType(Container))
                          .first,
                    )
                    .decoration!
                as BoxDecoration;
        for (final color in [
          ?ground.color,
          ...?(ground.gradient as LinearGradient?)?.colors,
        ]) {
          final lights = [
            ink.computeLuminance() + 0.05,
            color.computeLuminance() + 0.05,
          ]..sort();
          expect(lights[1] / lights[0], greaterThan(4.5), reason: '$colors');
        }
      }
    });

    testWidgets('covers a counter that is not its own', (tester) async {
      CardDefinition own(CardType type, {int counter = 0}) => CardDefinition(
        id: 'VOY-002',
        name: 'Example Captain',
        type: type,
        colors: const {.red},
        cost: type == .leader ? null : 4,
        life: type == .leader ? 4 : null,
        power: 5000,
        counter: counter,
      ).asCustom(pictured: baseChar);
      for (final (card, isCovered, pill) in [
        (own(.leader), true, null),
        (own(.character), true, null),
        (own(.character, counter: 2000), true, '+2k'),
        (own(.character, counter: baseChar.counter), false, null),
      ]) {
        await _pumpTile(tester, inHand(card));
        expect(
          _key('corsair_lost_counter'),
          isCovered ? findsOneWidget : findsNothing,
        );
        final changed = _key('corsair_tile_changed_counter_pill');
        expect(changed, pill == null ? findsNothing : findsOneWidget);
        if (pill != null) {
          expect(
            find.descendant(
              of: changed,
              matching: find.text(pill.toUpperCase()),
            ),
            findsOneWidget,
          );
        }
      }
    });

    testWidgets(
      'has its colors at the bottom left, however short its text is',
      (tester) async {
        final card = CardDefinition(
          id: 'VOY-003',
          name: 'Example Giant',
          type: .leader,
          colors: const {.yellow, .purple},
          life: 5,
          power: 5000,
        ).asCustom(pictured: baseChar);
        for (final width in [100.0, 240.0]) {
          await _pumpTile(
            tester,
            LargeCard(
              definition: card,
              words: const GameWords(),
              width: width,
              artBuilder: picture,
            ),
          );
          final whole = tester.getRect(find.byType(LargeCard));
          final wheel = tester.getRect(_key('corsair_tile_colors'));
          expect(wheel.left - whole.left, lessThan(width * 0.1));
          expect(whole.bottom - wheel.bottom, lessThan(width * 0.1));
        }
        expect(find.bySemanticsLabel(RegExp('yellow and purple')), findsOne);
      },
    );

    testWidgets('says what is wrong on the picture of another card', (
      tester,
    ) async {
      final own = CardDefinition(
        id: 'VOY-001',
        name: 'Example Giant',
        type: .character,
        colors: const {.red},
        cost: 4,
        power: 9000,
        traits: const ['Giant', 'Example Crew'],
        keywords: const {.rush},
        effectText: 'It is very large.',
      ).asCustom(pictured: baseChar);
      await _pumpTile(tester, inHand(own));
      final lost = tester.widget<Text>(
        find.descendant(
          of: _key('corsair_lost_keyword_blocker'),
          matching: find.byType(Text),
        ),
      );
      expect(lost.data, 'BLOCKER');
      expect(lost.style!.decoration, TextDecoration.lineThrough);
      expect(find.text('+RUSH'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('9000'), findsOneWidget);
      // It has no counter, so that the printed one is only covered.
      expect(_key('corsair_lost_counter'), findsOneWidget);
      expect(_key('corsair_tile_changed_counter_pill'), findsNothing);
      expect(
        tester.widget<Text>(_key('corsair_tile_name')).data,
        'Example Giant',
      );
      expect(find.text('Giant / Example Crew'), findsOneWidget);
      expect(
        tester.widget<ColorWheel>(_key('corsair_tile_colors')).colors,
        own.colors,
      );
      expect(find.bySemanticsLabel(RegExp('without Blocker')), findsOneWidget);

      // Its border says that there is something to read, whatever else does.
      for (final cue in [null, CardCue.values.first]) {
        await _pumpTile(
          tester,
          BoardCardTile(
            definition: own,
            words: const GameWords(),
            highlighted: cue != null,
          ),
        );
        expect(_key('corsair_custom_border'), findsOneWidget);
      }
      expect(find.bySemanticsLabel(RegExp('custom card')), findsOneWidget);
      await _pumpTile(tester, inHand(baseChar));
      expect(_key('corsair_custom_border'), findsNothing);

      // An Event does not fight, whatever is on the picture. The power is only
      // covered.
      await _pumpTile(
        tester,
        inHand(triggerTextEvent.asCustom(pictured: baseChar)),
      );
      expect(_key('corsair_lost_power'), findsOneWidget);
      expect(_key('corsair_lost_counter'), findsOneWidget);
      expect(find.text('5000'), findsNothing);
      expect(_key('corsair_lost_keyword_blocker'), findsNothing);
      expect(_key('corsair_tile_changed_counter_pill'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('without')), findsNothing);

      // Something in play can give it back.
      await _pumpTile(
        tester,
        BoardCardTile(
          definition: own,
          words: const GameWords(),
          artBuilder: picture,
          inPlay: true,
          grantedKeywords: const {.blocker},
        ),
      );
      expect(_key('corsair_lost_keyword_blocker'), findsNothing);

      // Large, there is room for the text.
      await _pumpTile(
        tester,
        LargeCard(
          definition: own,
          words: const GameWords(),
          width: 200,
          artBuilder: picture,
        ),
      );
      expect(find.text('It is very large.'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('custom card.*without Blocker')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Blocker'), findsNothing);
    });

    for (final width in [48.0, 64.0, 100.0, 160.0, 240.0]) {
      testWidgets('fits at $width', (tester) async {
        final card = upgradedCard(
          CardDefinition(
            id: 'VOY-002',
            name: 'Example Admiral of the Endless Northern Fleet',
            type: .character,
            colors: const {.red, .blue},
            cost: 9,
            power: 12000,
            traits: const ['The Great Admirals', 'Endless Northern Fleet'],
            effectText: 'A long text. ' * 30,
          ).asCustom(pictured: triggerAbilityChar),
          [for (final upgrade in standardUpgrades) upgrade],
        );
        await _pumpTile(
          tester,
          Row(
            mainAxisSize: .min,
            children: [
              BoardCardTile(
                definition: card,
                words: const GameWords(),
                width: width > 160 ? 100 : width,
              ),
              LargeCard(
                definition: card,
                words: const GameWords(),
                width: width,
              ),
            ],
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('a large picture says what upgrades do', () {
    final plain = CardDefinition(
      id: 'TST-001',
      name: 'Beacon Keeper',
      type: .character,
      colors: const {.blue},
      cost: 4,
      power: 5000,
    );
    CardUpgrade standard(String id) =>
        standardUpgrades.firstWhere((upgrade) => upgrade.id == id);
    final rally = standard('rally');

    Widget large(CardDefinition card, double width) =>
        LargeCard(definition: card, words: const GameWords(), width: width);

    testWidgets('and one in play only names them', (tester) async {
      final card = upgradedCard(plain, [rally, standard('power')]);
      await _pumpTile(tester, large(card, 300));
      expect(find.text(rally.name), findsOneWidget);
      expect(find.text(rally.text), findsOneWidget);
      // Its number says that one.
      expect(find.text(standard('power').text), findsNothing);
      await _pumpTile(
        tester,
        BoardCardTile(definition: card, words: const GameWords(), width: 200),
      );
      expect(find.text(rally.name.toUpperCase()), findsOneWidget);
      expect(find.text(rally.text), findsNothing);
      // Too small to read it.
      await _pumpTile(tester, large(card, 92));
      expect(find.text(rally.name.toUpperCase()), findsOneWidget);
      expect(find.text(rally.text), findsNothing);
    });

    testWidgets('also on a Leader', (tester) async {
      final leader = buildDefaultCorsairCatalog().require('EX01-001');
      const treasure = CardUpgrade(
        id: 'plans',
        name: 'Old Plans',
        text: 'Add 1 more each turn.',
        abilities: [
          CardAbility(
            id: 'plans',
            trigger: .activateMain,
            effects: [DrawCardsEffect(1)],
          ),
        ],
      );
      await _pumpTile(tester, large(upgradedCard(leader, [treasure]), 300));
      expect(find.text(treasure.text), findsOneWidget);
    });

    testWidgets('but not where all of its text is on it', (tester) async {
      final card = upgradedCard(plain.asCustom(pictured: plain), [rally]);
      await _pumpTile(tester, large(card, 300));
      expect(find.text(rally.name.toUpperCase()), findsOneWidget);
      expect(find.text(rally.text), findsNothing);
    });

    testWidgets('and more signs move no number from its corner', (
      tester,
    ) async {
      Future<List<Rect>> corners(List<String> ids, double width) async {
        final upgrades = [rally, for (final id in ids) standard(id)];
        await _pumpTile(tester, large(upgradedCard(plain, upgrades), width));
        return [
          for (final name in ['cost', 'power'])
            tester.getRect(find.byKey(ValueKey('corsair_tile_${name}_pill'))),
        ];
      }

      for (final width in [160.0, 240.0]) {
        expect(
          await corners([
            'cost', 'power', 'counter', 'rush', 'double', 'blocker', //
            'evasive', 'steadfast', 'weaken', 'draw',
          ], width),
          await corners(['cost', 'power'], width),
        );
      }
    });

    for (final width in [160.0, 240.0, 435.0]) {
      testWidgets('and leaves the printed text free at $width', (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        for (final upgrades in [
          [rally, standard('weaken'), standard('draw')],
          // Those that are only signs need height, too.
          [
            for (final id in ['cost', 'counter', 'rush', 'double', 'power'])
              standard(id),
            rally,
          ],
        ]) {
          await _pumpTile(tester, large(upgradedCard(plain, upgrades), width));
          expect(tester.takeException(), isNull);
          final card = tester.getRect(find.byType(LargeCard));
          for (final upgrade in upgrades.where((u) => u.abilities.isNotEmpty)) {
            final text = tester.getRect(find.text(upgrade.text));
            expect(card.expandToInclude(text), card);
            expect(text.bottom, lessThan(card.top + card.height * 0.6));
          }
        }
      });
    }
  });
}

class const _Picture() extends StatefulWidget {
  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
