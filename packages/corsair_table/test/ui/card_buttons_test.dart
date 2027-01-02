import 'dart:io';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_buttons.dart';
import 'package:corsair_table/src/ui/card_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../with_energy_button.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

const _large = Size(1920, 1080);

const _drum = CardUpgrade(
  id: 'drum',
  name: 'War Drum',
  text: '[Activate: Main] [Once Per Turn] Draw 1 card.',
  abilities: [
    CardAbility(
      id: 'drum',
      trigger: .activateMain,
      oncePerTurn: true,
      effects: [DrawCardsEffect(1)],
    ),
  ],
);

final _tower = CardDefinition(
  id: 'TEST-TOWER',
  name: 'Test Tower',
  type: .stage,
  colors: const {.blue},
  cost: 1,
  abilities: const [
    CardAbility(
      id: 'own',
      trigger: .activateMain,
      oncePerTurn: true,
      effects: [DrawCardsEffect(2)],
    ),
  ],
);

void main() {
  final starter = buildStarterCatalog().manifest;
  final catalog = CardCatalog.fromManifest(
    CardPackManifest(
      packId: starter.packId,
      name: starter.name,
      version: starter.version,
      resourceLabel: starter.resourceLabel,
      cards: [
        ...starter.cards,
        upgradedCard(_tower, const [_drum]),
        CardDefinition(
          id: 'TEST-STAGE',
          name: 'Test Harbor',
          type: .stage,
          colors: const {.blue},
          cost: 1,
          abilities: const [
            CardAbility(
              id: 'one',
              trigger: .activateMain,
              costs: [RestSelfCost()],
              effects: [DrawCardsEffect(1)],
            ),
            CardAbility(
              id: 'two',
              trigger: .activateMain,
              oncePerTurn: true,
              effects: [DrawCardsEffect(2)],
            ),
          ],
        ),
      ],
    ),
  );
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'buttons',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;
  final leader = start.p1.leader.instanceId;
  final character = CardInstance(instanceId: 'a1', cardId: 'EX01-002');
  final hand = start.p1.deck.sublist(1, 8);

  // The font of tests is twice as wide as ours.
  setUpAll(() async {
    final loader = FontLoader(RealmTexts.sans);
    for (final file in Directory('../realm_ui/fonts').listSync()) {
      if (file is File && file.path.contains('Sans')) {
        loader.addFont(file.readAsBytes().then(ByteData.sublistView));
      }
    }
    await loader.load();
  });

  var sequence = start.sequence;

  /// The table in the main phase, with a Character and maybe a question.
  Future<FakeMatchSessionRepository> pump(
    WidgetTester tester, {
    PendingPrompt? prompt,
    Size size = _large,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    double textScale = 1,
    ActiveBattle? battle,
    int energyOnLeader = 0,
    bool isLeaderRested = false,
    CardInstance? stage,
    PlayerSeat turnOf = .p1,
    List<CardInstance>? characters,
  }) async {
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'buttons');
    final state = start
        .withBoard(
          .p1,
          start.p1.copyWith(
            leader: start.p1.leader.copyWith(
              attachedEnergy: energyOnLeader,
              rested: isLeaderRested,
            ),
            characters: characters ?? [character],
            stage: stage,
            activeEnergy: 2,
            hand: hand,
          ),
        )
        .copyWith(
          phase: .main,
          turnNumber: 3,
          activePlayer: turnOf,
          sequence: ++sequence,
          pendingPrompt: prompt,
          clearPrompt: prompt == null,
          battle: battle,
        );
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(state, .p1),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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
    return repo;
  }

  ConfirmAbilityPrompt mayUse(CardInstance card, {String? saves}) =>
      ConfirmAbilityPrompt(
        PendingTrigger(
          saves: saves,
          controller: .p1,
          sourceInstanceId: card.instanceId,
          sourceCardId: card.cardId,
          abilityId: 'a',
          trigger: .whenAttacking,
          effects: const [DrawCardsEffect(1)],
        ),
      );

  ChooseOptionPrompt choose(List<String> labels, {String? on}) =>
      ChooseOptionPrompt(
        player: .p1,
        controller: .p1,
        sourceInstanceId: 'a1',
        abilityId: 'a',
        labels: labels,
        targetId: on,
      );

  void expectOn(WidgetTester tester, String card, String button) {
    final place = tester.getRect(_key('corsair_card_$card')).inflate(0.01);
    expect(_key(button).hitTestable(), findsOneWidget);
    expect(place.expandToInclude(tester.getRect(_key(button))), place);
  }

  GameAction lastSent(FakeMatchSessionRepository repo) =>
      repo.sentMessages.whereType<SubmitMatchActionMessage>().last.action;

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, _large),
    (Brightness.dark, 0xFF1B5E20, Size(1366, 768)),
  ]) {
    testWidgets('a card that attacks has its own question at $size', (
      tester,
    ) async {
      for (final (button, use) in const [
        ('corsair_use_ability', true),
        // All of the card is as good as the word on it.
        ('corsair_card_a1', true),
        ('corsair_skip_ability', false),
      ]) {
        final repo = await pump(
          tester,
          prompt: mayUse(character),
          size: size,
          brightness: brightness,
          seed: seed,
          battle: ActiveBattle(
            attackerInstanceId: 'a1',
            targetInstanceId: start.p2.leader.instanceId,
            attackerSeat: .p1,
            defenderSeat: .p2,
            step: .attack,
          ),
        );
        expectOn(tester, 'a1', 'corsair_use_ability');
        expect(find.text('Activate'), findsOneWidget);
        // The picture stays free above it, and the card glows.
        final card = tester.getRect(_key('corsair_card_a1'));
        expect(
          tester.getRect(_key('corsair_use_ability')).top,
          greaterThan(card.top + card.height * 0.7),
        );
        expect(
          tester.widget<BoardCardTile>(_key('corsair_card_a1')).isWaiting,
          isTrue,
        );
        // The question and the way to say no are beside the table.
        expect(find.textContaining('Use the ability of'), findsOneWidget);
        expect(
          tester.getRect(_key('corsair_skip_ability').hitTestable()).left,
          greaterThan(size.width * 0.8),
        );
        if (button == 'corsair_card_a1') {
          await tester.tapAt(card.topCenter + const Offset(0, 40));
        } else {
          await tester.tap(_key(button));
        }
        await tester.pumpAndSettle();
        expect(
          lastSent(repo),
          isA<ConfirmAbilityAction>().having((a) => a.use, 'use', use),
        );
      }
    });
  }

  group('several abilities that wait together', () {
    final second = CardInstance(instanceId: 'a2', cardId: 'EX01-002');
    PendingTrigger waits(
      CardInstance card, {
      bool optional = true,
      String ability = 'a',
      AbilityTrigger trigger = .onOpponentAttack,
    }) => PendingTrigger(
      controller: .p1,
      sourceInstanceId: card.instanceId,
      sourceCardId: card.cardId,
      abilityId: ability,
      trigger: trigger,
      optional: optional,
      effects: const [DrawCardsEffect(1)],
    );
    Matcher sends({required bool use, int? index, bool all = false}) =>
        isA<ConfirmAbilityAction>()
            .having((a) => a.use, 'use', use)
            .having((a) => a.index, 'index', index)
            .having((a) => a.all, 'all', all);

    for (final (brightness, seed, size) in const [
      (Brightness.light, 0xFF6B2D5C, _large),
      (Brightness.dark, 0xFF1B5E20, Size(1366, 768)),
    ]) {
      testWidgets('are all on their cards at $size', (tester) async {
        for (final (button, answer) in [
          ('corsair_use_ability', sends(use: true, index: 0)),
          ('corsair_use_ability_1', sends(use: true, index: 1)),
          ('corsair_card_a2', sends(use: true, index: 1)),
          ('corsair_skip_ability', sends(use: false, all: true)),
        ]) {
          final repo = await pump(
            tester,
            prompt: ConfirmAbilityPrompt(
              waits(character),
              others: [waits(second)],
            ),
            characters: [character, second],
            size: size,
            brightness: brightness,
            seed: seed,
          );
          expectOn(tester, 'a1', 'corsair_use_ability');
          expectOn(tester, 'a2', 'corsair_use_ability_1');
          for (final id in ['a1', 'a2']) {
            expect(
              tester.widget<BoardCardTile>(_key('corsair_card_$id')).isWaiting,
              isTrue,
            );
          }
          expect(find.text('Which ability goes first?'), findsOneWidget);
          expect(find.text('Skip All'), findsOneWidget);
          if (button == 'corsair_card_a2') {
            final card = tester.getRect(_key(button));
            await tester.tapAt(card.topCenter + const Offset(0, 40));
          } else {
            await tester.tap(_key(button));
          }
          await tester.pumpAndSettle();
          expect(lastSent(repo), answer);
        }
      });
    }

    testWidgets('cannot be skipped if all of them have to happen', (
      tester,
    ) async {
      for (final size in const [_large, Size(390, 844)]) {
        await pump(
          tester,
          prompt: ConfirmAbilityPrompt(
            waits(character, optional: false),
            others: [waits(second, optional: false)],
          ),
          characters: [character, second],
          size: size,
        );
        expect(find.text('Which ability goes first?'), findsWidgets);
        expect(_key('corsair_skip_ability'), findsNothing);
      }
    });

    testWidgets('are told apart on one card', (tester) async {
      final repo = await pump(
        tester,
        prompt: ConfirmAbilityPrompt(
          waits(character, trigger: .onPlay),
          others: [waits(character, ability: 'b', trigger: .onPlay)],
        ),
      );
      expect(find.text('On Play 1'), findsOneWidget);
      // A tap beside the buttons does not say which one.
      final card = tester.getRect(_key('corsair_card_a1'));
      await tester.tapAt(card.topCenter + const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);
      await tester.tap(find.text('On Play 2'));
      await tester.pumpAndSettle();
      expect(lastSent(repo), sends(use: true, index: 1));
    });

    testWidgets('say Main for an Event that was played', (tester) async {
      final event = CardInstance(
        instanceId: 'event',
        cardId: catalog.byId.values.firstWhere((c) => c.type == .event).id,
      );
      await pump(
        tester,
        prompt: ConfirmAbilityPrompt(
          waits(character, trigger: .onPlay),
          others: [waits(event, trigger: .onPlay)],
        ),
      );
      for (final (pick, caption) in [(1, 'Main'), (0, 'On Play')]) {
        await tester.tap(_key('corsair_pick_$pick'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(CardPicker),
            matching: find.text(caption),
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('are cards to pick from if one has left play, or is too small '
        'for a button', (tester) async {
      final gone = start.p1.deck.first;
      for (final (other, characters, size, caption) in [
        (gone, [character], _large, "On Opponent's Attack"),
        (
          second,
          [character, second],
          const Size(390, 844),
          'Place 2 on the table',
        ),
      ]) {
        final repo = await pump(
          tester,
          prompt: ConfirmAbilityPrompt(
            waits(character),
            others: [waits(other)],
          ),
          characters: characters,
          size: size,
        );
        expect(_key('corsair_card_buttons'), findsNothing);
        await tester.tap(_key('corsair_pick_1'));
        await tester.pumpAndSettle();
        expect(find.textContaining(caption, findRichText: true), findsWidgets);
        await tester.tap(_key('corsair_pick_confirm'));
        await tester.pumpAndSettle();
        expect(lastSent(repo), sends(use: true, index: 1));

        await tester.tap(_key('corsair_skip_ability').hitTestable());
        await tester.pumpAndSettle();
        expect(lastSent(repo), sends(use: false, all: true));
      }
    });
  });

  testWidgets('a choice is on the card that it is about', (tester) async {
    final repo = await pump(tester, prompt: choose(['Top', 'Bottom']));
    expectOn(tester, 'a1', 'corsair_option_0');
    expectOn(tester, 'a1', 'corsair_option_1');
    await tester.tap(_key('corsair_option_1'));
    await tester.pumpAndSettle();
    expect(
      lastSent(repo),
      isA<ChooseOptionAction>().having((a) => a.index, 'index', 1),
    );
    await pump(tester, prompt: choose(['Top', 'Bottom'], on: leader));
    expectOn(tester, leader, 'corsair_option_0');
    // The opponent's cards can ask, or be what it is about, too.
    final opposing = start.p2.leader.instanceId;
    await pump(tester, prompt: choose(['Top', 'Bottom'], on: opposing));
    expectOn(tester, opposing, 'corsair_option_0');
    expectOn(tester, opposing, 'corsair_option_1');
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, _large),
    (Brightness.dark, 0xFF1B5E20, Size(1366, 768)),
  ]) {
    testWidgets('the card of the hand that a question is about is marked at '
        '$size', (tester) async {
      BoardCardTile tile(CardInstance card) =>
          tester.widget(_key('corsair_hand_${card.instanceId}'));
      Finder sign(CardInstance card) => find.descendant(
        of: _key('corsair_hand_${card.instanceId}'),
        matching: _key('corsair_tile_cue'),
      );
      double top(CardInstance card) =>
          tester.getRect(_key('corsair_hand_${card.instanceId}')).top;

      for (final about in [hand.first, hand.last]) {
        final repo = await pump(
          tester,
          prompt: choose([
            'Top of the Deck',
            'Bottom of the Deck',
          ], on: about.instanceId),
          brightness: brightness,
          seed: seed,
          size: size,
        );
        for (final card in hand) {
          expect(tile(card).isAbout, card == about);
          expect(sign(card), card == about ? findsOneWidget : findsNothing);
          if (card != about) expect(top(about), lessThan(top(card)));
        }
        // Not even a corner of it is below its neighbor.
        final place = tester.getRect(_key('corsair_hand_${about.instanceId}'));
        await tester.tapAt(place.centerRight - const Offset(4, 0));
        await tester.pumpAndSettle();
        expect(tile(about).isAbout, isTrue);
        expect(tile(about).selected, isTrue);
        expect(
          repo.sentMessages.whereType<SubmitMatchActionMessage>(),
          isEmpty,
        );
        // The answers are beside the table, and only the question names it.
        expect(_key('corsair_card_buttons'), findsNothing);
        final name = catalog.require(about.cardId).nameWithId;
        expect(find.text('$name: Choose One'), findsOneWidget);
        expect(find.text('Top of the Deck'), findsOneWidget);
        await tester.tap(_key('corsair_option_1'));
        await tester.pumpAndSettle();
        expect(
          lastSent(repo),
          isA<ChooseOptionAction>().having((a) => a.index, 'index', 1),
        );
      }
      await pump(tester, brightness: brightness, seed: seed, size: size);
      expect(hand.any((card) => tile(card).isAbout), isFalse);
    });
  }

  testWidgets('a card in play that a question is about is marked, unless the '
      'answers are on it', (tester) async {
    BoardCardTile tile(String id) => tester.widget(_key('corsair_card_$id'));
    await pump(
      tester,
      prompt: choose([for (var n = 9; n >= 0; n--) 'Give $n'], on: leader),
    );
    expect(tile(leader).isAbout, isTrue);
    expect(tile('a1').isAbout, isFalse);
    await pump(
      tester,
      prompt: choose(['Top of the Deck', 'Bottom of the Deck'], on: leader),
    );
    expect(tile(leader).isAbout, isFalse);
    expect(tile(leader).isWaiting, isTrue);
    expectOn(tester, leader, 'corsair_option_0');
    // One card can save another.
    await pump(tester, prompt: mayUse(character, saves: leader));
    expect(tile(leader).isAbout, isTrue);
    expect(tile('a1').isWaiting, isTrue);
    expect(tile('a1').isAbout, isFalse);
  });

  testWidgets('a panel over the hand names the card that it is about', (
    tester,
  ) async {
    final about = hand.first;
    await pump(
      tester,
      prompt: choose([
        'Top of the Deck',
        'Bottom of the Deck',
      ], on: about.instanceId),
      size: const Size(390, 844),
    );
    final name = catalog.require(about.cardId).nameWithId;
    expect(find.text('$name: Choose One').hitTestable(), findsOneWidget);
    expect(_key('corsair_option_1').hitTestable(), findsOneWidget);
  });

  testWidgets('what does not fit on a card stays beside the table', (
    tester,
  ) async {
    Future<void> expectBeside(
      PendingPrompt prompt,
      String button, {
      Size size = _large,
      double textScale = 1,
    }) async {
      await pump(tester, prompt: prompt, size: size, textScale: textScale);
      expect(_key('corsair_card_buttons'), findsNothing);
      expect(_key(button).hitTestable(), findsOneWidget);
    }

    await expectBeside(
      choose([for (var n = 9; n >= 0; n--) 'Give $n']),
      'corsair_option_9',
    );
    await expectBeside(
      choose(['Draw a card and then put two of the hand below it', 'No']),
      'corsair_option_0',
    );
    await pump(tester, prompt: choose(const []));
    expect(_key('corsair_card_buttons'), findsNothing);
    expect(find.textContaining('Choose One').hitTestable(), findsOneWidget);
    // A card that is no longer in play has no place for them.
    await expectBeside(mayUse(start.p1.deck.first), 'corsair_use_ability');
    for (final (size, textScale) in const [
      (Size(390, 844), 1.0),
      (Size(844, 390), 1.0),
      (Size(1280, 800), 2.0),
    ]) {
      await expectBeside(
        mayUse(character),
        'corsair_use_ability',
        size: size,
        textScale: textScale,
      );
    }
  });

  testWidgets('a card has the abilities that it can use now', (tester) async {
    const activate = 'corsair_board_activate_ex01_001_main';
    // One that cannot be used is beside the table, and not in the way.
    await pump(tester);
    await tester.tap(_key('corsair_card_$leader'));
    await tester.pumpAndSettle();
    expect(_key('corsair_card_buttons'), findsNothing);
    expect(
      tester.widget<RealmButton>(_key(activate).hitTestable()).onPressed,
      isNull,
    );

    final repo = await pump(tester, energyOnLeader: 1);
    // It is there before the card is chosen, and nothing moves for it.
    final sparks = _key('corsair_card_sparks');
    expectOn(tester, leader, activate);
    expect(find.text('Activate'), findsOneWidget);
    expect(sparks, findsNothing);
    expect(tester.getSize(_key(activate)).height, greaterThanOrEqualTo(48));
    await tester.pump(const Duration(seconds: 3));
    // Only the border of the board still moves: 2.4 of every 4 seconds are
    // without a frame.
    var still = 0;
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (!tester.binding.hasScheduledFrame) still++;
    }
    expect(still, greaterThanOrEqualTo(40));

    final before = tester.element(_key(activate));
    await tester.tap(_key('corsair_card_$leader'));
    await tester.pumpAndSettle();
    expectOn(tester, leader, activate);
    // It grows, and is not another one.
    expect(tester.element(_key(activate)), same(before));
    expect(find.text('Activate'), findsOneWidget);
    expect(sparks, findsOneWidget);
    // Nobody waits for that, and another tap on the card lets go of it.
    expect(
      tester.widget<BoardCardTile>(_key('corsair_card_$leader')).isWaiting,
      isFalse,
    );
    await tester.tapAt(
      tester.getRect(_key('corsair_card_$leader')).topCenter +
          const Offset(0, 40),
    );
    await tester.pumpAndSettle();
    expect(sparks, findsNothing);
    expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);
    // One tap is enough, and the card below does not take it as well.
    await tester.tap(_key(activate));
    await tester.pumpAndSettle();
    expect(
      tester.widget<BoardCardTile>(_key('corsair_card_$leader')).selected,
      isFalse,
    );
    expect(
      repo.sentMessages.whereType<SubmitMatchActionMessage>().single.action,
      isA<ActivateAbilityAction>().having(
        (a) => a.sourceInstanceId,
        'card',
        leader,
      ),
    );
  });

  testWidgets('abilities are only on cards while they can be used', (
    tester,
  ) async {
    const buttons = 'corsair_card_buttons';
    final stage = CardInstance(instanceId: 'stage', cardId: 'TEST-STAGE');
    await pump(tester, energyOnLeader: 1, stage: stage);
    expect(_key(buttons), findsNWidgets(2));
    // Not in the turn of the opponent, nor while something else is asked.
    await pump(tester, energyOnLeader: 1, stage: stage, turnOf: .p2);
    expect(_key(buttons), findsNothing);
    await pump(
      tester,
      energyOnLeader: 1,
      stage: stage,
      prompt: mayUse(character),
    );
    expect(_key(buttons), findsOneWidget);
    expectOn(tester, 'a1', 'corsair_use_ability');
    // A card that gets Energy is tapped anywhere.
    await pump(tester, energyOnLeader: 1, stage: stage);
    await tester.tap(_key('corsair_attach_energy'));
    await tester.pumpAndSettle();
    expect(_key(buttons), findsNothing);
    await tester.tap(_key('corsair_attach_energy'));
    await tester.pumpAndSettle();
    expect(_key(buttons), findsNWidgets(2));
  });

  for (final (brightness, seed, size, textScale) in const [
    (Brightness.light, 0xFF6B2D5C, Size(393, 852), 1.0),
    (Brightness.dark, 0xFF1B5E20, Size(393, 852), 1.3),
    (Brightness.dark, 0xFF6B2D5C, Size(280, 653), 1.3),
    (Brightness.light, 0xFF1B5E20, Size(852, 393), 1.0),
  ]) {
    testWidgets('a small card has a button too at $size, x$textScale', (
      tester,
    ) async {
      const activate = 'corsair_board_activate_ex01_001_main';
      const several = 'corsair_board_abilities';
      const buttons = 'corsair_card_buttons';
      final stage = CardInstance(instanceId: 'stage', cardId: 'TEST-STAGE');
      Future<FakeMatchSessionRepository> show({
        CardInstance? stage,
        int energy = 1,
        bool rested = false,
        PlayerSeat turnOf = .p1,
        PendingPrompt? prompt,
      }) => pump(
        tester,
        stage: stage,
        energyOnLeader: energy,
        isLeaderRested: rested,
        turnOf: turnOf,
        prompt: prompt,
        size: size,
        brightness: brightness,
        seed: seed,
        textScale: textScale,
      );

      // None that cannot be used, and none while something else goes on.
      await show(energy: 0);
      expect(_key(buttons), findsNothing);
      await show(turnOf: .p2);
      expect(_key(buttons), findsNothing);
      await show(prompt: mayUse(character));
      expect(_key(buttons), findsNothing);

      // One tap uses it, also after an attack.
      for (final rested in [false, true]) {
        final repo = await show(rested: rested);
        expect(find.text('Activate'), findsOneWidget);
        if (!rested) expectOn(tester, leader, activate);
        await tester.tap(_key(activate));
        await tester.pumpAndSettle();
        expect(
          lastSent(repo),
          isA<ActivateAbilityAction>().having(
            (a) => a.sourceInstanceId,
            'card',
            leader,
          ),
        );
      }

      // The middle of the card still chooses it. Then the button is only below.
      final repo = await show();
      final card = tester.getRect(_key('corsair_card_$leader'));
      await tester.tapAt(card.center);
      await tester.pumpAndSettle();
      expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);
      expect(_key(buttons), findsNothing);
      expect(
        tester.widget<RealmButton>(_key(activate).hitTestable()).onPressed,
        isNotNull,
      );

      // Which of several is asked below, also for the last one that is left.
      for (final used in [
        const <String>{},
        const {'two'},
      ]) {
        final repo = await show(
          energy: 0,
          stage: stage.copyWith(usedOncePerTurnAbilityIds: used),
        );
        expectOn(tester, 'stage', several);
        await tester.tap(_key(several));
        await tester.pumpAndSettle();
        expect(
          repo.sentMessages.whereType<SubmitMatchActionMessage>(),
          isEmpty,
        );
        expect(_key(several), findsNothing);
        await tester.tap(_key('corsair_board_activate_one'));
        await tester.pumpAndSettle();
        expect(
          lastSent(repo),
          isA<ActivateAbilityAction>().having((a) => a.abilityId, 'id', 'one'),
        );
      }
    });
  }

  testWidgets('two copies of a card on a phone each use their own ability', (
    tester,
  ) async {
    const activate = 'corsair_board_activate_ex01_001_main';
    final copies = [
      for (final id in ['c1', 'c2'])
        CardInstance(instanceId: id, cardId: 'EX01-001', attachedEnergy: 1),
    ];
    Finder on(String id) => find.descendant(
      of: find.ancestor(
        of: _key('corsair_card_$id'),
        matching: find.byType(CardButtons),
      ),
      matching: _key(activate),
    );
    Matcher uses(String id) => isA<ActivateAbilityAction>().having(
      (a) => a.sourceInstanceId,
      'card',
      id,
    );
    for (final (isBelow, used) in [(false, 'c2'), (true, 'c1')]) {
      final repo = await pump(
        tester,
        characters: copies,
        size: const Size(393, 852),
      );
      expect(_key(activate), findsNWidgets(2));
      // One is chosen, so its button is below, and the other keeps its own.
      await tester.tapAt(tester.getCenter(_key('corsair_card_c1')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(on('c1'), findsNothing);
      await tester.tap(
        isBelow
            ? find.byWidgetPredicate(
                (w) => w is RealmButton && w.key == const ValueKey(activate),
              )
            : on('c2'),
      );
      await tester.pumpAndSettle();
      expect(lastSent(repo), uses(used));
    }
  });

  testWidgets('a card with two abilities asks which one', (tester) async {
    final stage = CardInstance(instanceId: 'stage', cardId: 'TEST-STAGE');
    final repo = await pump(tester, stage: stage);
    expect(find.text('Activate'), findsOneWidget);
    await tester.tap(_key('corsair_board_abilities'));
    await tester.pumpAndSettle();
    expect(repo.sentMessages.whereType<SubmitMatchActionMessage>(), isEmpty);
    expect(_key('corsair_board_abilities'), findsNothing);
    expectOn(tester, 'stage', 'corsair_board_activate_one');
    await tester.tap(_key('corsair_board_activate_two'));
    await tester.pumpAndSettle();
    expect(
      lastSent(repo),
      isA<ActivateAbilityAction>().having((a) => a.abilityId, 'id', 'two'),
    );
    // Once one of them is used up, there is nothing to ask, but the
    // button still says which one is left.
    await pump(
      tester,
      stage: stage.copyWith(usedOncePerTurnAbilityIds: const {'two'}),
    );
    expect(_key('corsair_board_abilities'), findsNothing);
    expectOn(tester, 'stage', 'corsair_board_activate_one');
    expect(find.text('Activate (Rest Self)'), findsOneWidget);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, _large),
    (Brightness.dark, 0xFF1B5E20, Size(1366, 768)),
    // The buttons are not on the card.
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
  ]) {
    testWidgets('each button says which effect it is at $size', (tester) async {
      const own = 'corsair_board_activate_own';
      const drum = 'corsair_board_activate_drum.0';
      final stage = CardInstance(
        instanceId: 'stage',
        cardId: upgradedCard(_tower, const [_drum]).id,
      );
      void expectSays(String button, String label) => expect(
        find.descendant(of: _key(button), matching: find.text(label)),
        findsOneWidget,
      );
      Future<FakeMatchSessionRepository> choose(CardInstance stage) async {
        final repo = await pump(
          tester,
          stage: stage,
          size: size,
          brightness: brightness,
          seed: seed,
        );
        await tester.tapAt(
          tester.getRect(_key('corsair_card_stage')).topCenter +
              const Offset(0, 10),
        );
        await tester.pumpAndSettle();
        return repo;
      }

      final repo = await choose(stage);
      expectSays(own, 'Stage Effect');
      expectSays(drum, 'War Drum');
      await tester.tap(_key(drum));
      await tester.pumpAndSettle();
      expect(
        lastSent(repo),
        isA<ActivateAbilityAction>().having((a) => a.abilityId, 'id', 'drum.0'),
      );
      // The one that is left still says which it is.
      await choose(stage.copyWith(usedOncePerTurnAbilityIds: const {'drum.0'}));
      expectSays(own, 'Stage Effect');
      expectSays(drum, 'War Drum · Used');
      await choose(stage.copyWith(usedOncePerTurnAbilityIds: const {'own'}));
      expectSays(own, 'Stage Effect · Used');
      expectSays(drum, 'War Drum');
    });
  }

  testWidgets('a button waits until its card has arrived', (tester) async {
    const activate = 'corsair_board_abilities';
    final repo = await pump(tester);
    void show({required bool isPlayed}) {
      final card = CardInstance(instanceId: 'p1_new', cardId: 'TEST-STAGE');
      final state = start
          .withBoard(
            .p1,
            start.p1.copyWith(
              hand: [...hand, if (!isPlayed) card],
              stage: isPlayed ? card : null,
            ),
          )
          .copyWith(
            phase: .main,
            turnNumber: 3,
            activePlayer: .p1,
            sequence: ++sequence,
            clearPrompt: true,
          );
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(state, .p1),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
    }

    show(isPlayed: false);
    await tester.pumpAndSettle();
    show(isPlayed: true);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_key(activate), findsOneWidget);
    expect(_key(activate).hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(_key(activate).hitTestable(), findsOneWidget);
  });

  testWidgets('a card can be dragged by its button, and gets Energy there', (
    tester,
  ) async {
    const activate = 'corsair_board_activate_ex01_001_main';
    final repo = await pump(tester, energyOnLeader: 1);
    await tester.timedDragFrom(
      tester.getCenter(_key(activate)),
      tester.getCenter(_key('corsair_card_${start.p2.leader.instanceId}')) -
          tester.getCenter(_key(activate)),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(
      lastSent(repo),
      isA<DeclareAttackAction>().having(
        (a) => a.attackerInstanceId,
        'attacker',
        leader,
      ),
    );

    final other = await pump(tester, energyOnLeader: 1);
    final energy = tester.getCenter(_key('corsair_attach_energy'));
    await tester.timedDragFrom(
      energy,
      tester.getCenter(_key(activate)) - energy,
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(lastSent(other), isA<AttachEnergyAction>());
  });

  testWidgets('sparks rise with each beat, unless people want less motion', (
    tester,
  ) async {
    final sparks = _key('corsair_card_sparks');
    await pump(tester);
    expect(sparks, findsNothing);
    await pump(tester, prompt: mayUse(character));
    expect(sparks, findsOneWidget);
    // They rest, and come again.
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    expect(sparks, findsNothing);
    expect(_key('corsair_use_ability').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('buttons have the colors of their card, and a refusal does not', (
    tester,
  ) async {
    List<Color> fills(String key) {
      final faces = tester
          .widgetList<AnimatedContainer>(
            find.descendant(
              of: _key(key),
              matching: find.byType(AnimatedContainer),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>();
      return faces.map((face) => face.gradient).nonNulls.single.colors;
    }

    final yes = CardButtonLook.of(catalog.require(character.cardId).colors)
        .fills;
    final no = CardButtonLook.refusal.fills;
    expect(yes, isNot(no));
    await pump(tester, prompt: choose(['Yes', 'No']));
    expect(fills('corsair_option_0'), yes);
    expect(fills('corsair_option_1'), no);
    await pump(tester, prompt: choose(['Active', 'None']));
    expect(fills('corsair_option_0'), yes);
    expect(fills('corsair_option_1'), no);
    // A name can begin like a refusal.
    await pump(tester, prompt: choose(['North', 'Now']));
    expect(fills('corsair_option_0'), yes);
    expect(fills('corsair_option_1'), yes);
    await pump(tester, prompt: mayUse(character));
    expect(fills('corsair_use_ability'), yes);
  });

  testWidgets('the question about a card has the colors of the card', (
    tester,
  ) async {
    InkPlate paper() => tester.widget<InkPlate>(
      find
          .ancestor(
            of: _key('corsair_prompt_step_title'),
            matching: find.byType(InkPlate),
          )
          .first,
    );
    Color words() =>
        tester.widget<Text>(_key('corsair_prompt_step_title')).style!.color!;
    const wide = Size(1920, 945);
    // On the board, and gone from it.
    for (final card in [character, start.p1.deck.first]) {
      final look = CardButtonLook.of(catalog.require(card.cardId).colors);
      for (final prompt in [
        mayUse(card),
        if (card == character) choose(['Yes', 'No']),
      ]) {
        await pump(tester, prompt: prompt, size: wide);
        expect(paper().fills, look.fills);
        expect(words(), look.ink);
        expect(paper().isWaiting, card != character);
      }
    }

    // Two abilities of one card, and then of two cards.
    final second = start.p1.deck.firstWhere(
      (card) =>
          card.cardId != character.cardId &&
          catalog.require(card.cardId).type == .character,
    );
    for (final other in [character, second]) {
      await pump(
        tester,
        prompt: ConfirmAbilityPrompt(
          mayUse(character).trigger,
          others: [mayUse(other).trigger],
        ),
        characters: [character, second],
        size: wide,
      );
      expect(
        paper().fills,
        other == character
            ? CardButtonLook.of(catalog.require(character.cardId).colors).fills
            : isNull,
      );
    }
  });

  test('buttons have the colors of their card, and words that can be read', () {
    double contrast(Color a, Color b) {
      final (x, y) = (a.computeLuminance() + 0.05, b.computeLuminance() + 0.05);
      return x > y ? x / y : y / x;
    }

    for (final one in CardColor.values) {
      for (final other in CardColor.values) {
        final look = CardButtonLook.of({one, other});
        for (final fill in look.fills) {
          expect(
            contrast(fill, look.ink),
            greaterThan(4.5),
            reason: '$one $other',
          );
        }
        for (final color in {one, other}) {
          final shown = [...look.fills, look.edge];
          final accents = [
            cardColorAccent(color, .light),
            cardColorAccent(color, .dark),
          ];
          expect(shown.any(accents.contains), isTrue, reason: '$one $other');
          expect(look.glows, contains(accents.last));
        }
        // A button of two colors goes from one to the other.
        if (one != other) {
          expect(look.fills, hasLength(2));
          expect(look.fills.toSet(), hasLength(2));
        }
      }
    }
    for (final fill in CardButtonLook.refusal.fills) {
      expect(contrast(fill, CardButtonLook.refusal.ink), greaterThan(4.5));
    }
    for (final kind in InkButtonKind.values) {
      expect(contrast(kind.color, kind.text), greaterThan(4.5));
      expect(contrast(kind.color, kind.edge), greaterThan(1.4));
    }
    // A card can have none.
    final none = CardButtonLook.of(const {});
    expect(none.fills, CardButtonLook.of(const {.black}).fills);
    expect(none.glows, isNotEmpty);
  });
}
