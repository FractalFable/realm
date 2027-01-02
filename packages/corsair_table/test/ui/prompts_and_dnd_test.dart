import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../with_energy_button.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  late CardCatalog catalog;
  late DeckList redDeck;
  late DeckList blueDeck;

  setUp(() {
    catalog = buildStarterCatalog();
    redDeck = buildStarterDeck(.red);
    blueDeck = buildStarterDeck(.blue);
  });

  Future<void> pumpTable(
    WidgetTester tester,
    TableCubit cubit, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(1280, 800),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      withEnergyButton(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> startTurn3Goldfish(TableCubit cubit) async {
    await cubit.startGoldfish(playerDeck: redDeck);
    while (cubit.state is TableActive &&
        (cubit.state as TableActive).projectedState.pendingPrompt != null) {
      final prompt =
          ((cubit.state as TableActive).projectedState.pendingPrompt!
                  as VisiblePrompt)
              .prompt;
      if (prompt is ChooseTurnOrderPrompt) {
        await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
      } else if (prompt is MulliganPrompt) {
        await cubit.submitAction(const MulliganAction(keepHand: true));
      }
    }
    await cubit
        .endTurn(); // Turn 1 -> Turn 2 (goldfish passes) -> Turn 3 (3 Energy).
  }

  testWidgets(
    'the cards on the table are the choice, and the banner counts them',
    (tester) async {
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'prompt-test');

      final engine = GameEngine(catalog);
      final initial = engine
          .createMatch(
            matchId: 'prompt-test',
            p1Deck: redDeck,
            p2Deck: blueDeck,
            seed: 5,
          )
          .valueOrNull!;
      final p1LeaderId = initial.p1.leader.instanceId;
      final p2LeaderId = initial.p2.leader.instanceId;
      final withMultiPrompt = initial.copyWith(
        pendingPrompt: SelectTargetsPrompt(
          player: .p1,
          sourceInstanceId: p1LeaderId,
          abilityId: 'test_ability',
          candidateInstanceIds: [p1LeaderId, p2LeaderId],
          minTargets: 2,
          maxTargets: 2,
          pendingEffect: const RestTargetEffect(
            target: TargetFilter(owner: .any, zone: .leaderOrCharacter),
            maxTargets: 2,
          ),
        ),
      );

      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(withMultiPrompt, .p1),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await pumpTable(tester, cubit);

      expect(_key('corsair_prompt_step_title'), findsOneWidget);
      expect(find.text('Choose 2 cards to rest'), findsOneWidget);
      expect(find.text('0 / 2'), findsOneWidget);

      await tester.tap(_key('corsair_card_$p1LeaderId'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);

      await tester.tap(_key('corsair_card_$p2LeaderId'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      await tester.tap(_key('corsair_confirm_targets'));
      await tester.pumpAndSettle();
      expect(
        repo.sentMessages.whereType<SubmitMatchActionMessage>().last.action,
        isA<SelectTargetsAction>().having(
          (a) => a.targetInstanceIds,
          'targets',
          [p1LeaderId, p2LeaderId],
        ),
      );
    },
  );

  testWidgets('asks whether to use an optional ability, and names hand cards', (
    tester,
  ) async {
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'optional-test');
    final initial = GameEngine(catalog)
        .createMatch(
          matchId: 'optional-test',
          p1Deck: redDeck,
          p2Deck: blueDeck,
          seed: 5,
        )
        .valueOrNull!;
    const inHand = TargetFilter(owner: .self, zone: .hand);
    final card = initial.p1.deck.first;
    final inPlay = initial.p1.deck.lastWhere(
      (c) => catalog.of(c).type == .character,
    );
    var asked = initial.sequence;
    Future<void> show(PendingPrompt prompt) async {
      final state = initial
          .withBoard(
            .p1,
            initial.p1.copyWith(hand: [card], characters: [inPlay]),
          )
          .copyWith(pendingPrompt: prompt, sequence: ++asked);
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(state, .p1),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(
      ConfirmAbilityPrompt(
        PendingTrigger(
          controller: .p1,
          sourceInstanceId: initial.p1.leader.instanceId,
          sourceCardId: initial.p1.leader.cardId,
          abilityId: 'a',
          trigger: .endOfTurn,
          effects: const [DrawCardsEffect(1)],
        ),
      ),
    );
    await pumpTable(tester, cubit);
    final leader = catalog.require(initial.p1.leader.cardId).nameWithId;
    expect(find.text('Use the ability of $leader?'), findsOneWidget);
    await tester.tap(_key('corsair_use_ability'));
    await tester.pumpAndSettle();
    expect(
      repo.sentMessages.whereType<SubmitMatchActionMessage>().last.action,
      isA<ConfirmAbilityAction>().having((a) => a.use, 'use', isTrue),
    );

    await show(
      ConfirmAbilityPrompt(
        PendingTrigger(
          controller: .p1,
          sourceInstanceId: initial.p1.leader.instanceId,
          sourceCardId: initial.p1.leader.cardId,
          abilityId: 'a',
          trigger: .insteadOfKo,
          effects: const [],
          saves: initial.p1.leader.instanceId,
        ),
      ),
    );
    expect(
      find.text('Use the ability of $leader to keep $leader in play?'),
      findsOneWidget,
    );

    await show(
      ConfirmAbilityPrompt(
        PendingTrigger(
          controller: .p1,
          sourceInstanceId: initial.p1.leader.instanceId,
          sourceCardId: initial.p1.leader.cardId,
          abilityId: 'a',
          trigger: .insteadOfKo,
          costs: const [TrashSelfCost()],
          effects: const [],
          saves: initial.p1.leader.instanceId,
        ),
      ),
    );
    expect(
      find.text('Let $leader leave play by its own ability instead?'),
      findsOneWidget,
    );

    // The card that asks is not always the one that leaves.
    final (asker, leaver) = (initial.p1.leader, inPlay);
    await show(
      ConfirmAbilityPrompt(
        PendingTrigger(
          controller: .p1,
          sourceInstanceId: asker.instanceId,
          sourceCardId: asker.cardId,
          abilityId: 'a',
          trigger: .insteadOfKo,
          costs: const [
            CardsCost(
              kind: .moveCards,
              target: TargetFilter(owner: .self, zone: .character),
              count: 1,
              to: .deckBottom,
            ),
          ],
          effects: const [],
          saves: leaver.instanceId,
        ),
      ),
    );
    expect(
      find.text(
        'Use the ability of ${catalog.require(asker.cardId).nameWithId} to '
        'let ${catalog.require(leaver.cardId).nameWithId} leave play in '
        'another way?',
      ),
      findsOneWidget,
    );

    // What pays for the others is not one of those that stay.
    final other = initial.p2.leader;
    await show(
      ConfirmAbilityPrompt(
        PendingTrigger(
          controller: .p1,
          sourceInstanceId: initial.p1.leader.instanceId,
          sourceCardId: initial.p1.leader.cardId,
          abilityId: 'a',
          trigger: .insteadOfKo,
          costs: const [TrashSelfCost()],
          effects: const [],
          saves: initial.p1.leader.instanceId,
          savesToo: [other.instanceId],
        ),
      ),
    );
    expect(
      find.text(
        'Use the ability of $leader to keep '
        '${catalog.require(other.cardId).nameWithId} in play?',
      ),
      findsOneWidget,
    );

    await show(
      ChooseOptionPrompt(
        player: .p1,
        controller: .p2,
        sourceInstanceId: initial.p1.leader.instanceId,
        abilityId: 'a',
        labels: const ['Draw 2', 'Trash 1'],
      ),
    );
    expect(find.text('$leader: Choose One'), findsOneWidget);
    expect(find.text('Draw 2'), findsOneWidget);
    await tester.tap(find.text('Trash 1'));
    await tester.pumpAndSettle();
    expect(
      repo.sentMessages.whereType<SubmitMatchActionMessage>().last.action,
      isA<ChooseOptionAction>().having((a) => a.index, 'index', 1),
    );

    await show(
      ChooseOptionPrompt(
        player: .p1,
        controller: .p1,
        sourceInstanceId: initial.p1.leader.instanceId,
        abilityId: 'a',
        labels: const ['Add 1 Energy', 'Add no Energy'],
        howMany: true,
      ),
    );
    expect(find.text('$leader: How Many?'), findsOneWidget);
    await tester.tap(find.text('Add no Energy'));
    await tester.pumpAndSettle();
    expect(
      repo.sentMessages.whereType<SubmitMatchActionMessage>().last.action,
      isA<ChooseOptionAction>().having((a) => a.index, 'index', 1),
    );

    // About a card that gets something, and with many answers.
    final opposing = catalog.require(initial.p2.leader.cardId).nameWithId;
    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      await pumpTable(tester, cubit, size: size);
      await show(
        ChooseOptionPrompt(
          player: .p1,
          controller: .p1,
          sourceInstanceId: initial.p1.leader.instanceId,
          abilityId: 'a',
          labels: [
            for (final n in ['4', '3', '2', '1', 'no']) 'Attach $n Energy',
          ],
          howMany: true,
          targetId: initial.p2.leader.instanceId,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('$opposing: How Many?'), findsWidgets);
      expect(_key('corsair_option_0').hitTestable(), findsOneWidget);
      expect(_key('corsair_option_4').hitTestable(), findsOneWidget);
    }
    await pumpTable(tester, cubit);

    final [first, second, third, ...] = initial.p1.deck;
    await show(
      ArrangeCardsPrompt(
        player: .p1,
        sourceInstanceId: initial.p1.leader.instanceId,
        abilityId: 'a',
        owner: .p1,
        life: false,
        cards: [first, second, third],
        toBottom: true,
      ),
    );
    expect(find.text('Your Deck'), findsOneWidget);
    // It fits on a phone, too.
    await tester.binding.setSurfaceSize(const Size(360, 640));
    await tester.pumpAndSettle();
    for (final part in ['top', first.instanceId, 'bottom']) {
      expect(_key('corsair_arrange_$part').hitTestable(), findsOneWidget);
    }
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_arrange_bottom'));
    await tester.pumpAndSettle();
    // By tapping the card and then its place,
    await tester.tap(_key('corsair_arrange_${third.instanceId}'));
    await tester.pump();
    await tester.tap(_key('corsair_arrange_${second.instanceId}'));
    await tester.pump();
    // or by dragging it there.
    final from = tester.getCenter(_key('corsair_arrange_${first.instanceId}'));
    await tester.timedDragFrom(
      from,
      tester.getCenter(_key('corsair_arrange_${second.instanceId}')) - from,
      const Duration(milliseconds: 250),
    );
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_arrange_done'));
    await tester.pumpAndSettle();
    final arranged =
        repo.sentMessages.whereType<SubmitMatchActionMessage>().last.action
            as ArrangeCardsAction;
    expect(arranged.top, isEmpty);
    expect(arranged.bottom, [
      third.instanceId,
      second.instanceId,
      first.instanceId,
    ]);

    await show(
      ArrangeCardsPrompt(
        player: .p1,
        sourceInstanceId: initial.p1.leader.instanceId,
        abilityId: 'a',
        owner: .p1,
        life: false,
        cards: [first, second],
        toBottom: false,
        atBottom: true,
      ),
    );
    expect(find.text('Bottom of Your Deck'), findsOneWidget);
    expect(find.text('Bottom'), findsOneWidget);
    expect(_key('corsair_arrange_bottom'), findsNothing);

    await show(
      ArrangeCardsPrompt(
        player: .p1,
        sourceInstanceId: initial.p1.leader.instanceId,
        abilityId: 'a',
        owner: .p1,
        life: true,
        cards: [first, second],
        toBottom: false,
        firstToDeck: true,
      ),
    );
    expect(find.text('Your Life'), findsOneWidget);
    expect(find.text('The first card goes on top of the deck'), findsOneWidget);
    expect(find.text('Top of deck'), findsOneWidget);
    expect(find.text('Top Life'), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(360, 640));
    await tester.pumpAndSettle();
    expect(_key('corsair_arrange_done').hitTestable(), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpAndSettle();

    await show(
      SelectTargetsPrompt(
        player: .p1,
        sourceInstanceId: initial.p1.leader.instanceId,
        abilityId: 'a',
        candidateInstanceIds: [card.instanceId],
        minTargets: 1,
        maxTargets: 1,
        pendingEffect: const MoveCardsEffect(target: inHand, to: .trash),
      ),
    );
    expect(find.text('Choose a card to trash'), findsOneWidget);
    await tester.tap(_key('corsair_hand_${card.instanceId}'));
    await tester.pumpAndSettle();
    expect(
      repo.sentMessages.whereType<SubmitMatchActionMessage>().last.action,
      isA<SelectTargetsAction>().having((a) => a.targetInstanceIds, 'targets', [
        card.instanceId,
      ]),
    );
  });

  for (final size in const [Size(390, 844), Size(844, 390), Size(1920, 945)]) {
    testWidgets('the opening hand comes with who goes first at $size', (
      tester,
    ) async {
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'opening-test');
      final initial = GameEngine(catalog)
          .createMatch(
            matchId: 'opening-test',
            p1Deck: redDeck,
            p2Deck: blueDeck,
            seed: 5,
          )
          .valueOrNull!;
      for (final (sequence, first, text) in const [
        (1, PlayerSeat.p1, 'You go first'),
        (2, PlayerSeat.p2, 'You go second'),
      ]) {
        repo.emit(
          MatchSnapshotMessage(
            state: projectGameState(
              initial.copyWith(
                phase: .mulligan,
                firstPlayer: first,
                sequence: sequence,
                pendingPrompt: const MulliganPrompt(player: .p1),
              ),
              .p1,
            ),
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
          ),
        );
        await pumpTable(tester, cubit, size: size);
        expect(tester.takeException(), isNull);
        expect(find.text(text).hitTestable(), findsOneWidget);
        expect(_key('corsair_mulligan').hitTestable(), findsOneWidget);
        expect(_key('corsair_keep_hand').hitTestable(), findsOneWidget);
      }
    });
  }

  testWidgets('supports drag-and-drop for Energy, hand card, and attacker', (
    tester,
  ) async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await startTurn3Goldfish(cubit);
    await pumpTable(tester, cubit);

    final startState = cubit.state as TableActive;
    final ownLeaderId = startState.bottomBoard.leader.instanceId;
    final oppLeaderId = startState.topBoard.leader.instanceId;
    expect(startState.bottomBoard.activeEnergy, greaterThanOrEqualTo(2));

    // 1. Drag Energy onto own Leader, and let it go at its lower edge.
    final energyCenter = tester.getCenter(_key('corsair_attach_energy'));
    final leaderFoot =
        tester.getRect(_key('corsair_card_$ownLeaderId')).bottomCenter -
        const Offset(0, 4);
    await tester.timedDragFrom(
      energyCenter,
      leaderFoot - energyCenter,
      const Duration(milliseconds: 250),
    );
    await tester.pumpAndSettle();
    expect((cubit.state as TableActive).bottomBoard.leader.attachedEnergy, 1);

    // 2. Drag a playable hand card onto own board zone.
    final afterEnergy = cubit.state as TableActive;
    final playableIds = afterEnergy.legalHints?.playableHandIds ?? const {};
    if (playableIds.isNotEmpty) {
      final handId = playableIds.first;
      await tester.ensureVisible(_key('corsair_hand_$handId'));
      await tester.pumpAndSettle();
      final handCenter = tester.getCenter(_key('corsair_hand_$handId'));
      final dropCenter = tester.getCenter(_key('corsair_drop_zone'));
      // Up, out of the hand, and a bit to the side: along it, a finger scrolls.
      await tester.timedDragFrom(
        handCenter,
        Offset(40, dropCenter.dy - handCenter.dy),
        const Duration(milliseconds: 250),
      );
      await tester.pumpAndSettle();
      expect(
        (cubit.state as TableActive).bottomBoard.visibleHand!.any(
          (c) => c.instanceId == handId,
        ),
        isFalse,
      );
    }

    // 3. Drag ready own Leader onto opponent Leader to declare an attack.
    final atkCenter = tester.getCenter(_key('corsair_card_$ownLeaderId'));
    final targetCenter = tester.getCenter(_key('corsair_card_$oppLeaderId'));
    await tester.timedDragFrom(
      atkCenter,
      targetCenter - atkCenter,
      const Duration(milliseconds: 250),
    );
    await tester.pumpAndSettle();
    expect((cubit.state as TableActive).bottomBoard.leader.rested, isTrue);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets(
      'renders prompt headers cleanly (${brightness.name}, 0x${seed.toRadixString(16)}, $size)',
      (tester) async {
        final cubit = TableCubit(catalog: catalog);
        addTearDown(cubit.close);
        await cubit.startGoldfish(playerDeck: redDeck);
        await pumpTable(
          tester,
          cubit,
          brightness: brightness,
          seed: seed,
          size: size,
        );
        expect(tester.takeException(), isNull);
        expect(_key('corsair_prompt_step_title'), findsOneWidget);
        expect(_key('corsair_go_first').hitTestable(), findsOneWidget);
      },
    );
  }
}
