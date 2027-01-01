import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_preview.dart';
import 'package:corsair_table/src/ui/hand_fan.dart';
import 'package:corsair_table/src/ui/life_area.dart';
import 'package:corsair_table/src/ui/screen/side_rail.dart';
import 'package:corsair_table/src/ui/table_zones.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

/// The controls beside the cards on a wide page.
void main() {
  final catalog = buildStarterCatalog();
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'edges',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;
  final main = start.copyWith(
    phase: .main,
    turnNumber: 5,
    activePlayer: .p1,
    clearPrompt: true,
    p1: start.p1.copyWith(
      activeEnergy: 4,
      hand: start.p1.deck.take(3).toList(),
    ),
  );

  GameState attack({PlayerSeat by = .p2, BattleStep step = .counter}) {
    final [attacker, defender] = by == .p1
        ? [start.p1, start.p2]
        : [start.p2, start.p1];
    return main.copyWith(
      activePlayer: by,
      battle: ActiveBattle(
        attackerSeat: by,
        attackerInstanceId: attacker.leader.instanceId,
        defenderSeat: by.opponent,
        targetInstanceId: defender.leader.instanceId,
        step: step,
      ),
    );
  }

  GameState mayUse({PlayerSeat by = .p1, String ability = 'a'}) =>
      main.copyWith(
        pendingPrompt: ConfirmAbilityPrompt(
          PendingTrigger(
            controller: by,
            sourceInstanceId:
                (by == .p1 ? start.p1 : start.p2).leader.instanceId,
            sourceCardId: (by == .p1 ? start.p1 : start.p2).leader.cardId,
            abilityId: ability,
            trigger: .endOfTurn,
            effects: const [DrawCardsEffect(1)],
          ),
        ),
      );

  late FakeMatchSessionRepository repo;
  late TableCubit cubit;
  var sequence = 0;
  var theirName = 'Beta';

  Future<void> emit(
    WidgetTester tester,
    GameState state, {
    PlayerSeat? viewer = .p1,
  }) async {
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(
          state.copyWith(sequence: 100 + sequence++),
          switch (viewer) {
            .p1 => .p1,
            .p2 => .p2,
            null => .spectator,
          },
        ),
        p1Handle: 'Alpha',
        p2Handle: theirName,
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> show(
    WidgetTester tester,
    GameState state, {
    Size size = const Size(1920, 945),
    PlayerSeat? viewer = .p1,
    PlayerLook look = const PlayerLook(),
    Brightness brightness = .light,
    int brand = 0xFF00695C,
    double textScale = 1,
  }) async {
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    final looks = PlayerLooks(MemoryAppStorage())..look = look;
    addTearDown(looks.dispose);
    await cubit.joinOnlineMatch(matchId: 'edges');
    await emit(tester, state, viewer: viewer);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: brand),
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(onBack: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  List<GameAction> sent() => [
    for (final message in repo.sentMessages)
      if (message is SubmitMatchActionMessage) message.action,
  ];

  /// The parts of the page that no card may be under.
  Iterable<Rect> cards(WidgetTester tester) => [
    for (final finder in [
      find.byType(BoardCardTile),
      find.byType(LifeArea),
      find.byType(CardPile),
    ])
      for (final element in finder.evaluate())
        tester.getRect(find.byWidget(element.widget)),
  ];

  for (final (size, brightness, brand) in const [
    (Size(1920, 945), Brightness.light, 0xFF00695C),
    (Size(1366, 650), Brightness.dark, 0xFF6B2D5C),
    (Size(1280, 720), Brightness.light, 0xFF6B2D5C),
  ]) {
    for (final viewer in PlayerSeat.values) {
      testWidgets('is beside the cards of ${viewer.name} at $size', (
        tester,
      ) async {
        final mine = main.copyWith(
          activePlayer: viewer,
          p2: start.p2.copyWith(activeEnergy: 4),
        );
        await show(
          tester,
          mine,
          size: size,
          viewer: viewer,
          brightness: brightness,
          brand: brand,
        );
        final button = tester.getRect(_key('corsair_end_turn'));
        final pool = tester.getRect(_key('corsair_energy_pool'));
        for (final card in cards(tester)) {
          expect(card.overlaps(button), isFalse);
          expect(card.overlaps(pool), isFalse);
        }
        // The pool is by the own life, and the button where the boards meet.
        final own = viewer == .p1 ? start.p1 : start.p2;
        final leader = tester.getRect(
          _key('corsair_card_${own.leader.instanceId}'),
        );
        expect(pool.right, lessThan(leader.left));
        expect(pool.center.dy, moreOrLessEquals(leader.center.dy, epsilon: 40));
        expect(button.left, greaterThan(size.width * 0.9));
        expect(button.top, lessThan(leader.top));
        final icons = tester.getRect(_key('corsair_table_menu'));
        expect(icons.bottom, lessThan(button.top));
        // It is there for each question, in the same place.
        await emit(tester, attack(by: viewer.opponent), viewer: viewer);
        await tester.pumpAndSettle();
        final pass = tester.getRect(_key('corsair_pass_counter'));
        expect(pass.topCenter, button.topCenter);
        expect(_key('corsair_end_turn'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final size in const [Size(1920, 945), Size(390, 844), Size(844, 390)]) {
    for (final viewer in PlayerSeat.values) {
      testWidgets('asks ${viewer.name} for the place of a Character that an '
          'effect played at $size', (tester) async {
        final own = start.boardOf(viewer);
        final (first, played) = (own.deck.first, own.deck[1]);
        final board = own.copyWith(characters: [first, played]);
        final asked = main.copyWith(
          // Also in the turn of the opponent, as after a trigger.
          activePlayer: .p2,
          p1: viewer == .p1 ? board : null,
          p2: viewer == .p2 ? board : null,
          pendingPrompt: ChooseOptionPrompt(
            player: viewer,
            controller: viewer,
            sourceInstanceId: played.instanceId,
            targetId: played.instanceId,
            abilityId: 'spot',
            labels: const ['Place 3', 'Place 4', 'Place 5', 'Place 2'],
            spots: const [2, 3, 4, 1],
          ),
        );
        final name = catalog.require(played.cardId).nameWithId;
        bool lit(int i) =>
            (tester
                        .widget<DecoratedBox>(
                          _key('corsair_landing_${viewer.name}_char_$i'),
                        )
                        .decoration
                    as BoxDecoration)
                .border !=
            null;
        final ways = <(Finder, int, int)>[
          (_key('corsair_landing_${viewer.name}_char_3'), 1, 3),
          (_key('corsair_landing_${viewer.name}_char_1'), 3, 1),
          (_key('corsair_keep_spot'), 3, 1),
        ];
        for (final (part, index, spot) in ways) {
          await show(tester, asked, size: size, viewer: viewer);
          expect(
            find.textContaining('Choose a place for $name').hitTestable(),
            findsOneWidget,
          );
          expect(
            [for (var i = 0; i < 5; i++) lit(i)],
            [false, true, true, true, true],
          );
          // It lies nowhere before it has a place.
          expect(_key('corsair_card_${played.instanceId}'), findsNothing);
          // The places are the answers, so there are no buttons for them.
          expect(_key('corsair_option_0'), findsNothing);
          expect(_key('corsair_card_panel'), findsNothing);
          expect(_key('corsair_keep_spot').hitTestable(), findsOneWidget);
          // Another Character is no answer.
          await tester.tap(_key('corsair_card_${first.instanceId}'));
          await tester.pumpAndSettle();
          expect(sent(), isEmpty);
          await tester.tap(part);
          await tester.pump();
          expect(
            sent().single.toJson(),
            ChooseOptionAction(index, spot: spot).toJson(),
          );
        }

        await emit(
          tester,
          asked.copyWith(
            clearPrompt: true,
            p1: viewer == .p1 ? board.moved(played.instanceId, 3) : null,
            p2: viewer == .p2 ? board.moved(played.instanceId, 3) : null,
          ),
          viewer: viewer,
        );
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(_key('corsair_card_${played.instanceId}')),
          tester.getCenter(_key('corsair_landing_${viewer.name}_char_3')),
        );

        await show(tester, asked, size: size, viewer: viewer.opponent);
        expect(_key('corsair_card_${played.instanceId}'), findsNothing);
        expect(_key('corsair_keep_spot'), findsNothing);
        expect(find.textContaining('Choose a place'), findsNothing);
        expect(lit(3), isFalse);
      });
    }
  }

  testWidgets('a second click after an answer does not end the turn', (
    tester,
  ) async {
    await show(tester, mayUse());
    final place = tester.getCenter(_key('corsair_skip_ability'));
    await tester.tapAt(place);
    await tester.pump();
    expect(sent(), [const ConfirmAbilityAction(use: false)]);
    // The answer comes between the two clicks.
    await emit(tester, main);
    expect(_key('corsair_end_turn').hitTestable(), findsOneWidget);
    await tester.tapAt(place);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(place);
    await tester.pump();
    expect(sent(), hasLength(1));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(place);
    await tester.pumpAndSettle();
    expect(sent().last, isA<EndMainPhaseAction>());
    expect(sent(), hasLength(2));
  });

  for (final viewer in PlayerSeat.values) {
    for (final (size, textScale) in const [
      (Size(1920, 945), 1.0),
      (Size(1366, 650), 1.3),
      (Size(1280, 600), 1.0),
    ]) {
      testWidgets('a card that is gone asks ${viewer.name} between the boards '
          'at $size', (tester) async {
        final own = viewer == .p1 ? main.p1 : main.p2;
        final event = own.deck.first;
        final definition = catalog.require(event.cardId);
        final prompts = <(PendingPrompt, String, GameAction)>[
          (
            ConfirmAbilityPrompt(
              PendingTrigger(
                controller: viewer,
                sourceInstanceId: event.instanceId,
                sourceCardId: event.cardId,
                abilityId: 'a',
                trigger: .onPlay,
                effects: const [DrawCardsEffect(1)],
              ),
            ),
            'corsair_use_ability',
            const ConfirmAbilityAction(use: true),
          ),
          (
            ChooseOptionPrompt(
              player: viewer,
              controller: viewer,
              sourceInstanceId: event.instanceId,
              abilityId: 'a',
              labels: const ['Draw a card', 'No'],
            ),
            'corsair_option_1',
            const ChooseOptionAction(1),
          ),
        ];
        for (final (prompt, answer, action) in prompts) {
          final trash = own.copyWith(
            hand: own.deck.skip(1).take(10).toList(),
            trash: [event],
          );
          await show(
            tester,
            main.copyWith(
              activePlayer: viewer,
              pendingPrompt: prompt,
              p1: viewer == .p1 ? trash : null,
              p2: viewer == .p2 ? trash : null,
            ),
            size: size,
            viewer: viewer,
            textScale: textScale,
          );
          // Nothing is over the table, so there is nothing to put aside.
          expect(_key('corsair_card_panel'), findsNothing);
          expect(_key('corsair_panel_toggle'), findsNothing);
          final picture = _key('corsair_question_card');
          for (final part in [picture, _key(answer)]) {
            expect(part.hitTestable(), findsOneWidget);
            final place = tester.getRect(part);
            for (final card in cards(tester)) {
              expect(card.overlaps(place), isFalse);
            }
          }
          expect(
            find.textContaining(definition.nameWithId).hitTestable(),
            findsOneWidget,
          );
          // One way to skip, on the round button.
          expect(
            _key('corsair_skip_ability'),
            prompt is ConfirmAbilityPrompt ? findsOneWidget : findsNothing,
          );

          final mouse = await tester.createGesture(kind: .mouse);
          await mouse.addPointer(location: Offset.zero);
          await mouse.moveTo(tester.getCenter(picture));
          await tester.pump(CardPreviewHost.delay);
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<CardPreview>(_key('corsair_card_preview'))
                .card
                .definition,
            definition,
          );
          // The plate of the power covers the printed ones.
          for (final attribute in definition.attributes) {
            expect(
              find.descendant(
                of: _key('corsair_card_preview'),
                matching: find.text(cardAttributeLabel(attribute)),
              ),
              findsOneWidget,
            );
          }
          await mouse.removePointer();
          await tester.pumpAndSettle();

          await tester.tap(_key(answer));
          await tester.pump();
          expect(sent().single.toJson(), action.toJson());

          // The other player is not asked.
          await emit(
            tester,
            main.copyWith(pendingPrompt: prompt),
            viewer: viewer.opponent,
          );
          await tester.pumpAndSettle();
          expect(picture, findsNothing);
          expect(_key(answer), findsNothing);
        }
      });
    }
  }

  for (final (size, textScale) in const [
    (Size(1920, 945), 1.3),
    (Size(1280, 600), 1.0),
  ]) {
    testWidgets('what is too much for the line is on a panel at $size', (
      tester,
    ) async {
      final [first, second, ...] = main.p1.deck;
      PendingTrigger of(CardInstance card, String id) => PendingTrigger(
        controller: .p1,
        sourceInstanceId: card.instanceId,
        sourceCardId: card.cardId,
        abilityId: id,
        trigger: .onPlay,
        optional: true,
        effects: const [DrawCardsEffect(1)],
      );
      Future<void> ask(PendingPrompt prompt) => show(
        tester,
        main.copyWith(
          pendingPrompt: prompt,
          p1: main.p1.copyWith(trash: [first, second]),
        ),
        size: size,
        textScale: textScale,
      );
      ChooseOptionPrompt choose(List<String> labels) => ChooseOptionPrompt(
        player: .p1,
        controller: .p1,
        sourceInstanceId: first.instanceId,
        abilityId: 'a',
        labels: labels,
      );
      await ask(
        choose([
          for (var i = 0; i < 4; i++)
            'Draw $i cards and put them back in order',
        ]),
      );
      expect(_key('corsair_card_panel'), findsOneWidget);
      expect(_key('corsair_question_card'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        expect(_key('corsair_option_$i').hitTestable(), findsOneWidget);
      }

      // Those that fit keep their size.
      await ask(choose(const ['Draw 2 cards', 'Give 1000 power', 'No']));
      expect(_key('corsair_card_panel'), findsNothing);
      expect(tester.getRect(_key('corsair_option_0')).height, greaterThan(44));

      await ask(
        ConfirmAbilityPrompt(of(first, 'a'), others: [of(second, 'b')]),
      );
      expect(_key('corsair_card_panel'), findsOneWidget);
      expect(_key('corsair_question_card'), findsNothing);
      expect(_key('corsair_skip_ability'), findsOneWidget);
    });
  }

  testWidgets('a double click skips one ability, not the next one too', (
    tester,
  ) async {
    await show(tester, mayUse());
    final place = tester.getCenter(_key('corsair_skip_ability'));
    // Also while the match has not answered yet.
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(place);
      await tester.pump(const Duration(milliseconds: 600));
    }
    expect(sent(), hasLength(1));
    await emit(tester, mayUse(ability: 'b'));
    await tester.tapAt(place);
    await tester.pump(const Duration(milliseconds: 500));
    expect(sent(), hasLength(1));
    // The same question once more, such as after the opponent said something,
    // takes the click at once.
    await emit(tester, mayUse(ability: 'b'));
    await tester.tapAt(place);
    await tester.pump();
    expect(sent(), hasLength(2));
  });

  for (final size in const [
    Size(1920, 945),
    Size(1366, 650),
    Size(1280, 600),
  ]) {
    testWidgets('no message and no queue is over a card at $size', (
      tester,
    ) async {
      final asked = mayUse();
      final trigger = (asked.pendingPrompt! as ConfirmAbilityPrompt).trigger;
      await show(
        tester,
        asked.copyWith(pendingTriggers: [for (var i = 0; i < 9; i++) trigger]),
        size: size,
      );
      repo.emit(
        MatchActionRejectedMessage(
          code: .wrongPhase,
          message: 'This is not possible now. ' * 8,
          currentSequence: 100,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final button = tester.getRect(_key('corsair_skip_ability'));
      for (final name in [
        'corsair_error_banner',
        'corsair_trigger_queue_count',
        'corsair_hand_sort',
      ]) {
        expect(_key(name).hitTestable(), findsOneWidget, reason: name);
        final place = tester.getRect(_key(name));
        expect(place.overlaps(button), isFalse, reason: name);
        for (final card in cards(tester)) {
          expect(card.overlaps(place), isFalse, reason: name);
        }
      }
      // The queue ends above the hand.
      final queue = tester.getRect(
        find
            .ancestor(
              of: _key('corsair_trigger_queue'),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      final sort = tester.getRect(_key('corsair_hand_sort'));
      expect(queue.overlaps(sort), isFalse);
      // The question is still there beside the message.
      expect(_key('corsair_prompt_step_title').hitTestable(), findsOneWidget);
      await tester.tap(_key('corsair_dismiss_error'));
      await tester.pumpAndSettle();
      expect(_key('corsair_error_banner'), findsNothing);
    });
  }

  testWidgets('an answer that got lost blocks the button for two seconds', (
    tester,
  ) async {
    await show(tester, attack());
    final place = tester.getCenter(_key('corsair_pass_counter'));
    await tester.tapAt(place);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1900));
    await tester.tapAt(place);
    await tester.pump(const Duration(milliseconds: 200));
    expect(sent(), hasLength(1));
    await tester.tapAt(place);
    await tester.pump();
    expect(sent(), hasLength(2));
    await tester.pumpAndSettle();
  });

  testWidgets('a refused answer leaves the button for another try', (
    tester,
  ) async {
    await show(tester, attack());
    await tester.tap(_key('corsair_pass_counter'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent(), [const PassCounterStepAction()]);
    repo.emit(
      const MatchActionRejectedMessage(
        code: .wrongPhase,
        message: 'Not now',
        currentSequence: 100,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Not now'), findsOneWidget);
    final pass = _key('corsair_pass_counter');
    expect(pass.hitTestable(), findsOneWidget);
    await tester.tap(pass);
    await tester.pumpAndSettle();
    expect(sent(), hasLength(2));
  });

  testWidgets('the middle line says only what is asked or chosen', (
    tester,
  ) async {
    final caption = _key('corsair_prompt_step_title');
    await show(tester, main);
    expect(caption, findsNothing);
    expect(find.text('Your turn'), findsOneWidget);
    expect(find.text('Turn 5 · Main'), findsOneWidget);

    final card = main.p1.hand.first;
    await tester.tap(_key('corsair_hand_${card.instanceId}'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(caption).data,
      catalog.require(card.cardId).nameWithId,
    );
    await tester.tap(_key('corsair_unselect'));
    await tester.pumpAndSettle();
    expect(caption, findsNothing);

    // It lies between the boards, where no card is.
    await emit(tester, attack());
    await tester.pumpAndSettle();
    final banner = tester.getRect(_key('corsair_battle_banner'));
    for (final card in cards(tester)) {
      expect(card.overlaps(banner), isFalse);
    }
    await emit(tester, main);
    await tester.pumpAndSettle();
    expect(_key('corsair_battle_banner'), findsNothing);
  });

  testWidgets('the other side is asked, and there is nothing to press', (
    tester,
  ) async {
    await show(tester, attack(by: .p1));
    await tester.tap(_key('corsair_end_turn'));
    await tester.pumpAndSettle();
    expect(sent(), isEmpty);
    expect(_key('corsair_pass_counter'), findsNothing);
    await emit(tester, mayUse(by: .p2));
    await tester.pumpAndSettle();
    expect(_key('corsair_skip_ability'), findsNothing);
  });

  testWidgets('a block is passed with the same button', (tester) async {
    await show(tester, attack(step: .block));
    await tester.tap(_key('corsair_no_block'));
    await tester.pumpAndSettle();
    expect(sent(), [const DeclareBlockerAction()]);
  });

  testWidgets('who gives with a button has it in place of the pool', (
    tester,
  ) async {
    // With one there is nothing to choose.
    await show(
      tester,
      main.copyWith(p1: main.p1.copyWith(activeEnergy: 1)),
      look: const PlayerLook(energyGiving: .button),
    );
    expect(_key('corsair_energy_pool'), findsNothing);
    final give = tester.getRect(_key('corsair_attach_energy'));
    expect(
      give.right,
      lessThan(tester.getRect(find.byType(LifeArea).last).left),
    );
    await tester.tap(_key('corsair_attach_energy'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(_key('corsair_card_${start.p1.leader.instanceId}'));
    await tester.pumpAndSettle();
    expect(sent().single, isA<AttachEnergyAction>());
  });

  testWidgets('the button to give looks and reads as what it does', (
    tester,
  ) async {
    final give = _key('corsair_attach_energy');
    Color paper() => tester
        .widget<InkPlate>(
          find.descendant(of: give, matching: find.byType(InkPlate)),
        )
        .color;
    const look = PlayerLook(energyGiving: .button);
    await show(
      tester,
      main.copyWith(p1: main.p1.copyWith(activeEnergy: 0)),
      look: look,
    );
    expect(paper(), InkColors.ink);
    await tester.tap(give);
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsNothing);

    await emit(tester, main.copyWith(p1: main.p1.copyWith(activeEnergy: 2)));
    await tester.pumpAndSettle();
    expect(paper(), InkColors.yellow);
    expect(tester.getSize(give).height, greaterThanOrEqualTo(48));
    expect(
      find.bySemanticsLabel('Give ${catalog.words.energy}'),
      findsOneWidget,
    );
    await tester.tap(give);
    await tester.pumpAndSettle();
    expect(paper(), InkColors.ink);
    // The keyboard gets there, and it is seen.
    double ring() => tester
        .widgetList<DecoratedBox>(
          find.descendant(of: give, matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .map((box) => box.border?.top.color.a ?? 0)
        .reduce((a, b) => a > b ? a : b);
    expect(ring(), 0);
    for (var i = 0; i < 40 && ring() == 0; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(ring(), 1);
    await tester.tap(give);
    await tester.pumpAndSettle();
    expect(paper(), InkColors.yellow);
    expect(sent(), isEmpty);
  });

  testWidgets('both fruits are larger where there is room', (tester) async {
    double partOf(Finder parent) {
      final size = tester.getSize(
        find.descendant(of: parent, matching: find.byType(EnergyPoolArt)),
      );
      return size.height / size.width;
    }

    const look = PlayerLook(energyGiving: .fruit);
    for (final (size, part) in const [
      (Size(1920, 1080), 0.92),
      (Size(1366, 650), 0.68),
    ]) {
      await show(tester, main, look: look, size: size);
      expect(partOf(_key('corsair_energy_pool')), closeTo(part, 0.01));
      expect(partOf(find.byType(EnergyCount)), closeTo(part, 0.01));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Energy without a picture is on ink, for both', (tester) async {
    await show(tester, main, look: const PlayerLook(energyGiving: .button));
    expect(find.byType(EnergyCount), findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      expect(
        find.ancestor(
          of: find.byType(EnergyCount).at(i),
          matching: find.byType(InkPlate),
        ),
        findsOneWidget,
      );
    }
  });

  for (final size in const [Size(1920, 945), Size(1280, 600)]) {
    testWidgets('what is on ink keeps its colors in light and dark at $size', (
      tester,
    ) async {
      for (final brightness in Brightness.values) {
        await show(tester, attack(), size: size, brightness: brightness);
        final label = find.textContaining('Turn 5 · ');
        expect(
          RealmStyle.of(tester.element(label)).brightness,
          Brightness.dark,
        );
        expect(
          IconTheme.of(tester.element(find.byIcon(RealmIcons.receipt))).color,
          tester.element(label).colors.ink,
        );
        // The button to sort the hand is not on ink.
        expect(
          RealmStyle.of(tester.element(_key('corsair_hand_sort'))).brightness,
          brightness,
        );
      }
    });

    testWidgets('both powers are there, whoever attacks, at $size', (
      tester,
    ) async {
      for (final by in PlayerSeat.values) {
        final state = attack(by: by);
        await show(tester, state, size: size);
        final plate = tester.widget<BattlePlate>(find.byType(BattlePlate));
        int power(PlayerSeat seat) => catalog
            .require((seat == .p1 ? state.p1 : state.p2).leader.cardId)
            .power!;
        expect(plate.attack, power(by));
        expect(plate.defense, power(by.opponent));
        final place = tester.getRect(find.byType(BattlePlate));
        for (final card in cards(tester)) {
          expect(card.overlaps(place.inflate(5)), isFalse);
        }
      }
    });

    testWidgets('all that counts in a battle can still be read at $size', (
      tester,
    ) async {
      final leader = start.p2.leader;
      await show(
        tester,
        attack().copyWith(
          p1: main.p1.copyWith(life: const []),
          p2: main.p2.copyWith(leader: leader),
          battle: attack().battle!.copyWith(counterPowerBonus: 2000),
        ),
        size: size,
      );
      expect(_key('corsair_battle_lethal_badge'), findsOneWidget);
      expect(_key('corsair_battle_counter_badge'), findsOneWidget);
      // There is one, and only what makes it smaller lies around it: its height
      // on the page is that of its layout times the scale.
      final plate = find.byType(BattlePlate);
      expect(plate, findsOneWidget);
      final scale = tester.getRect(plate).height / tester.getSize(plate).height;
      expect(scale, greaterThan(0.85));
    });

    testWidgets('the column of the opponent ends above the own one at $size', (
      tester,
    ) async {
      await show(tester, main, size: size);
      final theirs = tester.getRect(_key('corsair_energy_p2'));
      // The name of the player is the top of the own column.
      final mine = tester.getRect(find.text('Alpha'));
      expect(theirs.bottom, lessThan(mine.top));
      expect(
        tester.getRect(_key('corsair_table_menu')).bottom,
        lessThan(tester.getRect(_key('corsair_end_turn')).top),
      );
    });

    testWidgets('a hand of any size fits beside the cards at $size', (
      tester,
    ) async {
      for (final count in const [0, 1, 2, 10, 30]) {
        final hand = start.p2.deck.take(count).toList();
        expect(hand, hasLength(count));
        await show(
          tester,
          main.copyWith(p2: main.p2.copyWith(hand: hand)),
          size: size,
        );
        final fan = find.byType(HandFan);
        expect(
          find.descendant(of: fan, matching: find.text('$count')),
          findsOneWidget,
        );
        final backs = find.descendant(
          of: fan,
          matching: find.byType(CardBackTile),
        );
        expect(backs, findsNWidgets(count.clamp(0, 10)));
        final life = tester.getRect(find.byType(LifeArea).first);
        for (final back in backs.evaluate()) {
          final box = back.renderObject! as RenderBox;
          final place = MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          );
          expect(place.left, greaterThanOrEqualTo(0));
          expect(place.right, lessThanOrEqualTo(life.left));
        }
      }
    });
  }

  testWidgets('a picture of Energy still says the word', (tester) async {
    await show(tester, main);
    final word = catalog.words.energy;
    expect(find.text(word), findsNothing);
    expect(find.bySemanticsLabel('Take $word'), findsOneWidget);
    final count = find.byType(EnergyCount);
    expect(count, findsOneWidget); // That of the opponent.
    final tooltip = tester.widget<RealmTooltip>(
      find.descendant(of: count, matching: find.byType(RealmTooltip)),
    );
    expect(tooltip.message, startsWith('$word: '));
    expect(tester.getSemantics(count), isSemantics(tooltip: tooltip.message));
  });

  testWidgets('the name of a card stays in one piece, above its number', (
    tester,
  ) async {
    addTearDown(() => theirName = 'Beta');
    theirName = 'Harbor.D.Watchkeeper (XX01-001)';
    await show(tester, main, size: const Size(1280, 720));
    expect(find.text('Harbor.D.Watchkeeper'), findsOneWidget);
    expect(find.text('(XX01-001)'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(RegExp.escape(theirName))),
      findsOneWidget,
    );
    theirName = 'Somebody with a very long name (and more) at the end';
    await show(tester, main, size: const Size(1280, 720));
    expect(find.text(theirName), findsOneWidget);
  });

  testWidgets('large text, and who only watches, keep the column', (
    tester,
  ) async {
    final column = find.byType(SideRail);
    await show(tester, main, textScale: 1.4);
    expect(column, findsOneWidget);
    await show(tester, main, viewer: null);
    expect(column, findsOneWidget);
    expect(_key('corsair_end_turn'), findsNothing);
    await show(tester, main);
    expect(column, findsNothing);
  });

  for (final (size, by, textScale) in const [
    (Size(1920, 945), PlayerSeat.p1, 1.0),
    (Size(1920, 945), PlayerSeat.p2, 1.0),
    (Size(1280, 720), PlayerSeat.p2, 1.0),
    (Size(1024, 768), PlayerSeat.p2, 1.0),
    (Size(700, 600), PlayerSeat.p2, 1.0),
    (Size(700, 600), PlayerSeat.p2, 1.3),
  ]) {
    testWidgets('nothing in a battle moves what is fixed, $by at $size with '
        'text × $textScale', (tester) async {
      Future<void> battle({int counter = 0, bool isLethal = false}) async {
        final state = attack(by: by);
        final life = isLethal ? const <CardInstance>[] : null;
        await emit(
          tester,
          state.copyWith(
            p1: by == .p2 ? state.p1.copyWith(life: life) : null,
            p2: by == .p1 ? state.p2.copyWith(life: life) : null,
            battle: state.battle!.copyWith(counterPowerBonus: counter),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      final outcome = _key('corsair_battle_outcome_badge');
      final counterBox = _key('corsair_battle_counter_badge');
      List<Rect> fixed() => [
        tester.getRect(find.byType(BattlePlate)),
        tester.getRect(outcome),
      ];
      String text() => tester
          .widget<Text>(
            find.descendant(of: outcome, matching: find.byType(Text)),
          )
          .data!;

      await show(
        tester,
        attack(by: by),
        size: size,
        textScale: textScale,
      );
      final before = fixed();
      final texts = {text()};
      for (final (counter, isLethal) in const [
        (2000, false),
        (12000, false),
        (2000, true),
        (0, true),
      ]) {
        await battle(counter: counter, isLethal: isLethal);
        texts.add(text());
        expect(fixed(), before);
        if (counter > 0) {
          final box = tester.getRect(counterBox);
          expect(box.left, greaterThan(0));
          expect(box.right, lessThan(before.first.left));
        }
      }
      expect(texts.length, greaterThan(1));
      final lethal = _key('corsair_battle_lethal_badge');
      final lethalBefore = tester.getSize(lethal);
      final lethalPlace = tester.getRect(lethal);
      await battle(counter: 2000, isLethal: true);
      expect(tester.getSize(lethal), lethalBefore);
      if (size.width > 1000) {
        expect(
          tester.getRect(lethal).right,
          moreOrLessEquals(lethalPlace.right),
        );
      }

      // The buttons for a chosen card are behind it all.
      if (by == .p2) {
        await tester.tap(_key('corsair_hand_${main.p1.hand.first.instanceId}'));
        await tester.pumpAndSettle();
        expect(fixed(), before);
        expect(
          tester.getRect(_key('corsair_unselect')).left,
          greaterThan(before.last.right),
        );
      }
      // A message is in place of the smaller boxes, until it is dismissed.
      await battle(counter: 2000);
      final counterBefore = tester.getRect(counterBox);
      repo.emit(
        MatchActionRejectedMessage(
          code: .wrongPhase,
          message: 'This is not possible now. ' * 8,
          currentSequence: 100,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(fixed(), before);
      final error = tester.getRect(_key('corsair_error_banner'));
      expect(error.right, lessThan(before.first.left));
      expect(counterBox, findsNothing);
      // It can be read, and is only a little smaller in a very small window.
      final scale =
          error.width / tester.getSize(_key('corsair_error_banner')).width;
      expect(scale, greaterThan(size.width > 1000 ? 0.99 : 0.65));
      expect(_key('corsair_dismiss_error').hitTestable(), findsOneWidget);
      await tester.tap(_key('corsair_dismiss_error'));
      await tester.pumpAndSettle();
      expect(fixed(), before);
      expect(tester.getRect(counterBox), counterBefore);
    });
  }

  testWidgets('a message in a battle leaves the buttons of a card free', (
    tester,
  ) async {
    await show(tester, attack());
    await tester.tap(_key('corsair_hand_${main.p1.hand.first.instanceId}'));
    await tester.pumpAndSettle();
    final buttons = [_key('corsair_play_counter'), _key('corsair_unselect')];
    final before = [for (final button in buttons) tester.getRect(button)];
    // An error would let go of the card, but this does not.
    repo
      ..connectError = Exception('gone')
      ..emitDisconnect();
    await tester.pump();
    await tester.pump();
    final notice = tester.getRect(_key('corsair_reconnecting_banner'));
    expect([for (final button in buttons) tester.getRect(button)], before);
    for (final button in buttons) {
      expect(button.hitTestable(), findsOneWidget);
      expect(tester.getRect(button).overlaps(notice), isFalse);
    }
    // Lets it connect again, so that nothing waits any more.
    repo.connectError = null;
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a message leaves the button free that confirms a block', (
    tester,
  ) async {
    final blocker = start.p1.deck.firstWhere(
      (card) =>
          catalog.require(card.cardId).keywords.contains(CardKeyword.blocker),
    );
    final state = attack(step: .block);
    await show(
      tester,
      state.copyWith(p1: state.p1.copyWith(characters: [blocker])),
      look: const PlayerLook().withTap(.block, isOneTap: false),
    );
    await tester.tap(_key('corsair_card_${blocker.instanceId}'));
    await tester.pumpAndSettle();
    final confirm = _key('corsair_confirm_tap');
    final before = tester.getRect(confirm);
    repo.emit(
      const MatchActionRejectedMessage(
        code: .wrongPhase,
        message: 'Not now',
        currentSequence: 100,
      ),
    );
    await tester.pumpAndSettle();
    expect(_key('corsair_error_banner'), findsOneWidget);
    expect(tester.getRect(confirm), before);
    expect(confirm.hitTestable(), findsOneWidget);
  });

  for (final size in const [Size(700, 600), Size(1024, 768)]) {
    testWidgets('a question and two notices share the line on $size', (
      tester,
    ) async {
      await show(tester, attack(), size: size);
      repo
        ..emit(
          const MatchActionRejectedMessage(
            code: .wrongPhase,
            message: 'You cannot do that now, because the attack goes on.',
            currentSequence: 0,
          ),
        )
        ..connectError = Exception('gone')
        ..emitDisconnect();
      await tester.pump();
      await tester.pump();
      final table = cubit.state as TableActive;
      expect(table.reconnecting, isTrue);
      expect(table.errorBanner, isNotNull);
      expect(tester.takeException(), isNull);
      final question = tester.getRect(_key('corsair_battle_banner'));
      expect(question.width, greaterThan(100));
      expect(question.right, lessThan(size.width));
      // The error keeps its size, and shows the other one once it is dismissed.
      final error = _key('corsair_error_banner');
      expect(
        tester.getRect(error).width / tester.getSize(error).width,
        greaterThan(size.width > 1000 ? 0.99 : 0.65),
      );
      await tester.tap(_key('corsair_dismiss_error'));
      await tester.pump();
      expect(error, findsNothing);
      expect(_key('corsair_reconnecting_banner'), findsOneWidget);
      // Lets it connect again, so that nothing waits any more.
      repo.connectError = null;
      await tester.pump(const Duration(minutes: 1));
    });
  }
}
