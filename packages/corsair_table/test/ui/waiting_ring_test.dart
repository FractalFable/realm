import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final catalog = buildStarterCatalog();
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'ring',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 1,
      )
      .valueOrNull!;
  final asked = start.copyWith(
    pendingPrompt: const MulliganPrompt(player: .p1),
  );

  /// The leader of player 2 attacks that of player 1, who has [counter] more.
  GameState attack({int counter = 0, BattleStep step = .counter}) =>
      start.copyWith(
        activePlayer: .p2,
        phase: .main,
        clearPrompt: true,
        battle: ActiveBattle(
          attackerSeat: .p2,
          attackerInstanceId: start.p2.leader.instanceId,
          defenderSeat: .p1,
          targetInstanceId: start.p1.leader.instanceId,
          step: step,
          counterPowerBonus: counter,
        ),
      );

  Future<void> Function(GameState state, {ViewerRole viewer}) open(
    WidgetTester tester, {
    required Size size,
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
  }) {
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    var isOpen = false;
    return (state, {viewer = .p1}) async {
      if (!isOpen) {
        isOpen = true;
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await cubit.joinOnlineMatch(matchId: 'ring');
        await tester.pumpWidget(
          RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: color,
            ),
            brightness: brightness,
            home: BlocProvider.value(
              value: cubit,
              child: const GameTableScreen(),
            ),
          ),
        );
      }
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(state, viewer),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pump();
      await tester.pump();
    };
  }

  /// The color of the only ring that is on, or `null` if none is.
  Color? ringOf(WidgetTester tester) {
    final rings = tester
        .widgetList<WaitingRing>(find.byType(WaitingRing))
        .where((ring) => ring.isOn)
        .map((ring) => ring.color)
        .toList();
    expect(rings.length, lessThan(2));
    if (rings.isNotEmpty) return rings.first;
    // On a wide page, the paper with a question on it swells.
    final plates = tester
        .widgetList<InkPlate>(find.byType(InkPlate))
        .where((plate) => plate.isWaiting)
        .toList();
    expect(plates.length, lessThan(2));
    return plates.firstOrNull?.accent;
  }

  /// The colors around what is asked. On a wide page, those of ink, also for
  /// the round button: ink is dark in every theme.
  RealmColors colorsOf(WidgetTester tester) {
    final ink = find.byType(InkPlate);
    return tester
        .element(
          ink.evaluate().isEmpty ? find.byType(GameTableScreen) : ink.first,
        )
        .colors;
  }

  for (final (size, brightness, color) in const [
    (Size(1920, 1080), Brightness.dark, 0xFF0B6E4F),
    (Size(1280, 800), Brightness.light, 0xFF6B2D5C),
    (Size(1280, 600), Brightness.light, 0xFF6B2D5C),
    (Size(390, 844), Brightness.dark, 0xFF6B2D5C),
  ]) {
    testWidgets('what waits for the player has a ring at $size', (
      tester,
    ) async {
      final show = open(
        tester,
        size: size,
        brightness: brightness,
        color: color,
      );
      await show(asked);
      final colors = colorsOf(tester);
      expect(ringOf(tester), colors.ember);

      // The other player is asked, and then nobody.
      await show(asked, viewer: .p2);
      expect(ringOf(tester), isNull);
      await show(start.copyWith(clearPrompt: true, phase: .main));
      expect(ringOf(tester), isNull);
    });

    testWidgets('what is asked elsewhere has the only ring at $size', (
      tester,
    ) async {
      final show = open(
        tester,
        size: size,
        brightness: brightness,
        color: color,
      );
      Finder onlyRing() => find.byWidgetPredicate(
        (widget) => widget is WaitingRing && widget.isOn,
      );
      Finder inRing(String key) =>
          find.descendant(of: onlyRing(), matching: find.byKey(ValueKey(key)));
      await show(
        start.copyWith(
          pendingPrompt: SelectFromRevealedPrompt(
            player: .p1,
            sourceInstanceId: start.p1.leader.instanceId,
            revealedCards: start.p1.deck.take(3).toList(),
            eligibleInstanceIds: [start.p1.deck.first.instanceId],
          ),
        ),
      );
      expect(onlyRing(), findsOneWidget);
      expect(inRing('corsair_card_panel'), findsOneWidget);
      // Put aside, its button is what brings the player back.
      await tester.tap(find.byKey(const ValueKey('corsair_panel_toggle')));
      await tester.pump();
      expect(onlyRing(), findsNothing);
      final toggle = find.byKey(const ValueKey('corsair_panel_toggle'));
      expect(
        tester
            .widget<InkPlate>(
              find.descendant(of: toggle, matching: find.byType(InkPlate)),
            )
            .isWaiting,
        isTrue,
      );
      expect(ringOf(tester), InkColors.sky);

      // On a card, on a panel, or in the column, but always where the answer is.
      await show(
        start.copyWith(
          pendingPrompt: ChooseOptionPrompt(
            player: .p1,
            controller: .p1,
            sourceInstanceId: start.p1.leader.instanceId,
            abilityId: 'any',
            labels: const ['One', 'Two'],
          ),
        ),
      );
      expect(onlyRing(), findsOneWidget);
      // The options lie above the arrow of an attack, so the card has the ring.
      if (size.width > 1000) {
        final leader = find.byKey(
          ValueKey('corsair_card_${start.p1.leader.instanceId}'),
        );
        expect(
          find.descendant(of: leader, matching: onlyRing()),
          findsOneWidget,
        );
      } else {
        expect(inRing('corsair_option_0'), findsOneWidget);
      }
    });

    testWidgets('a battle is red until it is safe at $size', (tester) async {
      final show = open(
        tester,
        size: size,
        brightness: brightness,
        color: color,
      );
      await show(attack(step: .block));
      final colors = colorsOf(tester);
      expect(ringOf(tester), attackColor);
      // As much power as the attacker is not enough.
      await show(attack());
      expect(find.text('Need +1000 to defend'), findsOneWidget);
      expect(ringOf(tester), attackColor);
      await show(attack(counter: 1000));
      expect(find.text('Defending (+1000)'), findsOneWidget);
      expect(ringOf(tester), colors.leaf);

      // The attacker has nothing to do, and it is not good news for them.
      await show(attack(counter: 1000), viewer: .p2);
      expect(ringOf(tester), isNull);
    });
  }

  for (final (size, brightness, color) in const [
    (Size(1920, 1080), Brightness.dark, 0xFF0B6E4F),
    (Size(390, 844), Brightness.light, 0xFF6B2D5C),
  ]) {
    testWidgets('only cards that can block pulse at $size', (tester) async {
      final show = open(
        tester,
        size: size,
        brightness: brightness,
        color: color,
      );
      final blocker = catalog.manifest.cards
          .firstWhere(
            (card) =>
                card.type == .character &&
                card.keywords.contains(CardKeyword.blocker),
          )
          .id;
      final other = catalog.manifest.cards
          .firstWhere(
            (card) =>
                card.type == .character &&
                !card.keywords.contains(CardKeyword.blocker),
          )
          .id;
      GameState at(BattleStep step) {
        final state = attack(step: step);
        return state.copyWith(
          p1: state.p1.copyWith(
            characters: [
              CardInstance(instanceId: 'p1_ready', cardId: blocker),
              CardInstance(
                instanceId: 'p1_rested',
                cardId: blocker,
                rested: true,
              ),
              CardInstance(instanceId: 'p1_other', cardId: other),
            ],
          ),
        );
      }

      WaitingRing ring(String id) => tester
          .widgetList<WaitingRing>(
            find.descendant(
              of: find.byKey(ValueKey('corsair_card_$id')),
              matching: find.byType(WaitingRing),
            ),
          )
          .single;
      bool pulses(String id) => ring(id).isOn;

      await show(at(.block));
      expect(pulses('p1_ready'), isTrue);
      expect(ring('p1_ready').shape, BlockShape.shield);
      expect(pulses('p1_rested'), isFalse);
      expect(pulses('p1_other'), isFalse);
      expect(pulses(start.p1.leader.instanceId), isFalse);
      // The attacker cannot answer for them.
      await show(at(.block), viewer: .p2);
      // The sides change places, and the card that leaves fades out.
      await tester.pumpAndSettle();
      expect(pulses('p1_ready'), isFalse);
      await show(at(.counter));
      await tester.pumpAndSettle();
      expect(pulses('p1_ready'), isFalse);
    });
  }

  for (final (size, brightness, color) in const [
    (Size(1920, 1080), Brightness.dark, 0xFF0B6E4F),
    (Size(1280, 800), Brightness.light, 0xFF6B2D5C),
    (Size(390, 844), Brightness.dark, 0xFF6B2D5C),
    (Size(568, 320), Brightness.light, 0xFF0B6E4F),
  ]) {
    testWidgets('the powers of a battle are where the sides are at $size', (
      tester,
    ) async {
      final show = open(
        tester,
        size: size,
        brightness: brightness,
        color: color,
      );
      final banner = find.byKey(const ValueKey('corsair_battle_banner'));
      Offset at(Finder finder) =>
          tester.getCenter(find.descendant(of: banner, matching: finder));

      /// Whether [upper] is right above [lower], each beside its sign.
      void expectOrder((String, IconData) upper, (String, IconData) lower) {
        final top = at(find.text(upper.$1));
        final bottom = at(find.text(lower.$1));
        expect(top.dy, lessThan(bottom.dy));
        expect(top.dx, moreOrLessEquals(bottom.dx, epsilon: 2));
        expect(
          at(find.byIcon(upper.$2)).dy,
          moreOrLessEquals(top.dy, epsilon: 2),
        );
        expect(
          at(find.byIcon(lower.$2)).dy,
          moreOrLessEquals(bottom.dy, epsilon: 2),
        );
        expect(tester.takeException(), isNull);
      }

      if (size.width > 1000) {
        // The attacker is on the left, whoever looks at it.
        for (final viewer in const [ViewerRole.p1, ViewerRole.p2]) {
          await show(attack(counter: 1000), viewer: viewer);
          final places = [
            at(find.byIcon(RealmIcons.sword)),
            at(find.text('5000')),
            at(find.text('6000')),
            at(find.byIcon(RealmIcons.shield)),
          ];
          for (var i = 1; i < places.length; i++) {
            expect(places[i].dx, greaterThan(places[i - 1].dx));
          }
          expect(tester.takeException(), isNull);
        }
        return;
      }
      // Player 2 attacks with 5000, and player 1 has 6000 with the counter.
      const attacker = ('5000', RealmIcons.sword);
      const defender = ('6000', RealmIcons.shield);
      await show(attack(counter: 1000));
      expectOrder(attacker, defender);
      await show(attack(counter: 1000), viewer: .p2);
      expectOrder(defender, attacker);
    });
  }

  group('a card', () {
    final card = catalog.manifest.cards.firstWhere(
      (card) => card.type == .character && card.counter > 0,
    );
    Future<WaitingRing> ringOfCard(
      WidgetTester tester,
      PlayerLook look, {
      CardCue cue = .play,
      bool highlighted = true,
      bool selected = false,
      bool isUsedAtOnce = false,
      bool isWaiting = false,
    }) async {
      final looks = PlayerLooks(MemoryAppStorage())..look = look;
      addTearDown(looks.dispose);
      await tester.pumpWidget(
        LookScope(
          looks: looks,
          child: RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF00695C,
            ),
            home: Center(
              child: BoardCardTile(
                definition: card,
                words: catalog.words,
                cue: cue,
                highlighted: highlighted,
                selected: selected,
                isUsedAtOnce: isUsedAtOnce,
                isWaiting: isWaiting,
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      return tester.widget(find.byType(WaitingRing));
    }

    final fire = const PlayerLook().withBorder(
      .usable,
      const BorderLook(style: .fire),
    );

    testWidgets('that can be used glows only if the player wants it', (
      tester,
    ) async {
      expect((await ringOfCard(tester, const PlayerLook())).isOn, isFalse);
      for (final cue in [CardCue.play, CardCue.attack, CardCue.target]) {
        final ring = await ringOfCard(tester, fire, cue: cue);
        expect((ring.isOn, ring.place), (true, BorderPlace.usable));
      }
      expect(
        (await ringOfCard(tester, fire, highlighted: false)).isOn,
        isFalse,
      );
      expect((await ringOfCard(tester, fire, selected: true)).isOn, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('that waits or is used at once has the border for that', (
      tester,
    ) async {
      for (final look in [const PlayerLook(), fire]) {
        final waiting = await ringOfCard(tester, look, isWaiting: true);
        expect((waiting.isOn, waiting.place), (true, BorderPlace.waiting));
        final block = await ringOfCard(tester, look, cue: .block);
        expect((block.isOn, block.place), (true, BorderPlace.waiting));
        final counter = await ringOfCard(
          tester,
          look,
          cue: .counter,
          isUsedAtOnce: true,
        );
        expect((counter.isOn, counter.place), (true, BorderPlace.counter));
      }
      // One that has to be confirmed has it only if the player chose a style.
      final ice = fire.withBorder(.counter, const BorderLook(style: .ice));
      for (final (look, place) in [
        (fire, BorderPlace.usable),
        (ice, BorderPlace.counter),
      ]) {
        final ring = await ringOfCard(tester, look, cue: .counter);
        expect((ring.isOn, ring.place), (true, place));
      }
      final asked = await ringOfCard(
        tester,
        ice,
        cue: .counter,
        isWaiting: true,
      );
      expect((asked.isOn, asked.place), (true, BorderPlace.waiting));
      const plain = PlayerLook();
      expect((await ringOfCard(tester, plain, cue: .counter)).isOn, isFalse);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
