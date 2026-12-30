import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/attack_arrow.dart';
import 'package:corsair_table/src/ui/edge_shapes.dart';
import 'package:corsair_table/src/ui/waiting_ring.dart';
import 'package:flutter/rendering.dart';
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

  testWidgets('the ring pulses, rests, and stands still on demand', (
    tester,
  ) async {
    Future<void> show({bool isOn = true, bool still = false, Color? color}) =>
        tester.pumpWidget(
          RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF6B2D5C,
            ),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: still),
              child: WaitingRing(
                isOn: isOn,
                color: color,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
    bool moves() => tester.binding.hasScheduledFrame;

    await show();
    await tester.pump(const Duration(milliseconds: 300));
    expect(moves(), isTrue);
    await tester.pumpAndSettle();
    expect(moves(), isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(moves(), isTrue);

    // Another color starts at once, also during a rest.
    await tester.pumpAndSettle();
    await show(color: const Color(0xFF00FF00));
    await tester.pump(const Duration(milliseconds: 100));
    expect(moves(), isTrue);

    for (final (isOn, still) in [(false, false), (true, true)]) {
      await show(isOn: isOn, still: still);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect(moves(), isFalse);
    }
  });

  testWidgets('it shines around its child, the strongest at the edge', (
    tester,
  ) async {
    final picture = GlobalKey();
    const color = Color(0xFF00FF00);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Center(
          child: RepaintBoundary(
            key: picture,
            child: const Padding(
              padding: EdgeInsets.all(50),
              child: WaitingRing(
                color: color,
                corners: .all(.circular(10)),
                reach: 20,
                child: SizedBox(
                  width: 100,
                  height: 140,
                  child: ColoredBox(color: Color(0xFFFFFFFF)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final bytes = (await tester.runAsync(() async {
      final image =
          await (picture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
    int alphaAt(int x, int y) => bytes[(y * 200 + x) * 4 + 3];
    int redAt(int x, int y) => bytes[(y * 200 + x) * 4];
    // To all four sides, less and less, and then nothing.
    for (final at in <int Function(int)>[
      (out) => alphaAt(49 - out, 120),
      (out) => alphaAt(150 + out, 120),
      (out) => alphaAt(100, 49 - out),
      (out) => alphaAt(100, 190 + out),
    ]) {
      expect(at(0), greaterThan(180));
      expect(at(10), inInclusiveRange(80, 160));
      expect(at(18), inInclusiveRange(5, 60));
      expect(at(35), 0);
    }
    // White has the most red, so the light on the child has less.
    expect(redAt(60, 120), lessThan(redAt(65, 120)));
    expect(redAt(65, 120), lessThan(redAt(75, 120)));
    expect(redAt(100, 120), 255);
  });

  for (final (style, reach) in [
    for (final style in GlowStyle.values) ...[(style, 20.0), (style, 0.0)],
  ]) {
    testWidgets('it glows with ${style.name} and a reach of $reach', (
      tester,
    ) async {
      final picture = GlobalKey();
      final looks = PlayerLooks(MemoryAppStorage())
        ..look = PlayerLook(borders: {.waiting: BorderLook(style: style)});
      addTearDown(looks.dispose);
      await tester.pumpWidget(
        LookScope(
          looks: looks,
          child: Center(
            child: RepaintBoundary(
              key: picture,
              child: Padding(
                padding: const EdgeInsets.all(50),
                child: WaitingRing(
                  color: const Color(0xFF00FF00),
                  corners: const .all(.circular(10)),
                  reach: reach,
                  child: const SizedBox(width: 100, height: 140),
                ),
              ),
            ),
          ),
        ),
      );

      /// How strong the light is at each place, and how much is outside.
      Future<(int Function(int x, int y), int)> look() async {
        final bytes = (await tester.runAsync(() async {
          final image =
              await (picture.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage();
          final data = await image.toByteData();
          image.dispose();
          return data!.buffer.asUint8List();
        }))!;
        int alphaAt(int x, int y) => bytes[(y * 200 + x) * 4 + 3];
        // The border fades over a pixel, if there is room for it.
        final near = reach > 0 ? 2 : 0;
        var outside = 0;
        for (var y = 0; y < 240; y++) {
          for (var x = 0; x < 200; x++) {
            if (x < 50 - near ||
                x > 149 + near ||
                y < 50 - near ||
                y > 189 + near) {
              outside += alphaAt(x, y);
            }
          }
        }
        return (alphaAt, outside);
      }

      // A quarter of the beat, and then half of it: from the upper right to the
      // right, and across from there.
      await tester.pump(const Duration(milliseconds: 450));
      final (early, outsideEarly) = await look();
      await tester.pump(const Duration(milliseconds: 450));
      final (late, outsideLate) = await look();
      if (style == .lights) {
        final beside = reach > 0 ? 4 : -4;
        expect(late(149 + beside, 125), greaterThan(early(149 + beside, 125)));
        expect(late(50 - beside, 115), greaterThan(early(50 - beside, 115)));
        expect(early(110, 50 - beside), greaterThan(late(110, 50 - beside)));
      }
      // The middle stays free, but for a pale gleam over a card. What is cut off
      // stays empty.
      // Lines of a ball turn over it, and a cut is as bright as light can be.
      if (style == .room && reach > 0) {
        var covered = 0;
        for (var y = 60; y < 180; y++) {
          for (var x = 60; x < 140; x++) {
            if (late(x, y) > 40) covered++;
          }
        }
        expect(covered / (120 * 80), lessThan(0.15));
      } else {
        final gleam = style == .waves && reach > 0 ? 110 : 0;
        expect(late(100, 120), lessThanOrEqualTo(gleam));
      }
      if (reach > 0) {
        expect(outsideEarly, greaterThan(0));
        expect(outsideLate, greaterThan(0));
      } else {
        expect((outsideEarly, outsideLate), (0, 0));
      }

      // Between the beats, only a thin border is left.
      await tester.pumpAndSettle();
      final (rest, outsideRest) = await look();
      expect(rest(148, 120), greaterThan(80));
      expect(outsideRest, 0);
    });
  }

  for (final still in const [false, true]) {
    testWidgets('a shield is around the child, still: $still', (tester) async {
      final picture = GlobalKey();
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Center(
            child: RepaintBoundary(
              key: picture,
              child: const Padding(
                padding: EdgeInsets.all(50),
                child: WaitingRing(
                  color: Color(0xFF00FF00),
                  corners: .all(.circular(10)),
                  reach: 16,
                  shape: .shield,
                  child: SizedBox(width: 100, height: 140),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      final bytes = (await tester.runAsync(() async {
        final image =
            await (picture.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;

      /// The strongest light around a place.
      int lightAt(int x, int y) => [
        for (var dy = -2; dy <= 2; dy++)
          for (var dx = -2; dx <= 2; dx++)
            bytes[((y + dy) * 200 + x + dx) * 4 + 3],
      ].reduce((a, b) => a > b ? a : b);

      // Its sides, and its tip below the middle of the child.
      expect(lightAt(43, 110), greaterThan(80));
      expect(lightAt(156, 110), greaterThan(80));
      expect(lightAt(100, 202), greaterThan(80));
      // It is narrow at the bottom: there, it lies in front of the child.
      expect(lightAt(100, 140), 0);
      expect(lightAt(74, 184), greaterThan(80));
    });
  }

  testWidgets('rings that start one after the other beat together', (
    tester,
  ) async {
    Future<void> show({required bool both}) => tester.pumpWidget(
      Column(
        children: [
          const WaitingRing(
            color: Color(0xFF00FF00),
            child: SizedBox.square(dimension: 50),
          ),
          WaitingRing(
            isOn: both,
            color: const Color(0xFF00FF00),
            child: const SizedBox.square(dimension: 50),
          ),
        ],
      ),
    );
    await show(both: false);
    await tester.pump(const Duration(milliseconds: 1500));
    await show(both: true);
    // The new one joins the beat, and does not start it again.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 20));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);
    // One that comes during a rest waits for the next beat with it.
    await show(both: false);
    await tester.pumpAndSettle();
    await show(both: true);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);
    // With a time of its own, one would always move while the other rests.
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);
    // The other one goes on alone.
    await show(both: false);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('a ring that was never on goes away quietly', (tester) async {
    await tester.pumpWidget(
      const WaitingRing(isOn: false, child: SizedBox.expand()),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('one that is on already turns into a warning', (tester) async {
    /// The color right at the left edge, in the middle of a beat.
    Future<Color> edgeOf(int? warning) async {
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF00695C,
          ),
          home: Center(
            child: RepaintBoundary(
              key: const ValueKey('ring'),
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: WaitingRing(
                  color: Color(warning == null ? 0xFF00C020 : 0xFFFF1F1F),
                  reach: 18,
                  place: warning == null ? .waiting : .counter,
                  seed: warning ?? 0,
                  child: const SizedBox(width: 100, height: 140),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('ring')),
      );
      final bytes = await tester.runAsync<ByteData?>(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data;
      });
      final at = (100 * boundary.size.width.round() + 31) * 4;
      int part(int index) => bytes!.getUint8(at + index);
      return Color.fromARGB(part(3), part(0), part(1), part(2));
    }

    final before = await edgeOf(null);
    expect(before.g, greaterThan(before.r));
    for (final warning in [1, 2]) {
      final after = await edgeOf(warning);
      expect(after.r, greaterThan(after.g + 0.4));
    }
    final again = await edgeOf(null);
    expect(again.g, greaterThan(again.r));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the lightning of a warning moves with every frame', (
    tester,
  ) async {
    final picture = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: picture,
          child: const Padding(
            padding: EdgeInsets.all(30),
            child: WaitingRing(
              color: Color(0xFFFF1F1F),
              reach: 18,
              place: .counter,
              seed: 1,
              child: SizedBox(width: 100, height: 140),
            ),
          ),
        ),
      ),
    );
    Future<Uint8List> look() async => (await tester.runAsync(() async {
      final image =
          await (picture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;

    // In the middle of a beat, the glow stands still, so only the bolts move.
    await tester.pump(const Duration(milliseconds: 450));
    var before = await look();
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final after = await look();
      expect(after, isNot(orderedEquals(before)), reason: 'frame $frame');
      before = after;
    }
    await tester.pumpWidget(const SizedBox());
  });

  /// What is seen of a ring in the look of [looks] or as the app comes.
  Future<Uint8List> Function() showRing(
    WidgetTester tester, {
    required BorderPlace place,
    required BorderLook look,
    bool still = false,
    int seed = 0,
  }) {
    final picture = GlobalKey();
    final looks = PlayerLooks(MemoryAppStorage())
      ..look = const PlayerLook().withBorder(place, look);
    addTearDown(looks.dispose);
    var isShown = false;
    return () async {
      if (!isShown) {
        isShown = true;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: LookScope(
              looks: looks,
              child: Center(
                child: RepaintBoundary(
                  key: picture,
                  child: Padding(
                    padding: const EdgeInsets.all(40),
                    child: WaitingRing(
                      place: place,
                      color: place == .waiting ? null : const Color(0xFF00C020),
                      reach: 16,
                      seed: seed,
                      child: const SizedBox(width: 100, height: 140),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      return (await tester.runAsync(() async {
        final image =
            await (picture.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;
    };
  }

  for (final style in GlowStyle.values.where((style) => style.power != null)) {
    testWidgets('${style.name} moves with every frame and has no end', (
      tester,
    ) async {
      final look = showRing(
        tester,
        place: .usable,
        look: BorderLook(style: style, isSteady: true),
      );
      await look();
      // Longer than several beats with their rests.
      await tester.pump(const Duration(seconds: 7));
      var before = await look();
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final after = await look();
        expect(after, isNot(orderedEquals(before)), reason: 'frame $frame');
        before = after;
      }
      // The frame that was already asked for is the last one.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('cards beside each other do not do the same at once', (
    tester,
  ) async {
    final seen = <Uint8List>[];
    for (final seed in [1, 2]) {
      final look = showRing(
        tester,
        place: .usable,
        look: const BorderLook(style: .rubber),
        seed: seed,
      );
      await look();
      await tester.pump(const Duration(milliseconds: 700));
      seen.add(await look());
      await tester.pumpWidget(const SizedBox());
    }
    expect(seen.first, isNot(orderedEquals(seen.last)));
  });

  testWidgets('a border that moves all the time follows the wish for less', (
    tester,
  ) async {
    var isMoving = false;
    Future<void> show({required bool still}) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: SteadyClock(
          builder: (_, seconds) {
            isMoving = seconds != null;
            return const SizedBox();
          },
        ),
      ),
    );
    for (final still in [false, true, false, true]) {
      await show(still: still);
      // The new clock is there at once, and not with the next change.
      expect(isMoving, !still);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.binding.hasScheduledFrame, !still);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without motion, a border of a power stands still', (
    tester,
  ) async {
    for (final isSteady in [false, true]) {
      final look = showRing(
        tester,
        place: .usable,
        look: BorderLook(style: .fire, color: .blue, isSteady: isSteady),
        still: true,
      );
      final before = await look();
      expect(tester.binding.hasScheduledFrame, isFalse);
      // In the color that was chosen, and not in that of the place.
      const at = (110 * 180 + 42) * 4;
      expect(before[at + 2], greaterThan(before[at + 1]));
      await tester.pumpWidget(const SizedBox());
    }
  });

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
