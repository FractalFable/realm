import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

const _large = Size(1920, 1080);

void main() {
  final catalog = buildStarterCatalog();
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
            leader: start.p1.leader.copyWith(attachedEnergy: energyOnLeader),
            characters: [character],
          ),
        )
        .copyWith(
          phase: .main,
          turnNumber: 3,
          activePlayer: .p1,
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
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return repo;
  }

  ConfirmAbilityPrompt mayUse(CardInstance card) => ConfirmAbilityPrompt(
    PendingTrigger(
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
        expectOn(tester, 'a1', button);
        // What it is about stays beside the table.
        expect(find.textContaining('Use the ability of'), findsOneWidget);
        await tester.tap(_key(button));
        await tester.pumpAndSettle();
        expect(
          lastSent(repo),
          isA<ConfirmAbilityAction>().having((a) => a.use, 'use', use),
        );
      }
    });
  }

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

  testWidgets('a chosen card has the abilities that it can use now', (
    tester,
  ) async {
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
    expect(_key(activate), findsNothing);
    await tester.tap(_key('corsair_card_$leader'));
    await tester.pumpAndSettle();
    expectOn(tester, leader, activate);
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
  });
}
