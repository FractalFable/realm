import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_$name'));

void main() {
  setUpAll(loadRealmFonts);

  final catalog = buildStarterCatalog();
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'taps',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;
  late FakeMatchSessionRepository repo;
  late PlayerLooks looks;
  late TableCubit cubit;

  void answer(GameState state, {PlayerSeat seat = .p1}) => repo.emit(
    MatchSnapshotMessage(
      state: projectGameState(state, seat == .p1 ? .p1 : .p2),
      p1Handle: 'Alpha',
      p2Handle: 'Beta',
    ),
  );

  Future<void> show(
    WidgetTester tester,
    GameState state, {
    Set<TapChoice> oneTap = TapChoice.oneTapAtFirst,
    Size size = const Size(1280, 800),
    PlayerSeat seat = .p1,
  }) async {
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    looks = PlayerLooks(MemoryAppStorage())
      ..look = PlayerLook(energyGiving: .button, oneTap: oneTap);
    addTearDown(looks.dispose);
    await cubit.joinOnlineMatch(matchId: 'taps');
    answer(state, seat: seat);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF00695C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(_key(key));
    await tester.tap(_key(key));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  List<GameAction> sent() => [
    for (final message in repo.sentMessages)
      if (message is SubmitMatchActionMessage) message.action,
  ];

  List<CardInstance> charactersOf(PlayerSeat seat) => [
    for (final card in (seat == .p1 ? start.p1 : start.p2).deck)
      if (catalog.require(card.cardId).type == .character) card,
  ];
  bool canCounter(CardInstance card) =>
      catalog.require(card.cardId).counter > 0;

  /// [seat] is attacked, and has cards that count as a Counter.
  GameState attacked({
    BattleStep step = .counter,
    PlayerSeat seat = .p1,
    int sequence = 40,
  }) {
    final own = seat == .p1 ? start.p1 : start.p2;
    final foe = seat == .p1 ? start.p2 : start.p1;
    final characters = charactersOf(seat);
    return start
        .withBoard(
          seat,
          own.copyWith(
            hand: characters.where(canCounter).take(3).toList(),
            characters: [
              for (final card in own.deck)
                if (catalog
                    .require(card.cardId)
                    .keywords
                    .contains(CardKeyword.blocker))
                  card,
            ].take(2).toList(),
          ),
        )
        .copyWith(
          clearPrompt: true,
          phase: .main,
          activePlayer: seat.opponent,
          turnNumber: 6,
          sequence: sequence,
          battle: ActiveBattle(
            attackerSeat: seat.opponent,
            attackerInstanceId: foe.leader.instanceId,
            defenderSeat: seat,
            targetInstanceId: own.leader.instanceId,
            step: step,
          ),
        );
  }

  GameState turn({int characters = 2, List<CardInstance>? hand}) => start
      .withBoard(
        .p1,
        start.p1.copyWith(
          characters: charactersOf(.p1).take(characters).toList(),
          hand: hand ?? [charactersOf(.p1)[5]],
          activeEnergy: 10,
          energyDeck: 0,
        ),
      )
      .withBoard(
        .p2,
        start.p2.copyWith(
          characters: [
            for (final card in charactersOf(.p2).take(2))
              card.copyWith(rested: true),
          ],
        ),
      )
      .copyWith(
        clearPrompt: true,
        phase: .main,
        activePlayer: .p1,
        turnNumber: 5,
        sequence: 40,
      );

  GameState asking(List<String> ids, {int min = 0, int max = 1}) =>
      turn().copyWith(
        pendingPrompt: SelectTargetsPrompt(
          player: .p1,
          sourceInstanceId: start.p1.leader.instanceId,
          abilityId: 'a',
          candidateInstanceIds: ids,
          minTargets: min,
          maxTargets: max,
          pendingEffect: MoveCardsEffect(
            target: const TargetFilter(owner: .any, zone: .character),
            to: .hand,
            maxTargets: max,
          ),
        ),
      );

  final revealed = start.p1.deck.take(5).toList();
  GameState search({
    int sequence = 40,
    bool takesSeveral = false,
    bool differentNames = false,
    bool toLife = false,
  }) => start.copyWith(
    sequence: sequence,
    pendingPrompt: SelectFromRevealedPrompt(
      player: .p1,
      sourceInstanceId: start.p1.leader.instanceId,
      revealedCards: revealed,
      eligibleInstanceIds: [revealed[1].instanceId, revealed[3].instanceId],
      picksLeft: 2,
      takesSeveral: takesSeveral,
      differentNames: differentNames,
      toLife: toLife,
    ),
  );

  for (final (seat, size) in const [
    (PlayerSeat.p1, Size(1280, 800)),
    (PlayerSeat.p2, Size(1920, 1000)),
    (PlayerSeat.p1, Size(390, 780)),
  ]) {
    testWidgets('a Counter of ${seat.name} needs a second tap, or not, '
        'at $size', (tester) async {
      final state = attacked(seat: seat);
      final hand = (seat == .p1 ? state.p1 : state.p2).hand;
      final card = 'hand_${hand[1].instanceId}';
      await show(tester, state, seat: seat, size: size);
      await tap(tester, card);
      expect(sent(), isEmpty);
      await tap(tester, card);
      expect(sent().single, isA<PlayCounterCardAction>());

      await show(tester, state, seat: seat, size: size, oneTap: {.counter});
      await tap(tester, card);
      expect(
        (sent().single as PlayCounterCardAction).handInstanceId,
        hand[1].instanceId,
      );
    });
  }

  /// The cards of the hand that are red, because a tap uses them up.
  List<String> warned(WidgetTester tester, GameState state, PlayerSeat seat) =>
      [
        for (final card in (seat == .p1 ? state.p1 : state.p2).hand)
          if (tester
                  .widgetList<WaitingRing>(
                    find.descendant(
                      of: _key('hand_${card.instanceId}'),
                      matching: find.byType(WaitingRing),
                    ),
                  )
                  .firstOrNull
                  ?.place ==
              .counter)
            card.instanceId,
      ];

  for (final seat in PlayerSeat.values) {
    testWidgets('what a tap uses up is red for ${seat.name}', (tester) async {
      final useless = charactersOf(seat)
          .firstWhere((card) => !canCounter(card));
      GameState withUseless(GameState state) {
        final own = seat == .p1 ? state.p1 : state.p2;
        return state.withBoard(
          seat,
          own.copyWith(hand: [...own.hand, useless]),
        );
      }

      final state = withUseless(attacked(seat: seat));
      final counters = [
        for (final card in (seat == .p1 ? state.p1 : state.p2).hand)
          if (card != useless) card.instanceId,
      ];
      expect(counters, isNotEmpty);
      await show(tester, state, seat: seat);
      expect(warned(tester, state, seat), isEmpty);
      // The setting counts at once.
      looks.look = looks.look.withTap(.counter, isOneTap: true);
      await tester.pumpAndSettle();
      expect(warned(tester, state, seat), counters);
      // It is over, or another step.
      answer(
        withUseless(attacked(seat: seat, step: .block, sequence: 41)),
        seat: seat,
      );
      await tester.pumpAndSettle();
      expect(warned(tester, state, seat), isEmpty);

      // The other settings change nothing.
      await show(
        tester,
        state,
        seat: seat,
        oneTap: {
          for (final choice in TapChoice.values)
            if (choice != .counter) choice,
        },
      );
      expect(warned(tester, state, seat), isEmpty);
    });
  }

  testWidgets('a mark can be tapped in a hand of 30 on a small phone', (
    tester,
  ) async {
    final counters = charactersOf(.p1).where(canCounter).toList();
    final hand = [
      for (var i = 0; i < 30; i++)
        CardInstance(
          instanceId: 'many_$i',
          cardId: counters[i % counters.length].cardId,
        ),
    ];
    final state = attacked();
    await show(
      tester,
      state.withBoard(.p1, state.p1.copyWith(hand: hand)),
      size: const Size(280, 653),
      oneTap: {.counter},
    );
    for (final (index, id) in const [(0, 'many_0'), (29, 'many_29')]) {
      final card = _key('hand_$id');
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      final rect = tester.getRect(card);
      final mark = tester.getRect(
        find.descendant(of: card, matching: _key('tile_counter_mark')),
      );
      // It hardly reaches over the card before it.
      expect(rect.left - mark.left, lessThan(1));
      await tester.tapAt(Offset(rect.left + 3, mark.center.dy));
      expect(sent(), hasLength(1), reason: 'card $index');
      expect((sent().last as PlayCounterCardAction).handInstanceId, id);
      repo.sentMessages.clear();
      await tester.pump(const Duration(seconds: 3));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a double tap uses only one Counter', (tester) async {
    final state = attacked();
    final [first, second, ...] = state.p1.hand;
    await show(tester, state, oneTap: {.counter});
    await tester.tap(_key('hand_${first.instanceId}'));
    await tester.pump(const Duration(milliseconds: 60));
    // The match answers at once, and another card is below the pointer.
    answer(attacked(sequence: 41));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(_key('hand_${second.instanceId}'));
    await tester.pump();
    expect(sent(), hasLength(1));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(_key('hand_${second.instanceId}'));
    expect(sent(), hasLength(2));
    await tester.pumpAndSettle();
  });

  testWidgets('no card is tapped before the server answers', (tester) async {
    final hand = attacked().p1.hand;
    await show(tester, attacked(), oneTap: {.counter});
    Future<void> tapFirst() async {
      await tester.tap(_key('hand_${hand.first.instanceId}'));
      await tester.pump(const Duration(milliseconds: 500));
    }

    await tapFirst();
    await tapFirst();
    expect(sent(), hasLength(1));
    // It is refused.
    repo.emit(
      const MatchActionRejectedMessage(
        code: .invalidDeck,
        message: 'No.',
        currentSequence: 40,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tapFirst();
    expect(sent(), hasLength(2));
    // The answer gets lost.
    await tapFirst();
    expect(sent(), hasLength(2));
    await tester.pump(const Duration(seconds: 2));
    await tapFirst();
    expect(sent(), hasLength(3));
    await tester.pumpAndSettle();
  });

  testWidgets('one tap plays a card, but only reads one that cannot be '
      'played', (tester) async {
    final card = charactersOf(.p1)[5];
    await show(tester, turn(), oneTap: {.play});
    await tap(tester, 'hand_${card.instanceId}');
    expect(sent().single, isA<PlayCardAction>());

    await show(
      tester,
      turn().withBoard(.p1, turn().p1.copyWith(activeEnergy: 0)),
      oneTap: {.play},
    );
    await tap(tester, 'hand_${card.instanceId}');
    expect(sent(), isEmpty);
    expect((cubit.state as TableActive).selectedHandInstanceId, isNotNull);
  });

  testWidgets('who gives Energy does not play a card with one tap', (
    tester,
  ) async {
    await show(tester, turn(), oneTap: {.play});
    await tap(tester, 'attach_energy');
    await tap(tester, 'hand_${charactersOf(.p1)[5].instanceId}');
    expect(sent(), isEmpty);
  });

  testWidgets('one tap takes a card of a search', (tester) async {
    await show(tester, search(), oneTap: {.search});
    expect(_key('pick_confirm'), findsNothing);
    expect(_key('pick_hint'), findsOneWidget);
    expect(_key('take_none'), findsOneWidget);
    // This one cannot be taken, only read.
    await tap(tester, 'pick_${revealed[0].instanceId}');
    expect(sent(), isEmpty);
    await tester.longPress(_key('pick_${revealed[3].instanceId}'));
    await tester.pumpAndSettle();
    expect(sent(), isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(_key('pick_${revealed[3].instanceId}'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(
      (sent().single as SelectRevealedCardAction).chosenInstanceId,
      revealed[3].instanceId,
    );
    // The next question comes in the middle of a double tap.
    answer(search(sequence: 41));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(_key('pick_${revealed[1].instanceId}'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(sent(), hasLength(1));
    // A card that was refused can be tapped again.
    for (final count in [2, 3]) {
      await tap(tester, 'pick_${revealed[1].instanceId}');
      expect(sent(), hasLength(count));
      repo.emit(
        const MatchActionRejectedMessage(
          code: .invalidDeck,
          message: 'No.',
          currentSequence: 40,
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  });

  for (final size in const [Size(1920, 1000), Size(390, 780)]) {
    testWidgets('all cards of a search are taken together at $size', (
      tester,
    ) async {
      final [a, b] = [revealed[1].instanceId, revealed[3].instanceId];
      List<String> taken() =>
          (sent().single as SelectRevealedCardsAction).chosenInstanceIds;
      final state = search(takesSeveral: true);
      // One tap for one card says nothing about several.
      await show(tester, state, size: size, oneTap: {.search});
      expect(find.text('Take cards'), findsOneWidget);
      expect(find.text('0 / 2'), findsOneWidget);
      await tap(tester, 'pick_$b');
      await tap(tester, 'pick_$a');
      expect(find.text('2 / 2'), findsOneWidget);
      expect(sent(), isEmpty);
      await tap(tester, 'pick_confirm');
      expect(taken(), [b, a]);

      // One of them can be enough.
      await show(tester, state, size: size);
      await tap(tester, 'pick_$a');
      await tap(tester, 'pick_confirm');
      expect(taken(), [a]);

      await show(tester, state, size: size);
      await tap(tester, 'take_none');
      expect(
        (sent().single as SelectRevealedCardAction).chosenInstanceId,
        isNull,
      );

      // The last one confirms them.
      await show(tester, state, size: size, oneTap: {.several});
      await tap(tester, 'pick_$a');
      expect(sent(), isEmpty);
      await tap(tester, 'pick_$b');
      expect(taken(), [a, b]);
    });
  }

  testWidgets('cards of a search for Life say where they will lie', (
    tester,
  ) async {
    final [a, b] = [revealed[1].instanceId, revealed[3].instanceId];
    final state = search(takesSeveral: true, toLife: true);
    await show(
      tester,
      state.withBoard(
        .p1,
        state.p1.copyWith(life: start.p1.deck.skip(20).take(3).toList()),
      ),
      oneTap: {.several},
    );
    expect(find.textContaining('The first one goes on top'), findsOneWidget);
    await tap(tester, 'pick_$b');
    await tap(tester, 'pick_$a');
    expect(find.text('Top'), findsOneWidget);
    expect(find.text('2nd'), findsOneWidget);
    // The player sees the order before it counts.
    expect(sent(), isEmpty);
    await tap(tester, 'pick_confirm');
    expect((sent().single as SelectRevealedCardsAction).chosenInstanceIds, [
      b,
      a,
    ]);
  });

  testWidgets('a search for different names takes no two of one', (
    tester,
  ) async {
    final state = search(takesSeveral: true, differentNames: true);
    final prompt = state.pendingPrompt! as SelectFromRevealedPrompt;
    final twins = [
      for (final id in prompt.eligibleInstanceIds)
        CardInstance(instanceId: id, cardId: revealed[1].cardId),
    ];
    await show(
      tester,
      state.copyWith(
        pendingPrompt: SelectFromRevealedPrompt(
          player: .p1,
          sourceInstanceId: prompt.sourceInstanceId,
          revealedCards: twins,
          eligibleInstanceIds: prompt.eligibleInstanceIds,
          picksLeft: 2,
          differentNames: true,
        ),
      ),
    );
    // So it is as if it was for one card, and another tap chooses another one.
    expect(find.text('Take a card'), findsOneWidget);
    await tap(tester, 'pick_${twins[0].instanceId}');
    await tap(tester, 'pick_${twins[1].instanceId}');
    await tap(tester, 'pick_confirm');
    expect((sent().single as SelectRevealedCardsAction).chosenInstanceIds, [
      twins[1].instanceId,
    ]);
  });

  GameState fromTrash({required int max}) {
    final trash = start.p1.deck.skip(20).take(3).toList();
    final state = asking([for (final card in trash) card.instanceId], max: max);
    return state.withBoard(.p1, state.p1.copyWith(trash: trash));
  }

  testWidgets('one tap chooses one card of the trash', (tester) async {
    final state = fromTrash(max: 1);
    final id = state.p1.trash.first.instanceId;
    await show(tester, state);
    await tap(tester, 'pick_$id');
    expect(sent(), isEmpty);
    expect(_key('pick_confirm'), findsOneWidget);

    await show(tester, state, oneTap: {.elsewhere});
    await tap(tester, 'pick_$id');
    expect((sent().single as SelectTargetsAction).targetInstanceIds, [id]);
  });

  testWidgets('the last of several cards of the trash confirms them', (
    tester,
  ) async {
    final state = fromTrash(max: 2);
    final [a, b, ...] = [for (final card in state.p1.trash) card.instanceId];
    await show(tester, state, oneTap: {.several});
    await tap(tester, 'pick_$a');
    // It can be one, too, or another one after all.
    await tap(tester, 'pick_$a');
    await tap(tester, 'pick_$b');
    expect(sent(), isEmpty);
    expect(tester.widget<InkButton>(_key('pick_confirm')).onPressed, isNotNull);
    await tap(tester, 'pick_$a');
    expect((sent().single as SelectTargetsAction).targetInstanceIds, [b, a]);
  });

  testWidgets('the last of several cards on the table confirms them', (
    tester,
  ) async {
    final [a, b, ...] = [
      for (final card in turn().p1.characters) card.instanceId,
    ];
    await show(tester, asking([a, b], max: 2));
    await tap(tester, 'card_$a');
    await tap(tester, 'card_$b');
    expect(sent(), isEmpty);
    await tap(tester, 'confirm_targets');
    expect(sent(), hasLength(1));

    // There are only two, so nobody can choose a third one.
    await show(tester, asking([a, b], max: 3), oneTap: {.several});
    await tap(tester, 'card_$a');
    expect(sent(), isEmpty);
    await tap(tester, 'card_$b');
    expect((sent().single as SelectTargetsAction).targetInstanceIds, [a, b]);
  });

  for (final size in const [
    Size(1920, 1000),
    Size(1100, 800),
    Size(390, 780),
    Size(844, 390),
  ]) {
    testWidgets('one card on the table can need to be confirmed at $size', (
      tester,
    ) async {
      final a = turn().p1.characters.first.instanceId;
      final b = turn().p1.hand.first.instanceId;
      await show(tester, asking([a, b]), size: size);
      await tap(tester, 'card_$a');
      expect(sent(), hasLength(1));

      await show(tester, asking([a, b]), size: size, oneTap: {});
      expect(_key('confirm_tap'), findsNothing);
      await tap(tester, 'card_$a');
      // Another card takes the place of the first one.
      await tap(tester, 'hand_$b');
      expect(sent(), isEmpty);
      expect(_key('confirm_tap').hitTestable(), findsOneWidget);
      await tap(tester, 'confirm_tap');
      expect((sent().single as SelectTargetsAction).targetInstanceIds, [b]);

      // A second tap is as good as the button.
      await show(tester, asking([a, b]), size: size, oneTap: {});
      await tap(tester, 'card_$a');
      await tap(tester, 'card_$a');
      expect((sent().single as SelectTargetsAction).targetInstanceIds, [a]);
    });

    testWidgets('a block can need to be confirmed at $size', (tester) async {
      final state = attacked(step: .block);
      final id = state.p1.characters.first.instanceId;
      await show(tester, state, size: size);
      await tap(tester, 'card_$id');
      expect(sent().single, isA<DeclareBlockerAction>());

      await show(tester, state, size: size, oneTap: {});
      await tap(tester, 'card_$id');
      expect(sent(), isEmpty);
      expect(_key('no_block').hitTestable(), findsOneWidget);
      await tap(tester, 'confirm_tap');
      expect((sent().single as DeclareBlockerAction).blockerInstanceId, id);
    });

    testWidgets('an attack can need to be confirmed at $size', (tester) async {
      final [a, b, ...] = [
        for (final card in turn().p1.characters) card.instanceId,
      ];
      final foe = start.p2.leader.instanceId;
      await show(tester, turn(), size: size);
      await tap(tester, 'card_$a');
      await tap(tester, 'card_$foe');
      expect(sent().single, isA<DeclareAttackAction>());

      await show(tester, turn(), size: size, oneTap: {});
      await tap(tester, 'card_$a');
      await tap(tester, 'card_$foe');
      expect(_key('confirm_tap').hitTestable(), findsOneWidget);
      // Another attacker needs a target of its own.
      await tap(tester, 'card_$b');
      expect(_key('confirm_tap'), findsNothing);
      await tap(tester, 'card_$foe');
      expect(sent(), isEmpty);
      await tap(tester, 'confirm_tap');
      final attack = sent().single as DeclareAttackAction;
      expect(attack.attackerInstanceId, b);
      expect(attack.targetInstanceId, foe);
    });

    testWidgets('making room can need to be confirmed at $size', (
      tester,
    ) async {
      final state = turn(characters: 5, hand: [charactersOf(.p1)[6]]);
      final leaving = state.p1.characters[2].instanceId;
      await show(tester, state, size: size, oneTap: {.play});
      await tap(tester, 'hand_${state.p1.hand.single.instanceId}');
      expect(_key('room_banner'), findsOneWidget);
      await tap(tester, 'card_$leaving');
      await tap(tester, 'cancel_room');
      expect(_key('confirm_tap'), findsNothing);

      await tap(tester, 'hand_${state.p1.hand.single.instanceId}');
      expect(_key('confirm_tap'), findsNothing);
      await tap(tester, 'card_$leaving');
      expect(sent(), isEmpty);
      await tap(tester, 'confirm_tap');
      expect(
        (sent().single as PlayCardAction).trashCharacterInstanceId,
        leaving,
      );
    });
  }

  testWidgets('what is not confirmed can be let go', (tester) async {
    final id = turn().p1.characters.first.instanceId;
    await show(tester, asking([id]), oneTap: {});
    await tap(tester, 'card_$id');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_key('confirm_tap'), findsNothing);
    // The match goes on, and asks the same again.
    await tap(tester, 'card_$id');
    answer(asking([id]).copyWith(sequence: 41));
    await tester.pumpAndSettle();
    expect(_key('confirm_tap'), findsNothing);
    expect(sent(), isEmpty);
  });

  testWidgets('a token of Energy can need to be confirmed', (tester) async {
    const ids = [ReturnEnergyEffect.active, ReturnEnergyEffect.rested];
    await show(tester, asking(ids, min: 1));
    await tap(tester, 'target_${ids.last}');
    expect(sent(), hasLength(1));

    await show(tester, asking(ids, min: 1), oneTap: {});
    await tap(tester, 'target_${ids.last}');
    expect(sent(), isEmpty);
    await tap(tester, 'confirm_tap');
    expect((sent().single as SelectTargetsAction).targetInstanceIds, [
      ids.last,
    ]);
  });

  testWidgets('a change of the setting counts in the match that goes on', (
    tester,
  ) async {
    await show(tester, attacked());
    looks.look = looks.look.withTap(.counter, isOneTap: true);
    await tester.pumpAndSettle();
    await tap(tester, 'hand_${attacked().p1.hand.first.instanceId}');
    expect(sent(), hasLength(1));
  });
}
