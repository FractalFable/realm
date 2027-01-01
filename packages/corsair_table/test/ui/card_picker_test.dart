import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_preview.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import '../with_energy_button.dart';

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
  setUpAll(loadRealmFonts);

  final catalog = buildStarterCatalog();
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'picker',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;
  final leader = start.p1.leader.instanceId;
  late FakeMatchSessionRepository repo;

  Future<void> show(
    WidgetTester tester,
    GameState state, {
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int seed = 0xFF00695C,
  }) async {
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'picker');
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(state, .p1),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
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
    expect(tester.takeException(), isNull);
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(_key(key));
    await tester.pumpAndSettle();
  }

  GameAction sent() =>
      repo.sentMessages.whereType<SubmitMatchActionMessage>().single.action;
  bool canConfirm(WidgetTester tester) =>
      tester.widget<InkButton>(_key('corsair_pick_confirm')).onPressed != null;

  final revealed = start.p1.deck.take(5).toList();
  final search = start.copyWith(
    pendingPrompt: SelectFromRevealedPrompt(
      player: .p1,
      sourceInstanceId: leader,
      revealedCards: revealed,
      eligibleInstanceIds: [revealed[1].instanceId, revealed[3].instanceId],
    ),
  );

  testWidgets('a tap on a card reads it, and only a button takes it', (
    tester,
  ) async {
    await show(tester, search);
    await tap(tester, 'corsair_pick_${revealed[0].instanceId}');
    final first = catalog.require(revealed[0].cardId);
    expect(find.textContaining(first.nameWithId), findsOneWidget);
    expect(canConfirm(tester), isFalse);

    await tap(tester, 'corsair_pick_${revealed[1].instanceId}');
    // Another card takes the place of the first one.
    await tap(tester, 'corsair_pick_${revealed[3].instanceId}');
    expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);
    await tap(tester, 'corsair_pick_confirm');
    expect(
      sent(),
      isA<SelectRevealedCardAction>().having(
        (a) => a.chosenInstanceId,
        'chosen',
        revealed[3].instanceId,
      ),
    );
  });

  testWidgets('the cards can be put aside to look at the table', (
    tester,
  ) async {
    await show(tester, search);
    expect(_key('corsair_card_$leader').hitTestable(), findsNothing);
    await tap(tester, 'corsair_panel_toggle');
    expect(_key('corsair_card_$leader').hitTestable(), findsOneWidget);
    expect(_key('corsair_card_panel'), findsNothing);
    await tap(tester, 'corsair_panel_toggle');
    await tap(tester, 'corsair_take_none');
    expect(
      sent(),
      isA<SelectRevealedCardAction>().having(
        (a) => a.chosenInstanceId,
        'chosen',
        isNull,
      ),
    );
  });

  final trigger = start.copyWith(
    pendingPrompt: LifeTriggerPrompt(
      player: .p1,
      lifeCard: CardInstance(
        instanceId: 'life',
        cardId: catalog
            .search()
            .firstWhere((card) => card.triggerText.isNotEmpty)
            .id,
      ),
    ),
  );
  for (final (name, state) in [('cards', search), ('a question', trigger)]) {
    for (final size in const [
      Size(1366, 650),
      Size(844, 390),
      Size(390, 780),
      Size(320, 640),
    ]) {
      testWidgets('the button that puts $name aside stays in its place at '
          '$size', (tester) async {
        await show(tester, state, size: size);
        final place = tester.getRect(_key('corsair_panel_toggle'));
        // A second tap on the same spot brings the panel back.
        await tester.tapAt(place.center);
        await tester.pumpAndSettle();
        expect(_key('corsair_card_panel'), findsNothing);
        expect(tester.getRect(_key('corsair_panel_toggle')), place);
        // The other buttons are gone and take no taps.
        for (final key in [
          'corsair_take_none',
          'corsair_pick_confirm',
          'corsair_activate_trigger',
        ]) {
          expect(_key(key).hitTestable(), findsNothing);
        }
        await tester.tapAt(place.center);
        await tester.pumpAndSettle();
        expect(_key('corsair_card_panel'), findsOneWidget);
        expect(tester.getRect(_key('corsair_panel_toggle')), place);
      });
    }
  }

  testWidgets('cards of the trash are chosen from a panel', (tester) async {
    final trash = start.p1.deck.take(3).toList();
    await show(
      tester,
      start
          .withBoard(.p1, start.p1.copyWith(trash: trash))
          .copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: .p1,
              sourceInstanceId: leader,
              abilityId: 'a',
              candidateInstanceIds: [for (final c in trash) c.instanceId],
              minTargets: 0,
              maxTargets: 2,
              pendingEffect: const MoveCardsEffect(
                target: TargetFilter(owner: .self, zone: .trash),
                to: .hand,
                maxTargets: 2,
              ),
            ),
          ),
    );
    expect(
      find.text('Choose up to 2 cards to return to the hand'),
      findsWidgets,
    );
    for (final card in trash) {
      await tap(tester, 'corsair_pick_${card.instanceId}');
    }
    expect(find.text('2 / 2'), findsOneWidget);
    // The numbers show the order, which counts for cards put into a deck.
    for (final (place, card) in trash.take(2).indexed) {
      expect(
        find.descendant(
          of: find.descendant(
            of: _key('corsair_pick_${card.instanceId}'),
            matching: _key('corsair_tile_cue'),
          ),
          matching: find.text('${place + 1}'),
        ),
        findsWidgets, // The line around it, too.
      );
    }
    await tap(tester, 'corsair_pick_confirm');
    expect(
      sent(),
      isA<SelectTargetsAction>().having((a) => a.targetInstanceIds, 'ids', [
        trash[0].instanceId,
        trash[1].instanceId,
      ]),
    );
  });

  group('filters of many cards', () {
    final trash = start.p1.deck.take(12).toList();
    CardDefinition of(CardInstance card) => catalog.require(card.cardId);
    GameState choosing(List<CardInstance> trash) => start
        .withBoard(.p1, start.p1.copyWith(trash: trash))
        .copyWith(
          pendingPrompt: SelectTargetsPrompt(
            player: .p1,
            sourceInstanceId: leader,
            abilityId: 'a',
            candidateInstanceIds: [for (final c in trash) c.instanceId],
            minTargets: 0,
            maxTargets: 2,
            pendingEffect: const MoveCardsEffect(
              target: TargetFilter(owner: .self, zone: .trash),
              to: .hand,
              maxTargets: 2,
            ),
          ),
        );
    Set<String> shown(WidgetTester tester, List<CardInstance> cards) => {
      for (final card in cards)
        if (_key('corsair_pick_${card.instanceId}').evaluate().isNotEmpty)
          card.instanceId,
    };
    final cost = of(trash.first).cost!;
    final fitting = [
      for (final card in trash)
        if (of(card).cost == cost) card.instanceId,
    ];
    final other = trash.firstWhere((card) => of(card).cost != cost);

    for (final size in const [
      Size(1920, 1080),
      Size(390, 844),
      Size(844, 390),
      Size(280, 653),
    ]) {
      testWidgets('they leave the chosen cards and say how many there are at '
          '$size', (tester) async {
        await show(tester, choosing(trash), size: size);
        Future<void> reach(String key) async {
          await tester.ensureVisible(_key(key));
          await tester.pumpAndSettle();
          await tap(tester, key);
          expect(tester.takeException(), isNull);
        }

        await reach('corsair_pick_${other.instanceId}');
        final width = tester
            .getSize(_key('corsair_pick_${other.instanceId}'))
            .width;
        await reach('corsair_pick_filters');
        expect(
          find.text('Showing 12 of 12 that you can choose.'),
          findsOneWidget,
        );
        final chip = 'corsair_pick_filter_cost_$cost';
        await tester.ensureVisible(_key(chip));
        await tester.pumpAndSettle();
        final place = tester.getTopLeft(_key(chip));
        await tap(tester, chip);
        expect(tester.takeException(), isNull);
        // A second click on the same spot takes it back.
        expect(tester.getTopLeft(_key(chip)), place);
        expect(shown(tester, trash), {...fitting, other.instanceId});
        expect(
          find
              .text('Showing ${fitting.length + 1} of 12 that you can choose.')
              .hitTestable(),
          findsOneWidget,
        );
        expect(
          tester.getSize(_key('corsair_pick_${other.instanceId}')).width,
          width,
        );
        // A card that is let go stays, or the others would move.
        await reach('corsair_pick_${other.instanceId}');
        expect(shown(tester, trash), contains(other.instanceId));
        await reach('corsair_pick_${other.instanceId}');
        await reach('corsair_pick_${fitting.first}');
        // Without the filters, no card is missing.
        await reach('corsair_pick_filters');
        expect(shown(tester, trash), hasLength(12));
        await tap(tester, 'corsair_pick_confirm');
        expect(
          sent(),
          isA<SelectTargetsAction>().having((a) => a.targetInstanceIds, 'ids', [
            other.instanceId,
            fitting.first,
          ]),
        );
      });
    }

    testWidgets('a search counts only what can be taken', (tester) async {
      await show(
        tester,
        start.copyWith(
          pendingPrompt: SelectFromRevealedPrompt(
            player: .p1,
            sourceInstanceId: leader,
            revealedCards: trash,
            eligibleInstanceIds: [trash.first.instanceId, other.instanceId],
          ),
        ),
      );
      await tap(tester, 'corsair_pick_filters');
      await tap(tester, 'corsair_pick_filter_cost_$cost');
      expect(shown(tester, trash), fitting.toSet());
      expect(find.text('Showing 1 of 2 that you can choose.'), findsOneWidget);
      await tap(tester, 'corsair_pick_clear_filters');
      expect(shown(tester, trash), hasLength(12));
    });

    testWidgets('a few cards, or cards that are all alike, have none', (
      tester,
    ) async {
      await show(tester, choosing(trash.take(5).toList()));
      expect(_key('corsair_pick_filters'), findsNothing);
      await show(
        tester,
        choosing([
          for (var i = 0; i < 8; i++)
            CardInstance(instanceId: 'p1_same$i', cardId: trash.first.cardId),
        ]),
      );
      expect(_key('corsair_pick_filters'), findsNothing);
    });
  });

  final characters = [
    for (final card in start.p1.deck)
      if (catalog.require(card.cardId).type == .character) card,
  ];
  final played = characters[5];
  final fullBoard = start
      .withBoard(
        .p1,
        start.p1.copyWith(
          characters: characters.take(5).toList(),
          hand: [played],
          activeEnergy: 10,
          energyDeck: 0,
        ),
      )
      .copyWith(
        clearPrompt: true,
        phase: .main,
        activePlayer: .p1,
        turnNumber: 5,
      );

  for (final size in const [Size(1280, 800), Size(390, 780), Size(844, 390)]) {
    testWidgets('on a full board, a tap on a Character makes room at $size', (
      tester,
    ) async {
      await show(tester, fullBoard, size: size);
      await tap(tester, 'corsair_hand_${played.instanceId}');
      // The second tap plays it.
      await tap(tester, 'corsair_hand_${played.instanceId}');
      expect(_key('corsair_room_banner'), findsOneWidget);
      // Nothing lies over the Characters.
      expect(_key('corsair_selection_tray'), findsNothing);
      await tap(tester, 'corsair_cancel_room');
      expect(_key('corsair_room_banner'), findsNothing);

      await tap(tester, 'corsair_hand_${played.instanceId}');
      await tap(tester, 'corsair_play_card');
      // The Leader cannot go.
      await tester.ensureVisible(_key('corsair_card_$leader'));
      await tap(tester, 'corsair_card_$leader');
      expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);
      final leaving = characters[2].instanceId;
      await tester.ensureVisible(_key('corsair_card_$leaving'));
      await tap(tester, 'corsair_card_$leaving');
      expect(
        sent(),
        isA<PlayCardAction>()
            .having((a) => a.handInstanceId, 'card', played.instanceId)
            .having((a) => a.trashCharacterInstanceId, 'room', leaving),
      );
    });
  }

  testWidgets('who does something else no longer makes room', (tester) async {
    await show(tester, fullBoard);
    await tap(tester, 'corsair_hand_${played.instanceId}');
    await tap(tester, 'corsair_play_card');
    await tap(tester, 'corsair_attach_energy');
    expect(_key('corsair_room_banner'), findsNothing);
    await tap(tester, 'corsair_card_${characters[2].instanceId}');
    await tap(tester, 'corsair_give_energy');
    expect(sent(), isA<AttachEnergyAction>());
  });

  testWidgets('a card of the hand that is only read can be let go', (
    tester,
  ) async {
    await show(tester, fullBoard, size: const Size(390, 780));
    await tap(tester, 'corsair_hand_${played.instanceId}');
    expect(_key('corsair_selection_tray'), findsOneWidget);
    await tap(tester, 'corsair_unselect');
    expect(_key('corsair_selection_tray'), findsNothing);
    expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);
  });

  testWidgets('cards from two places are all chosen in the panel', (
    tester,
  ) async {
    final inHand = start.p1.deck[1];
    final inTrash = start.p1.deck.first;
    await show(
      tester,
      start
          .withBoard(.p1, start.p1.copyWith(hand: [inHand], trash: [inTrash]))
          .copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: .p1,
              sourceInstanceId: leader,
              abilityId: 'a',
              candidateInstanceIds: [inHand.instanceId, inTrash.instanceId],
              minTargets: 0,
              maxTargets: 2,
              pendingEffect: const MoveCardsEffect(
                target: TargetFilter(owner: .self, zone: .trash),
                to: .deckBottom,
                maxTargets: 2,
              ),
            ),
          ),
    );
    await tap(tester, 'corsair_pick_${inTrash.instanceId}');
    await tap(tester, 'corsair_panel_toggle');
    await tap(tester, 'corsair_hand_${inHand.instanceId}');
    await tap(tester, 'corsair_panel_toggle');
    expect(
      find.text('1 / 2 · The last one goes to the bottom'),
      findsOneWidget,
    );
    await tap(tester, 'corsair_pick_${inHand.instanceId}');
    await tap(tester, 'corsair_pick_confirm');
    expect(
      sent(),
      isA<SelectTargetsAction>().having((a) => a.targetInstanceIds, 'ids', [
        inTrash.instanceId,
        inHand.instanceId,
      ]),
    );
  });

  testWidgets('every kind of answer has its color', (tester) async {
    Future<void> expectKinds(
      PendingPrompt prompt,
      Map<String, InkButtonKind> kinds,
    ) async {
      // A phone has all of them in its bar.
      await show(
        tester,
        start.copyWith(pendingPrompt: prompt),
        size: const Size(390, 844),
      );
      for (final MapEntry(:key, :value) in kinds.entries) {
        expect(tester.widget<InkButton>(_key(key)).kind, value, reason: key);
      }
    }

    await expectKinds(const ChooseTurnOrderPrompt(player: .p1), const {
      'corsair_go_first': .go,
      'corsair_go_second': .other,
    });
    await expectKinds(const MulliganPrompt(player: .p1), const {
      'corsair_keep_hand': .go,
      'corsair_mulligan': .other,
    });
    await expectKinds(
      ChooseOptionPrompt(
        player: .p1,
        controller: .p1,
        sourceInstanceId: leader,
        abilityId: 'a',
        labels: const ['2 Energy', '1 Energy', 'No Energy'],
        howMany: true,
      ),
      const {
        'corsair_option_0': .go,
        'corsair_option_1': .go,
        'corsair_option_2': .no,
      },
    );
    await expectKinds(search.pendingPrompt!, const {
      'corsair_take_none': .no,
      'corsair_pick_confirm': .go,
    });
    // Nothing is chosen yet.
    final take = _key('corsair_pick_confirm');
    Color plate() => tester
        .widget<InkPlate>(
          find.descendant(of: take, matching: find.byType(InkPlate)),
        )
        .color;
    expect(plate(), InkColors.ink);
    await tap(tester, 'corsair_pick_${revealed[1].instanceId}');
    expect(plate(), InkColors.yellow);
  });

  for (final brightness in Brightness.values) {
    testWidgets('a question has a color for each answer in $brightness', (
      tester,
    ) async {
      InkButtonKind kindOf(String key) =>
          tester.widget<InkButton>(_key(key)).kind;
      final definition = catalog.search().firstWhere(
        (card) => card.triggerText.isNotEmpty,
      );
      await show(
        tester,
        start.copyWith(
          pendingPrompt: LifeTriggerPrompt(
            player: .p1,
            lifeCard: CardInstance(instanceId: 'life', cardId: definition.id),
          ),
        ),
        brightness: brightness,
      );
      expect(kindOf('corsair_activate_trigger'), InkButtonKind.go);
      expect(kindOf('corsair_add_to_hand'), InkButtonKind.other);
      expect(kindOf('corsair_panel_toggle'), InkButtonKind.other);
      // The text is on ink, whatever the theme is.
      final text = tester.widget<Text>(
        find
            .descendant(
              of: _key('corsair_card_panel'),
              matching: find.descendant(
                of: _cardText(definition.triggerText),
                matching: find.byType(Text),
              ),
            )
            .first,
      );
      expect(text.style!.color!.computeLuminance(), greaterThan(0.5));

      await show(
        tester,
        start.copyWith(
          pendingPrompt: ChooseOptionPrompt(
            player: .p1,
            controller: .p1,
            sourceInstanceId: leader,
            abilityId: 'a',
            labels: const ['Yes', 'No'],
          ),
        ),
        size: const Size(390, 844),
        brightness: brightness,
      );
      expect(kindOf('corsair_option_0'), InkButtonKind.go);
      expect(kindOf('corsair_option_1'), InkButtonKind.no);
      await tap(tester, 'corsair_panel_toggle');
      expect(_key('corsair_option_0').hitTestable(), findsNothing);
      await tap(tester, 'corsair_panel_toggle');
      await tap(tester, 'corsair_option_0');
      expect(
        sent(),
        isA<ChooseOptionAction>().having((it) => it.index, 'index', 0),
      );
    });
  }

  for (final size in const [
    Size(1920, 945),
    Size(1366, 650),
    Size(844, 390),
    Size(390, 844),
  ]) {
    testWidgets('a Life card asks and leaves the table in sight at $size', (
      tester,
    ) async {
      final definition = catalog.search().firstWhere(
        (card) => card.triggerText.isNotEmpty,
      );
      final card = CardInstance(instanceId: 'life', cardId: definition.id);
      await show(
        tester,
        start.copyWith(
          pendingPrompt: LifeTriggerPrompt(player: .p1, lifeCard: card),
        ),
        size: size,
      );
      expect(find.text(definition.nameWithId).hitTestable(), findsOneWidget);
      expect(_cardText(definition.triggerText).hitTestable(), findsWidgets);
      for (final leader in [leader, start.p2.leader.instanceId]) {
        final place = tester.getRect(_key('corsair_card_$leader'));
        // The power is in the upper corner.
        final power = place.topRight + const Offset(-12, 12);
        if (_key('corsair_card_panel').evaluate().isNotEmpty) {
          final panel = tester.getRect(_key('corsair_card_panel'));
          expect(panel.contains(power), isFalse);
        }
      }
      expect(_key('corsair_card_panel'), findsOneWidget);
      // Its picture is large enough to be known by it.
      final picture = tester.getRect(find.byType(LargeCard));
      expect(picture.width, greaterThan(60));
      await tap(tester, 'corsair_activate_trigger');
      expect(
        sent(),
        isA<ResolveLifeTriggerAction>().having(
          (a) => a.activateTrigger,
          'trigger',
          isTrue,
        ),
      );
    });
  }

  for (final size in const [Size(1920, 1009), Size(1280, 560)]) {
    testWidgets('the Life card that asks gets large below the mouse at $size', (
      tester,
    ) async {
      final definition = catalog.search().firstWhere(
        (card) => card.triggerText.isNotEmpty,
      );
      await show(
        tester,
        start.copyWith(
          pendingPrompt: LifeTriggerPrompt(
            player: .p1,
            lifeCard: CardInstance(instanceId: 'life', cardId: definition.id),
          ),
        ),
        size: size,
      );
      final preview = _key('corsair_card_preview');
      final small = tester.getRect(_key('corsair_question_card'));
      final mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      Future<void> hover(Offset place) async {
        await mouse.moveTo(place);
        await tester.pump(CardPreviewHost.delay);
        await tester.pumpAndSettle();
      }

      await hover(small.center);
      expect(tester.widget<CardPreview>(preview).card.definition, definition);
      final large = tester.getRect(preview);
      expect((Offset.zero & size).expandToInclude(large), Offset.zero & size);
      expect(large.overlaps(small), isFalse);
      expect(large.height, greaterThan(small.height * 2));

      await hover(tester.getCenter(_key('corsair_activate_trigger')));
      expect(preview, findsNothing);

      // It goes away together with the card, also if the pointer stays.
      await hover(small.center);
      expect(preview, findsOneWidget);
      await tap(tester, 'corsair_panel_toggle');
      expect(preview, findsNothing);
    });
  }

  testWidgets('a few cards to choose from leave the table in sight', (
    tester,
  ) async {
    await show(tester, search, size: const Size(1920, 945));
    final panel = tester.getRect(_key('corsair_card_panel'));
    expect(panel.top, greaterThan(945 * 0.35));
    expect(
      _key('corsair_card_${start.p2.leader.instanceId}').hitTestable(),
      findsOneWidget,
    );
    for (final card in revealed) {
      final place = tester.getRect(_key('corsair_pick_${card.instanceId}'));
      expect(place.width, greaterThan(150));
      expect(panel.contains(place.topLeft), isTrue);
    }
  });

  GameState searchOf(int count) {
    final cards = [
      for (var i = 0; i < count; i++)
        CardInstance(instanceId: 'r$i', cardId: revealed[i % 5].cardId),
    ];
    return start.copyWith(
      pendingPrompt: SelectFromRevealedPrompt(
        player: .p1,
        sourceInstanceId: leader,
        revealedCards: cards,
        eligibleInstanceIds: [for (final c in cards) c.instanceId],
      ),
    );
  }

  for (final size in const [Size(1920, 1009), Size(1366, 768)]) {
    testWidgets('the panel is as wide as its cards at $size', (tester) async {
      final widths = <int, double>{};
      for (final count in [1, 2, 3, 5, 7, 8, 10, 14, 30]) {
        await show(tester, searchOf(count), size: size);
        final panel = tester.getRect(_key('corsair_card_panel'));
        final cards = [
          for (var i = 0; i < count; i++)
            tester.getRect(_key('corsair_pick_r$i')),
        ];
        final all = cards.reduce((a, b) => a.expandToInclude(b));
        widths[count] = cards.first.width;
        final reason = '$count cards: $all in $panel';
        expect(panel.expandToInclude(all), panel, reason: reason);
        expect(panel.center.dx, closeTo(all.center.dx, 1), reason: reason);
        // The title and the buttons need some width, too.
        final needed = all.width + 32 < 560 ? 560 : all.width + 32;
        expect(panel.width, closeTo(needed, 48), reason: reason);
        expect(panel.width, greaterThanOrEqualTo(560), reason: reason);
        // The title is away from the frame and from the cards.
        final title = tester.getRect(_key('corsair_prompt_step_title'));
        expect(title.top - panel.top, greaterThan(12), reason: reason);
        expect(all.top - title.bottom, greaterThan(16), reason: reason);
        // No row of buttons far below them.
        final buttons = tester.getRect(_key('corsair_take_none'));
        expect(buttons.top - all.bottom, lessThan(110), reason: reason);
      }
      // The fewer they are, the larger. Many get the whole height instead.
      expect(widths[1], greaterThanOrEqualTo(widths[2]!));
      expect(widths[2], greaterThanOrEqualTo(widths[3]!));
      expect(widths[3], greaterThan(widths[5]!));
    });
  }

  for (final size in const [Size(390, 844), Size(844, 390)]) {
    for (final (name, state) in [('cards', search), ('a question', trigger)]) {
      testWidgets('$name keep the room of a phone at $size', (tester) async {
        await show(tester, state, size: size);
        final panel = tester.getRect(_key('corsair_card_panel'));
        final title = tester.getRect(
          // The bar of a phone has one, too.
          find.descendant(
            of: _key('corsair_card_panel'),
            matching: _key('corsair_prompt_step_title'),
          ),
        );
        expect(title.top - panel.top, lessThan(14));
        // Sideways, the column beside the table takes the rest.
        if (state == search) {
          expect(panel.width, greaterThan(size.width * 0.7));
        }
      });
    }
  }

  testWidgets('a question on a monitor keeps its size', (tester) async {
    await show(tester, trigger, size: const Size(1920, 1009));
    final panel = tester.getRect(_key('corsair_card_panel'));
    final title = tester.getRect(_key('corsair_prompt_step_title'));
    expect(panel.width, lessThanOrEqualTo(680));
    expect(title.top - panel.top, lessThan(14));
  });

  for (final count in [1, 3, 5, 14]) {
    testWidgets('$count cards and the buttons fit with large text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester, searchOf(count), size: const Size(1920, 1009));
      final panel = tester.getRect(_key('corsair_card_panel'));
      for (final key in [
        'corsair_take_none',
        'corsair_panel_toggle',
        for (var i = 0; i < count; i++) 'corsair_pick_r$i',
      ]) {
        expect(_key(key).hitTestable(), findsOneWidget, reason: key);
        final place = tester.getRect(_key(key));
        expect(panel.expandToInclude(place), panel, reason: key);
      }
    });
  }

  testWidgets('the table beside a narrow panel can be used', (tester) async {
    await show(tester, searchOf(3), size: const Size(1920, 1009));
    expect(_key('corsair_card_$leader').hitTestable(), findsOneWidget);
  });

  testWidgets('a card of a panel gets large on top of the panel', (
    tester,
  ) async {
    await show(tester, search, size: const Size(1280, 560));
    Future<Color> colorAt(Offset place) async {
      final image = await captureImage(tester.element(find.byType(RealmApp)));
      final bytes = await tester.runAsync(image.toByteData);
      final scale = image.width / 1280;
      final at = place * scale;
      final start = (at.dy.floor() * image.width + at.dx.floor()) * 4;
      return Color.fromARGB(
        255,
        bytes!.getUint8(start),
        bytes.getUint8(start + 1),
        bytes.getUint8(start + 2),
      );
    }

    final first = _key('corsair_pick_${revealed.first.instanceId}');
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(first));
    await tester.pump(CardPreviewHost.delay);
    await tester.pumpAndSettle();
    final preview = _key('corsair_card_preview');
    final panel = tester.getRect(_key('corsair_card_panel'));
    final shared = panel.intersect(tester.getRect(preview));
    expect(shared.width, greaterThan(20));
    final edge = Offset(shared.left + 6, shared.center.dy);
    final shown = await colorAt(edge);

    // A tap reads the card in the panel, and the large one goes away.
    await mouse.down(tester.getCenter(first));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(await colorAt(edge), isNot(shown));
  });

  testWidgets('an attack is not drawn on top of a panel', (tester) async {
    Future<List<int>> panelOf(GameState state) async {
      await show(tester, state, size: const Size(390, 664));
      final panel = tester.getRect(_key('corsair_card_panel'));
      final image = await captureImage(tester.element(find.byType(RealmApp)));
      final bytes = await tester.runAsync(image.toByteData);
      final scale = image.width / 390;
      return [
        for (var y = panel.top + 4; y < panel.bottom; y++)
          for (var x = panel.left; x < panel.right; x++)
            bytes!.getUint32(
              ((y * scale).floor() * image.width + (x * scale).floor()) * 4,
            ),
      ];
    }

    final calm = await panelOf(search);
    final attacked = await panelOf(
      search.copyWith(
        battle: ActiveBattle(
          attackerSeat: .p2,
          attackerInstanceId: start.p2.leader.instanceId,
          defenderSeat: .p1,
          targetInstanceId: leader,
          step: .counter,
        ),
      ),
    );
    expect(listEquals(attacked, calm), isTrue);
  });

  testWidgets('a Life card is shown with what it does', (tester) async {
    final card = start.p1.deck.first;
    await show(
      tester,
      start.copyWith(
        pendingPrompt: LifeTriggerPrompt(player: .p1, lifeCard: card),
      ),
    );
    expect(find.text(catalog.require(card.cardId).nameWithId), findsOneWidget);
    await tap(tester, 'corsair_add_to_hand');
    expect(
      sent(),
      isA<ResolveLifeTriggerAction>().having(
        (a) => a.activateTrigger,
        'trigger',
        isFalse,
      ),
    );
  });

  test('cards get as large as they can', () {
    // Five in a row on a monitor, and three rows on a phone.
    expect(cardWidthFor(5, const Size(1900, 760)), 320);
    expect(cardWidthFor(9, const Size(366, 560)), greaterThan(110));
    // Too many to fit are not made too small to tell.
    expect(cardWidthFor(60, const Size(366, 560)), 88);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 664)),
    (Brightness.dark, 0xFF1B5E20, Size(844, 390)),
  ]) {
    testWidgets('it fits and can be used by all at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(
        tester,
        search,
        size: size,
        brightness: brightness,
        seed: seed,
      );
      for (final card in revealed) {
        final key = _key('corsair_pick_${card.instanceId}');
        expect(key.hitTestable(), findsOneWidget);
      }
      expect(_key('corsair_take_none').hitTestable(), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
