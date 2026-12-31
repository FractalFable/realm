import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/energy_gauge.dart';
import 'package:corsair_table/src/ui/energy_pool.dart';
import 'package:corsair_table/src/ui/energy_pool_art.dart';
import 'package:corsair_table/src/ui/moment_show.dart';
import 'package:corsair_table/src/ui/table_zones.dart';
import 'package:corsair_table/src/ui/waiting_ring.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

final _pool = _key('corsair_energy_pool');

final class _Heard implements SoundOutput {
  final List<(TableSound, double)> all = [];

  Iterable<TableSound> get sounds => all.map((heard) => heard.$1);

  @override
  void prepare() {}

  @override
  void stop({bool onlyWaiting = false}) {}

  @override
  void play(
    TableSound sound, {
    required double volume,
    required Duration after,
    double pitch = 1,
  }) => all.add((sound, pitch));
}

/// How a player gives Energy.
enum _Way { click, all, wheel, drag }

void main() {
  final catalog = buildStarterCatalog();
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'pool',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;

  PlayerBoardState boardOf(PlayerSeat seat) =>
      seat == .p1 ? start.p1 : start.p2;

  List<CardInstance> charactersOf(PlayerSeat seat) => [
    for (final card in boardOf(seat).deck)
      if (catalog.require(card.cardId).type == .character) card,
  ].take(4).toList();

  GameState withEnergy(int active, {int sequence = 40, PlayerSeat of = .p1}) =>
      start
          .withBoard(
            of,
            boardOf(of).copyWith(
              characters: charactersOf(of),
              activeEnergy: active,
              energyDeck: 0,
            ),
          )
          .copyWith(
            phase: .main,
            turnNumber: 5,
            activePlayer: of,
            sequence: sequence,
            clearPrompt: true,
          );

  late FakeMatchSessionRepository repo;
  late TableCubit cubit;
  late PlayerLooks looks;
  late _Heard heard;

  void answer(int energy, {int sequence = 41, PlayerSeat seat = .p1}) =>
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(
            withEnergy(energy, sequence: sequence, of: seat),
            seat == .p1 ? .p1 : .p2,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );

  Future<void> show(
    WidgetTester tester,
    int energy, {
    Size size = const Size(1920, 945),
    EnergyGiving giving = .boom,
    PlayerSeat seat = .p1,
    Brightness brightness = .light,
    int brand = 0xFF00695C,
  }) async {
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    looks = PlayerLooks(MemoryAppStorage())
      ..look = PlayerLook(energyGiving: giving);
    addTearDown(looks.dispose);
    heard = _Heard();
    final sounds = GameSounds(MemoryAppStorage(), output: heard);
    addTearDown(sounds.dispose);
    await cubit.joinOnlineMatch(matchId: 'pool');
    answer(energy, sequence: 40, seat: seat);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      SoundScope(
        sounds: sounds,
        child: LookScope(
          looks: looks,
          child: RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: brand,
            ),
            brightness: brightness,
            home: BlocProvider.value(
              value: cubit,
              child: const GameTableScreen(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    heard.all.clear();
    expect(tester.takeException(), isNull);
  }

  int held(WidgetTester tester) =>
      tester.widgetList<HeldEnergyLayer>(find.byType(HeldEnergyLayer)).isEmpty
      ? 0
      : tester.widget<HeldEnergyLayer>(find.byType(HeldEnergyLayer)).count;

  /// How much the card below the pointer says that it gets.
  int result(WidgetTester tester) =>
      tester.widget<EnergyResult>(find.byType(EnergyResult)).step.amount;

  int inPool(WidgetTester tester) => tester.widget<EnergyPool>(_pool).count;

  List<(String, int)> given() => [
    for (final message
        in repo.sentMessages.whereType<SubmitMatchActionMessage>())
      if (message.action case AttachEnergyAction(
        :final targetInstanceId,
        :final amount,
      ))
        (targetInstanceId, amount),
  ];

  /// The mouse, which is moved in one jump.
  Future<TestGesture> mouseAt(WidgetTester tester, Offset at) async {
    final mouse = await tester.createGesture(kind: .mouse, pointer: 7);
    await mouse.addPointer(location: at);
    addTearDown(mouse.removePointer);
    await tester.pump();
    return mouse;
  }

  /// Nodes for screen readers that are as wide as the page and have nothing in
  /// them. On the web, each one that is not transparent takes every click.
  List<SemanticsNode> inTheWay(WidgetTester tester) {
    final view = tester.binding.renderViews.first;
    final all = <SemanticsNode>[];
    bool visit(SemanticsNode node) {
      if (node.childrenCount == 0 &&
          node.rect.width >= view.size.width * 0.9 &&
          node.rect.height >= view.size.height * 0.5 &&
          node.hitTestBehavior != .transparent) {
        all.add(node);
      }
      node.visitChildren(visit);
      return true;
    }

    visit(view.owner!.semanticsOwner!.rootSemanticsNode!);
    return all;
  }

  Offset cardOf(WidgetTester tester, [int index = 1, PlayerSeat of = .p1]) =>
      tester.getCenter(
        _key('corsair_card_${charactersOf(of)[index].instanceId}'),
      );

  Future<void> rightClick(WidgetTester tester, Offset at) async {
    await tester.tapAt(at, buttons: kSecondaryButton, kind: .mouse);
    await tester.pumpAndSettle();
  }

  testWidgets('each press takes one, and a click on a card gives them all', (
    tester,
  ) async {
    await show(tester, 5);
    expect(_key('corsair_attach_energy'), findsNothing);
    for (var i = 1; i <= 3; i++) {
      await tester.tap(_pool);
      await tester.pumpAndSettle();
      expect((held(tester), inPool(tester)), (i, 5 - i));
    }
    // Each one is higher than the one before.
    final pitches = [for (final (_, pitch) in heard.all) pitch];
    expect(heard.sounds, everyElement(TableSound.poolBoom));
    expect(pitches, orderedEquals([...pitches]..sort()));
    expect(pitches.toSet(), hasLength(3));

    // It jumps to the card, and is not moved again before the click.
    final mouse = await mouseAt(tester, Offset.zero);
    final card = cardOf(tester);
    await mouse.moveTo(card);
    await tester.pump();
    expect(result(tester), 3);
    expect(inTheWay(tester), isEmpty);
    // The card itself still takes it.
    final node = tester.getSemantics(
      _key('corsair_card_${charactersOf(.p1)[1].instanceId}'),
    );
    expect(node.getSemanticsData().hitTestBehavior == .transparent, isFalse);
    await mouse.down(card);
    await mouse.up();
    await tester.pump();
    expect(given(), [(charactersOf(.p1)[1].instanceId, 3)]);
    expect(heard.sounds, contains(TableSound.poolGive));
    // The match has not answered yet: nothing comes back for a moment.
    expect((held(tester), inPool(tester)), (0, 2));
    expect(find.byType(EnergyBurst), findsOneWidget);
    expect(inTheWay(tester), isEmpty);
    answer(2);
    await tester.pumpAndSettle();
    expect(find.byType(EnergyBurst), findsNothing);
    expect(inPool(tester), 2);
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    expect((held(tester), inPool(tester)), (1, 1));
    // No gauge asks how much.
    expect(_key('corsair_energy_gauge'), findsNothing);
  });

  for (final (size, energy, brightness, brand) in const [
    (Size(1920, 945), 5, Brightness.light, 0xFF00695C),
    (Size(1920, 945), 25, Brightness.dark, 0xFFC2185B),
    (Size(390, 844), 25, Brightness.dark, 0xFF00695C),
    (Size(280, 653), 25, Brightness.light, 0xFFC2185B),
  ]) {
    testWidgets('a card shows only its new power with $energy at $size', (
      tester,
    ) async {
      await show(
        tester,
        energy,
        size: size,
        brightness: brightness,
        brand: brand,
      );
      final card = charactersOf(.p1)[1];
      final power = catalog.require(card.cardId).power!;
      for (var i = 0; i < energy; i++) {
        await tester.tap(_pool);
      }
      await tester.pumpAndSettle();
      final mouse = await mouseAt(tester, Offset.zero);
      expect(find.byType(EnergyResult), findsNothing);
      await mouse.moveTo(cardOf(tester));
      await tester.pumpAndSettle();
      final shown = find.descendant(
        of: find.byType(EnergyResult),
        matching: find.byType(Text),
      );
      expect(
        [for (final text in tester.widgetList<Text>(shown)) text.data],
        ['+$energy', '${power + 1000 * energy}'],
      );
      // Nothing is beside the card, or over the rest of it.
      expect(find.byType(EnergyFill), findsNothing);
      expect(_key('corsair_energy_level_1'), findsNothing);
      final whole = tester.getRect(_key('corsair_card_${card.instanceId}'));
      final result = tester.getRect(_key('corsair_energy_result'));
      expect(whole.inflate(0.5).contains(result.topLeft), isTrue);
      expect(whole.inflate(0.5).contains(result.bottomRight), isTrue);
      expect(result.height, lessThan(whole.height * 0.36));
      // The old power is below it.
      final old = tester.getRect(
        find.descendant(
          of: _key('corsair_card_${card.instanceId}'),
          matching: find.text('$power'),
        ),
      );
      expect(result.contains(old.topLeft), isTrue);
      expect(result.contains(old.bottomRight), isTrue);
      // On the way to another card, it goes along, and away beside the cards.
      final leader = _key('corsair_card_${start.p1.leader.instanceId}');
      await mouse.moveTo(tester.getCenter(leader));
      await tester.pumpAndSettle();
      expect(find.byType(EnergyResult), findsOneWidget);
      expect(
        tester
            .getRect(leader)
            .contains(tester.getCenter(_key('corsair_energy_result'))),
        isTrue,
      );
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(find.byType(EnergyResult), findsNothing);
    });
  }

  testWidgets('a finger on the card that the mouse is on changes its look', (
    tester,
  ) async {
    await show(tester, 6);
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(cardOf(tester));
    await tester.pump();
    expect(find.byType(EnergyResult), findsOneWidget);
    final finger = await tester.startGesture(cardOf(tester));
    await tester.pump();
    expect(find.byType(EnergyResult), findsNothing);
    expect(find.byType(EnergyFill), findsOneWidget);
    await finger.cancel();
    await tester.pump();
    await mouse.moveTo(cardOf(tester) + const Offset(1, 1));
    await tester.pump();
    expect(find.byType(EnergyResult), findsOneWidget);
  });

  testWidgets('the pool is above the part of the screen that a phone keeps', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(bottom: 34 * 3);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34 * 3);
    addTearDown(tester.view.reset);
    await show(tester, 5, size: const Size(393, 793));
    expect(tester.getRect(_pool).bottom, lessThanOrEqualTo(793 - 34));
    final bar = find.ancestor(of: _pool, matching: find.byType(Container)).last;
    expect(tester.getRect(bar).bottom, 793 - 34);
    final look = tester.widget<Container>(bar).decoration! as BoxDecoration;
    expect(look.boxShadow!.single.offset, const Offset(0, 34));
    expect(look.boxShadow!.single.color, look.color);
  });

  testWidgets('holding on takes more until there is none', (tester) async {
    await show(tester, 6);
    final press = await tester.startGesture(tester.getCenter(_pool));
    await tester.pump();
    expect(held(tester), 1);
    await tester.pump(const Duration(milliseconds: 300));
    expect(held(tester), 1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(held(tester), 2);
    await tester.pump(const Duration(milliseconds: 220));
    expect(held(tester), 3);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 220));
    }
    expect((held(tester), inPool(tester)), (6, 0));
    await press.up();
    await tester.pumpAndSettle();
    // Letting go on the pool keeps them in the hand.
    expect(held(tester), 6);
    expect(given(), isEmpty);
  });

  testWidgets('one click takes all, and the next one gives it to a card', (
    tester,
  ) async {
    await show(tester, 8);
    final all = _key('corsair_take_all_energy');
    final place = tester.getCenter(all);
    final pool = tester.getRect(_pool);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect((held(tester), inPool(tester)), (8, 0));
    // A few sounds stand for all of them, and the last one is the highest.
    expect(
      heard.sounds.where((sound) => sound != TableSound.tap),
      List.filled(5, TableSound.poolBoom),
    );
    expect(heard.all.last.$2, takePitchOf(8));
    // Nothing has moved.
    expect(tester.getCenter(all), place);
    expect(tester.getRect(_pool), pool);
    // There is nothing more to take, and nothing is lost by trying.
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(held(tester), 8);
    await tester.tapAt(cardOf(tester));
    await tester.pumpAndSettle();
    expect(given(), [(charactersOf(.p1)[1].instanceId, 8)]);
  });

  testWidgets('the key A takes what is left, and Escape puts it back', (
    tester,
  ) async {
    await show(tester, 6);
    await tester.tap(_pool);
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pumpAndSettle();
    expect((held(tester), inPool(tester)), (6, 0));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect((held(tester), inPool(tester)), (0, 6));
    expect(given(), isEmpty);
  });

  testWidgets('all of it cannot be taken when there is none, or no pool', (
    tester,
  ) async {
    await show(tester, 0);
    await tester.tap(_key('corsair_take_all_energy'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pumpAndSettle();
    expect(held(tester), 0);
    expect((cubit.state as TableActive).attachingEnergy, isFalse);
    answer(5);
    looks.look = looks.look.copyWith(energyGiving: .button);
    await tester.pumpAndSettle();
    expect(_key('corsair_take_all_energy'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pumpAndSettle();
    expect((cubit.state as TableActive).attachingEnergy, isFalse);
  });

  testWidgets('what is held is one close group, and all of it can be seen', (
    tester,
  ) async {
    await show(tester, 10);
    for (var count = 1; count <= 10; count++) {
      await tester.tap(_pool, kind: .mouse);
      await tester.pumpAndSettle();
      final pieces = [
        for (var i = 0; i < count; i++)
          tester.getRect(_key('corsair_held_energy_$i')),
      ];
      final number = tester.getRect(_key('corsair_held_energy_count'));
      for (final piece in pieces) {
        // The picture is smaller than its place.
        expect(piece.deflate(4).overlaps(number), isFalse, reason: '$count');
        final others = [
          for (final other in pieces)
            if (other != piece) (other.center - piece.center).distance,
        ]..sort();
        if (others.isEmpty) continue;
        expect(others.first, closeTo(29, 0.1), reason: '$count');
      }
    }
  });

  for (final giving in EnergyGiving.values.where((look) => look.hasPool)) {
    testWidgets('$giving: with a border, what is held is a pile of cards', (
      tester,
    ) async {
      await show(tester, 10, giving: giving);
      looks.look = looks.look.withBorder(
        .energy,
        const BorderLook(style: .fire),
      );
      await tester.pump();
      Rect place(int card) =>
          tester.getRect(_key('corsair_held_energy_card_$card'));
      WaitingRing ring(int card) => tester.widget(
        find.descendant(
          of: _key('corsair_held_energy_card_$card'),
          matching: find.byType(WaitingRing),
        ),
      );
      const page = Size(1920, 945);
      final mouse = await tester.createGesture(kind: .mouse, pointer: 7);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(_pool));
      for (var count = 1; count <= 10; count++) {
        await mouse.down(tester.getCenter(_pool));
        await mouse.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final top = math.min(count, 3) - 1;
        expect(_key('corsair_held_energy_0'), findsNothing);
        expect(_key('corsair_held_energy_card_${top + 1}'), findsNothing);
        for (var card = 0; card <= top; card++) {
          expect(
            (ring(card).isOn, ring(card).place),
            (card == top, BorderPlace.energy),
          );
        }
        // The number is on the pile, and says all of them.
        final number = _key('corsair_held_energy_count');
        expect(
          find.descendant(of: number, matching: find.text('$count')),
          findsOne,
        );
        expect(tester.getRect(number).overlaps(place(top)), isTrue);
      }
      // It is beside the mouse wherever that is, and on the page.
      for (final at in [
        tester.getCenter(_pool),
        cardOf(tester),
        Offset(page.width - 3, page.height - 3),
        Offset(page.width - 3, 3),
        Offset(3, page.height - 3),
      ]) {
        await mouse.moveTo(at);
        await tester.pump(const Duration(milliseconds: 200));
        for (final inside in [
          place(0),
          place(2),
          tester.getRect(_key('corsair_held_energy_count')),
        ]) {
          expect(inside.contains(at), isFalse, reason: '$at');
          expect(inside.left, greaterThanOrEqualTo(0), reason: '$at');
          expect(inside.top, greaterThanOrEqualTo(0), reason: '$at');
          expect(inside.right, lessThanOrEqualTo(page.width), reason: '$at');
          expect(inside.bottom, lessThanOrEqualTo(page.height), reason: '$at');
        }
      }
      expect(tester.takeException(), isNull);
      // A click on a card still gives all of it.
      await mouse.moveTo(cardOf(tester));
      await mouse.down(cardOf(tester));
      await mouse.up();
      await tester.pump(const Duration(seconds: 1));
      expect(held(tester), 0);
      expect(given().single.$2, 10);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a pile of cards fits on a small page, and can stand still', (
    tester,
  ) async {
    const at = [Offset(3, 3), Offset(150, 100), Offset(297, 197)];
    for (final isTouch in [false, true]) {
      final pointer = ValueNotifier((at: at.first, isTouch: isTouch));
      addTearDown(pointer.dispose);
      final looks = PlayerLooks(MemoryAppStorage())
        ..look = const PlayerLook().withBorder(
          .energy,
          const BorderLook(style: .fire, isSteady: true),
        );
      addTearDown(looks.dispose);
      Future<void> hold(int count) => tester.pumpWidget(
        LookScope(
          looks: looks,
          child: RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF00695C,
            ),
            home: EnergyPictureScope(
              // It cannot be read, so the card is drawn.
              picture: MemoryImage(Uint8List(3)),
              child: MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: Align(
                  alignment: .topLeft,
                  child: SizedBox(
                    width: 300,
                    height: 200,
                    child: HeldEnergyLayer(
                      look: .chest,
                      count: count,
                      pointer: pointer,
                      pool: const Rect.fromLTWH(0, 0, 50, 50),
                      before: 5,
                      besides: 0,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (final count in [3, 1]) {
        await hold(count);
        for (final place in at) {
          pointer.value = (at: place, isTouch: isTouch);
          await tester.pump();
          for (final key in [
            'corsair_held_energy_card_${count - 1}',
            'corsair_held_energy_count',
          ]) {
            final rect = tester.getRect(_key(key));
            expect(rect.left, greaterThanOrEqualTo(0), reason: '$key $place');
            expect(rect.top, greaterThanOrEqualTo(0), reason: '$key $place');
            expect(rect.right, lessThanOrEqualTo(300), reason: '$key $place');
            expect(rect.bottom, lessThanOrEqualTo(200), reason: '$key $place');
          }
        }
        expect(_key('corsair_held_energy_card_$count'), findsNothing);
        expect(find.byType(EnergyPieceArt), findsNWidgets(count));
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the pile of cards is above a finger', (tester) async {
    await show(tester, 6);
    looks.look = looks.look.withBorder(
      .energy,
      const BorderLook(style: .ice, isSteady: true),
    );
    final press = await tester.startGesture(tester.getCenter(_pool));
    await tester.pump(const Duration(milliseconds: 400));
    await press.moveTo(cardOf(tester));
    await tester.pump(const Duration(milliseconds: 200));
    final card = tester.getRect(_key('corsair_held_energy_card_0'));
    expect(card.bottom, lessThan(cardOf(tester).dy));
    await press.up();
    await tester.pump(const Duration(seconds: 1));
    expect(held(tester), 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('they can be dragged from the pool to a card', (tester) async {
    await show(tester, 6);
    final press = await tester.startGesture(tester.getCenter(_pool));
    await tester.pump(const Duration(milliseconds: 400));
    expect(held(tester), 2);
    await press.moveTo(cardOf(tester));
    await tester.pump(const Duration(seconds: 1));
    // Beside the pool, it takes no more.
    expect(held(tester), 2);
    await press.up();
    await tester.pumpAndSettle();
    expect(given(), [(charactersOf(.p1)[1].instanceId, 2)]);
  });

  testWidgets('a right-click, Escape and the ground put all of them back', (
    tester,
  ) async {
    await show(tester, 5);
    Future<void> take() async {
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
      }
      await tester.pumpAndSettle();
      expect((held(tester), inPool(tester)), (3, 2));
    }

    Future<void> expectBack() async {
      await tester.pumpAndSettle();
      expect((held(tester), inPool(tester)), (0, 5));
      expect((cubit.state as TableActive).attachingEnergy, isFalse);
      expect(given(), isEmpty);
    }

    await take();
    await rightClick(tester, cardOf(tester));
    await expectBack();
    await take();
    await rightClick(tester, tester.getCenter(_pool));
    await expectBack();
    await take();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await expectBack();
    await take();
    await tester.tapAt(
      tester
              .getRect(_key('corsair_card_${start.p1.leader.instanceId}'))
              .topRight -
          const Offset(40, 12),
    );
    await expectBack();
    // Cards can be chosen again.
    await tester.tapAt(cardOf(tester));
    await tester.pumpAndSettle();
    expect(
      (cubit.state as TableActive).selectedAttackerInstanceId,
      charactersOf(.p1)[1].instanceId,
    );
  });

  testWidgets('what was put back during the press is not taken again', (
    tester,
  ) async {
    await show(tester, 6);
    final mouse = await mouseAt(tester, tester.getCenter(_pool));
    await mouse.down(tester.getCenter(_pool));
    await tester.pump(const Duration(milliseconds: 400));
    expect(held(tester), 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect((held(tester), inPool(tester)), (0, 6));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(held(tester), 0);
  });

  testWidgets('a right-click works while the other button is still down', (
    tester,
  ) async {
    await show(tester, 6);
    final at = tester.getCenter(_pool);
    final mouse = await mouseAt(tester, at);
    await mouse.down(at);
    await tester.pump(const Duration(milliseconds: 400));
    expect(held(tester), 2);
    // The mouse is one pointer, so its second button is a move of it.
    tester.binding.handlePointerEvent(
      PointerMoveEvent(
        pointer: 7,
        kind: .mouse,
        position: at,
        buttons: kPrimaryMouseButton | kSecondaryMouseButton,
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect((held(tester), inPool(tester)), (0, 6));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(held(tester), 0);
  });

  testWidgets('a card that cannot get it leaves it in the hand', (
    tester,
  ) async {
    await show(tester, 5);
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getCenter(_key('corsair_card_${start.p2.leader.instanceId}')),
    );
    await tester.pumpAndSettle();
    expect(given(), isEmpty);
    expect((held(tester), inPool(tester)), (1, 4));
  });

  testWidgets('a card that has just got it does not get large', (tester) async {
    await show(tester, 5);
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    final leader = tester.getCenter(
      _key('corsair_card_${start.p1.leader.instanceId}'),
    );
    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(leader);
    await tester.pump();
    await mouse.down(leader);
    await mouse.up();
    await tester.pump();
    // Its ability can be used now, so there is a button on it.
    final now = withEnergy(4, sequence: 41);
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(
          now.withBoard(
            .p1,
            now.p1.copyWith(leader: now.p1.leader.copyWith(attachedEnergy: 1)),
          ),
          .p1,
        ),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(CardPreviewHost.delay * 2);
    expect(_key('corsair_card_preview'), findsNothing);
    // It does when the mouse comes back.
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    await mouse.moveTo(leader);
    await tester.pump(CardPreviewHost.delay * 2);
    await tester.pumpAndSettle();
    expect(_key('corsair_card_preview'), findsOneWidget);
  });

  testWidgets('a refused or missing answer brings it back to the pool', (
    tester,
  ) async {
    await show(tester, 5);
    Future<void> give() async {
      await tester.tap(_pool);
      await tester.pump();
      await tester.tapAt(cardOf(tester));
      await tester.pump(const Duration(milliseconds: 100));
      expect((held(tester), inPool(tester)), (0, 4));
      // It cannot be given a second time while the match has not answered.
      await tester.tap(_pool);
      await tester.pump(const Duration(milliseconds: 100));
      expect((held(tester), inPool(tester)), (0, 4));
    }

    await give();
    repo.emit(
      const MatchActionRejectedMessage(
        code: .notYourTurn,
        message: 'No.',
        currentSequence: 40,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(inPool(tester), 5);
    await tester.tap(_key('corsair_dismiss_error'));
    await tester.pumpAndSettle();

    await give();
    await tester.pump(const Duration(seconds: 2));
    expect(inPool(tester), 5);
    // It may still be on its way, so there is no second one yet.
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    expect((held(tester), given().length), (0, 2));
    // Such as after the connection was lost, with nothing changed.
    answer(5, sequence: 40);
    await tester.pumpAndSettle();
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    expect(held(tester), 1);
  });

  /// The power on the card itself, and how much Energy it says that it has.
  (int, int) onCard(WidgetTester tester, String id) {
    final tile = tester.widget<BoardCardTile>(_key('corsair_card_$id'));
    return (tile.effectivePower!, tile.instance!.attachedEnergy);
  }

  /// The same for everything that shows the card.
  Set<(int?, int)> allOf(WidgetTester tester, String id) => {
    for (final tile in tester.widgetList<BoardCardTile>(
      find.byType(BoardCardTile),
    ))
      if (tile.instance case final card? when card.instanceId == id)
        (tile.effectivePower, card.attachedEnergy),
  };

  /// The match says that the own [id] has got [amount], of 5.
  void gave(String id, int amount, {PlayerSeat seat = .p1}) {
    final now = withEnergy(5 - amount, sequence: 41, of: seat);
    final board = seat == .p1 ? now.p1 : now.p2;
    CardInstance given(CardInstance card) => card.instanceId == id
        ? card.copyWith(attachedEnergy: card.attachedEnergy + amount)
        : card;
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(
          now.withBoard(
            seat,
            board.copyWith(
              leader: given(board.leader),
              characters: [for (final card in board.characters) given(card)],
            ),
          ),
          seat == .p1 ? .p1 : .p2,
        ),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
  }

  for (final seat in PlayerSeat.values) {
    for (final isLeader in const [true, false]) {
      testWidgets('the power never goes back after a gift of ${seat.name} to '
          '${isLeader ? 'the Leader' : 'a Character'}', (tester) async {
        await show(tester, 5, seat: seat);
        final card = isLeader ? boardOf(seat).leader : charactersOf(seat)[1];
        final id = card.instanceId;
        final other = charactersOf(seat)[0].instanceId;
        final (power, _) = onCard(tester, id);
        final before = onCard(tester, other);
        await tester.tap(_pool);
        await tester.tap(_pool);
        await tester.pumpAndSettle();
        final at = tester.getCenter(_key('corsair_card_$id'));
        final mouse = await mouseAt(tester, Offset.zero);
        await mouse.moveTo(at);
        await tester.pump();
        expect(result(tester), 2);
        expect(onCard(tester, id), (power, 0));
        await mouse.down(at);
        await mouse.up();
        // The answer is late.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 60));
          expect(find.byType(EnergyResult), findsNothing);
          expect(onCard(tester, id), (power + 2000, 2));
          expect(onCard(tester, other), before);
        }
        gave(id, 2, seat: seat);
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 60));
          expect(onCard(tester, id), (power + 2000, 2));
        }
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets('a refused or missing answer brings the old power back', (
    tester,
  ) async {
    await show(tester, 5);
    final id = charactersOf(.p1)[1].instanceId;
    final (power, _) = onCard(tester, id);
    Future<void> give() async {
      await tester.tap(_pool);
      await tester.pump();
      await tester.tapAt(cardOf(tester));
      await tester.pump(const Duration(milliseconds: 100));
      expect(onCard(tester, id), (power + 1000, 1));
    }

    await give();
    repo.emit(
      const MatchActionRejectedMessage(
        code: .notYourTurn,
        message: 'No.',
        currentSequence: 40,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(onCard(tester, id), (power, 0));
    await tester.tap(_key('corsair_dismiss_error'));
    await tester.pumpAndSettle();
    await give();
    await tester.pump(const Duration(seconds: 2));
    expect(onCard(tester, id), (power, 0));
    // The late answer still counts, and only once.
    gave(id, 1);
    await tester.pumpAndSettle();
    expect(onCard(tester, id), (power + 1000, 1));
  });

  testWidgets('dragged Energy keeps the new power until the answer', (
    tester,
  ) async {
    await show(tester, 5, giving: .button);
    final id = charactersOf(.p1)[1].instanceId;
    final (power, _) = onCard(tester, id);
    final drag = await tester.startGesture(
      tester.getCenter(_key('corsair_attach_energy')),
      kind: .mouse,
    );
    final card = tester.getRect(_key('corsair_card_$id'));
    await drag.moveTo(card.bottomCenter - Offset(0, card.height * 0.35));
    await tester.pump();
    await drag.moveTo(card.bottomCenter - Offset(0, card.height * 0.3));
    await tester.pump();
    expect(tester.widget<EnergyFill>(find.byType(EnergyFill)).amount, 2);
    await drag.up();
    await tester.pump();
    expect(given(), [(id, 2)]);
    expect(find.byType(EnergyFill), findsNothing);
    expect(onCard(tester, id), (power + 2000, 2));
    gave(id, 2);
    await tester.pumpAndSettle();
    expect(onCard(tester, id), (power + 2000, 2));
  });

  testWidgets('a second drag before the answer changes nothing', (
    tester,
  ) async {
    await show(tester, 5, giving: .button);
    final first = charactersOf(.p1)[1].instanceId;
    final second = charactersOf(.p1)[2].instanceId;
    final (power, _) = onCard(tester, first);
    final before = onCard(tester, second);
    Future<void> dragTo(String id) async {
      final drag = await tester.startGesture(
        tester.getCenter(_key('corsair_attach_energy')),
        kind: .mouse,
      );
      final card = tester.getRect(_key('corsair_card_$id'));
      for (final part in const [0.15, 0.1]) {
        await drag.moveTo(card.bottomCenter - Offset(0, card.height * part));
        await tester.pump();
      }
      await drag.up();
      await tester.pump();
    }

    await dragTo(first);
    await dragTo(second);
    expect(given(), [(first, 1)]);
    expect(onCard(tester, first), (power + 1000, 1));
    expect(onCard(tester, second), before);
    // After the answer, the next one can be given.
    gave(first, 1);
    await tester.pumpAndSettle();
    await dragTo(second);
    expect(given(), [(first, 1), (second, 1)]);
    expect(onCard(tester, first), (power + 1000, 1));
    expect(onCard(tester, second), (before.$1 + 1000, 1));
    // Without an answer, it can be tried again after a while.
    await tester.pump(const Duration(seconds: 2));
    expect(onCard(tester, second), before);
    await dragTo(second);
    expect(given(), [(first, 1), (second, 1), (second, 1)]);
    expect(onCard(tester, second), (before.$1 + 1000, 1));
    gave(second, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('the gauge leaves the new power on the card, too', (
    tester,
  ) async {
    await show(tester, 5, giving: .button);
    final id = charactersOf(.p1)[1].instanceId;
    final (power, _) = onCard(tester, id);
    await tester.tap(_key('corsair_attach_energy'));
    await tester.pumpAndSettle();
    await tester.tapAt(cardOf(tester));
    await tester.pumpAndSettle();
    tester.widget<EnergyGauge>(find.byType(EnergyGauge)).onGive(3);
    await tester.pump();
    expect(given(), [(id, 3)]);
    expect(onCard(tester, id), (power + 3000, 3));
    gave(id, 3);
    await tester.pumpAndSettle();
    expect(onCard(tester, id), (power + 3000, 3));
  });

  testWidgets('a match on the device takes one gift after the other', (
    tester,
  ) async {
    final local = TableCubit(catalog: catalog);
    addTearDown(local.close);
    await local.startGoldfish(playerDeck: buildStarterDeck(.red));
    await local.submitAction(const ChooseTurnOrderAction(goFirst: true));
    await local.submitAction(const MulliganAction(keepHand: true));
    await local.endTurn();
    TableActive table() => local.state as TableActive;
    final before = table().bottomBoard.activeEnergy;
    expect(before, greaterThanOrEqualTo(2));
    await tester.binding.setSurfaceSize(const Size(1920, 945));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF00695C,
        ),
        home: BlocProvider.value(value: local, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final leader = _key(
      'corsair_card_${table().bottomBoard.leader.instanceId}',
    );
    for (var i = 1; i <= 2; i++) {
      await tester.tap(_pool);
      await tester.pumpAndSettle();
      expect(held(tester), 1);
      await tester.tapAt(tester.getCenter(leader));
      // The first frame has the new power already.
      await tester.pump();
      expect(tester.widget<BoardCardTile>(leader).instance!.attachedEnergy, i);
      await tester.pumpAndSettle();
      expect(table().bottomBoard.leader.attachedEnergy, i);
      expect((held(tester), inPool(tester)), (0, before - i));
    }
  });

  for (final style in MomentStyle.values) {
    for (final way in _Way.values) {
      testWidgets('on the device, a gift by ${way.name} never shows the old '
          'power again, ${style.name}', (tester) async {
        final local = TableCubit(catalog: catalog);
        addTearDown(local.close);
        await local.startGoldfish(playerDeck: buildStarterDeck(.red));
        await local.submitAction(const ChooseTurnOrderAction(goFirst: true));
        await local.submitAction(const MulliganAction(keepHand: true));
        await local.endTurn();
        final board = (local.state as TableActive).bottomBoard;
        final id = board.leader.instanceId;
        final looks = PlayerLooks(MemoryAppStorage())
          ..look = PlayerLook(energyGiving: way == .drag ? .button : .boom)
              .withMoments(CardMoment.values, style);
        addTearDown(looks.dispose);
        await tester.binding.setSurfaceSize(const Size(1920, 945));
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
                value: local,
                child: const GameTableScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final (power, _) = onCard(tester, id);
        final card = tester.getRect(_key('corsair_card_$id'));
        final mouse = await mouseAt(tester, Offset.zero);
        switch (way) {
          case .click:
            await tester.tap(_pool);
            await tester.tap(_pool);
          case .all:
            await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          case .wheel:
            await mouse.moveTo(card.center);
            for (var i = 0; i < 2; i++) {
              await tester.sendEventToBinding(
                PointerScrollEvent(
                  position: card.center,
                  scrollDelta: const Offset(0, -100),
                ),
              );
            }
          case .drag:
            await mouse.moveTo(tester.getCenter(_key('corsair_attach_energy')));
            await mouse.down(tester.getCenter(_key('corsair_attach_energy')));
            await mouse.moveTo(card.topCenter + const Offset(0, 9));
            await tester.pump();
            await mouse.moveTo(card.topCenter + const Offset(0, 6));
        }
        await tester.pumpAndSettle();
        if (way != .drag) {
          await mouse.moveTo(card.center);
          await tester.pumpAndSettle();
          await mouse.down(card.center);
        }
        await mouse.up();
        final got = way == .click || way == .wheel ? 2 : board.activeEnergy;
        final now = (local.state as TableActive).projectedState;
        final leader = now.findInPlay(id)!.$2;
        expect(leader.attachedEnergy, got);
        final newPower = now.effectivePower(board.seat, leader, catalog);
        expect(newPower, greaterThan(power));
        var hasShow = false;
        for (var i = 0; i < 120; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(find.byType(EnergyResult), findsNothing);
          expect(find.byType(EnergyFill), findsNothing);
          // Also those that an animation draws on top of the table.
          expect(allOf(tester, id), {(newPower, got)});
          hasShow |= find.byType(MomentShow).evaluate().isNotEmpty;
        }
        expect(hasShow, style != .plain);
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets('it ends when the match goes on by itself', (tester) async {
    await show(tester, 5);
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    expect(held(tester), 1);
    // Another player's turn, as when the clock ends this one.
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(
          withEnergy(5, sequence: 44).copyWith(activePlayer: .p2),
          .p1,
        ),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );
    await tester.pumpAndSettle();
    expect((held(tester), inPool(tester)), (0, 5));
    await tester.tap(_pool);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    expect(held(tester), 0);
  });

  testWidgets('the second player has it, too', (tester) async {
    await show(tester, 4, seat: .p2);
    await tester.tap(_pool);
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    await tester.tapAt(cardOf(tester, 1, .p2));
    await tester.pumpAndSettle();
    expect(given(), [(charactersOf(.p2)[1].instanceId, 2)]);
  });

  testWidgets('it can be changed for the button during a match', (
    tester,
  ) async {
    await show(tester, 5);
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    looks.look = looks.look.copyWith(energyGiving: .button);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_pool, findsNothing);
    expect(held(tester), 0);
    expect(_key('corsair_attach_energy'), findsOneWidget);
    looks.look = looks.look.copyWith(energyGiving: .fruit);
    await tester.pumpAndSettle();
    expect((held(tester), inPool(tester)), (0, 5));
    expect((cubit.state as TableActive).attachingEnergy, isFalse);
  });

  for (final (giving, sound) in [
    (EnergyGiving.boom, TableSound.poolBoom),
    (EnergyGiving.chest, TableSound.poolCoin),
    (EnergyGiving.fruit, TableSound.poolBerry),
  ]) {
    for (final (size, brightness, brand) in const [
      (Size(1920, 945), Brightness.light, 0xFF00695C),
      (Size(1366, 650), Brightness.dark, 0xFF6B2D5C),
      (Size(844, 390), Brightness.light, 0xFF6B2D5C),
      (Size(1280, 800), Brightness.dark, 0xFF00695C),
      (Size(390, 700), Brightness.dark, 0xFF00695C),
      (Size(360, 640), Brightness.light, 0xFF6B2D5C),
      (Size(280, 653), Brightness.light, 0xFF00695C),
      (Size(820, 1180), Brightness.dark, 0xFF6B2D5C),
    ]) {
      testWidgets('the ${giving.name} fits at $size', (tester) async {
        await show(
          tester,
          10,
          size: size,
          giving: giving,
          brightness: brightness,
          brand: brand,
        );
        final pool = tester.getRect(_pool);
        expect((Offset.zero & size).expandToInclude(pool), Offset.zero & size);
        final endTurn = tester.getRect(_key('corsair_end_turn'));
        for (var i = 1; i <= 10; i++) {
          await tester.tap(_pool);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(held(tester), i);
        }
        expect(heard.sounds, everyElement(sound));
        // One more is refused.
        await tester.tap(_pool, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(held(tester), 10);
        // Nothing has moved.
        expect(tester.getRect(_key('corsair_end_turn')), endTurn);
        await tester.tapAt(cardOf(tester));
        await tester.pumpAndSettle();
        expect(given(), [(charactersOf(.p1)[1].instanceId, 10)]);
      });
    }
  }

  group('on a phone', () {
    const phone = Size(390, 700);

    testWidgets('the pool replaces the button only if it was chosen', (
      tester,
    ) async {
      await show(tester, 5, size: phone, giving: .chest);
      expect(_pool, findsOneWidget);
      expect(_key('corsair_attach_energy'), findsNothing);
      looks.look = looks.look.copyWith(energyGiving: .button);
      await tester.pumpAndSettle();
      expect(_pool, findsNothing);
      expect(_key('corsair_attach_energy'), findsOneWidget);
    });

    testWidgets('holding on takes more, and letting go on a card gives it', (
      tester,
    ) async {
      await show(tester, 6, size: phone);
      final before = tester.getRect(_pool);
      final press = await tester.startGesture(tester.getCenter(_pool));
      // The bar shows something else now, and the press goes on.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 220));
      expect(held(tester), 3);
      expect(tester.getRect(_pool), before);
      await press.moveTo(cardOf(tester));
      await tester.pump();
      // What the finger holds covers the power on the card, so it is beside it.
      expect(find.byType(EnergyResult), findsNothing);
      expect(tester.widget<EnergyFill>(find.byType(EnergyFill)).amount, 3);
      // The finger does not hide them.
      final number = tester.getRect(_key('corsair_held_energy_count'));
      expect(number.bottom, lessThan(cardOf(tester).dy - 28));
      await press.up();
      await tester.pumpAndSettle();
      expect(given(), [(charactersOf(.p1)[1].instanceId, 3)]);
    });

    testWidgets('what is let go beside the cards waits at the pool', (
      tester,
    ) async {
      await show(tester, 6, size: phone);
      final press = await tester.startGesture(tester.getCenter(_pool));
      await tester.pump();
      final atPool = tester.getRect(_key('corsair_held_energy_count'));
      await press.moveTo(cardOf(tester));
      await tester.pump();
      await press.moveTo(
        tester.getCenter(_key('corsair_card_${start.p2.leader.instanceId}')),
      );
      await tester.pump();
      await press.up();
      await tester.pumpAndSettle();
      expect(held(tester), 1);
      expect(given(), isEmpty);
      expect(find.byType(EnergyResult), findsNothing);
      expect(find.byType(EnergyFill), findsNothing);
      final waiting = tester.getRect(_key('corsair_held_energy_count'));
      expect((waiting.center - atPool.center).distance, lessThan(30));
    });

    for (final size in const [phone, Size(844, 390)]) {
      testWidgets('a button puts all of it back at $size', (tester) async {
        await show(tester, 5, size: size);
        expect(_key('corsair_put_back'), findsNothing);
        await tester.tap(_pool);
        await tester.tap(_pool);
        await tester.pumpAndSettle();
        // Nothing that the player holds covers it.
        final button = tester.getRect(_key('corsair_put_back'));
        for (final piece in const ['0', '1', 'count']) {
          final held = tester.getRect(_key('corsair_held_energy_$piece'));
          expect(held.overlaps(button), isFalse);
        }
        final at = button.center;
        await tester.tapAt(at);
        await tester.pumpAndSettle();
        expect((held(tester), inPool(tester)), (0, 5));
        expect((cubit.state as TableActive).attachingEnergy, isFalse);
        expect(_key('corsair_put_back'), findsNothing);
        // A second tap does nothing else, such as to end the turn.
        await tester.tapAt(at);
        await tester.pumpAndSettle();
        expect(
          repo.sentMessages.whereType<SubmitMatchActionMessage>(),
          isEmpty,
        );
      });
    }

    for (final size in const [phone, Size(844, 390), Size(280, 653)]) {
      testWidgets('a button takes the rest at $size', (tester) async {
        await show(tester, 7, size: size);
        final all = _key('corsair_take_all_energy');
        expect(all, findsNothing);
        await tester.tap(_pool);
        await tester.pumpAndSettle();
        await tester.tap(all);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect((held(tester), inPool(tester)), (7, 0));
        expect(all, findsNothing);
        expect(_key('corsair_put_back'), findsOneWidget);
      });
    }

    testWidgets('large text fits, too', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester, 10, size: const Size(320, 640), giving: .fruit);
      final before = tester.getRect(_pool);
      await tester.tap(_pool);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(_pool), before);
      await tester.tap(_key('corsair_put_back'));
      await tester.pumpAndSettle();
      expect(held(tester), 0);
    });
  });

  testWidgets('beside a wide table, no button puts it back', (tester) async {
    await show(tester, 5);
    await tester.tap(_pool);
    await tester.pumpAndSettle();
    expect(held(tester), 1);
    expect(_key('corsair_put_back'), findsNothing);
  });

  testWidgets('a screen reader can take it and knows how much there is', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester, 5);
    final node = tester.getSemantics(_pool);
    expect(node.value, '5 of 5');
    tester.semantics.tap(find.semantics.byLabel('Take Energy'));
    await tester.pumpAndSettle();
    expect(held(tester), 1);
    semantics.dispose();
  });

  group('the wheel of the mouse', () {
    var clock = Duration.zero;

    /// Turns it over [at]: up if [by] is negative, 100 for each notch.
    Future<void> wheel(
      WidgetTester tester,
      Offset at, {
      double by = -100,
      int times = 1,
      Duration pause = const Duration(milliseconds: 300),
      PointerDeviceKind kind = .mouse,
    }) async {
      final pointer = TestPointer(9, kind)..hover(at);
      for (var i = 0; i < times; i++) {
        clock += pause;
        await tester.sendEventToBinding(
          pointer.scroll(Offset(0, by), timeStamp: clock),
        );
      }
      await tester.pumpAndSettle();
    }

    String leader() => 'corsair_card_${start.p1.leader.instanceId}';

    testWidgets('takes one over the pool, and puts one back', (tester) async {
      await show(tester, 5);
      final pool = tester.getCenter(_pool);
      // Nothing is held yet.
      await wheel(tester, pool, by: 100);
      expect((held(tester), inPool(tester)), (0, 5));
      expect(heard.all, isEmpty);
      await wheel(tester, pool, times: 3);
      expect((held(tester), inPool(tester)), (3, 2));
      expect(heard.sounds, List.filled(3, TableSound.poolBoom));
      await wheel(tester, pool, by: 100);
      expect((held(tester), inPool(tester)), (2, 3));
      // More than there is does nothing, and is not heard as an error.
      await wheel(tester, pool, times: 9);
      expect((held(tester), inPool(tester)), (5, 0));
      expect(heard.sounds, isNot(contains(TableSound.refused)));
      await wheel(tester, pool, by: 100, times: 9);
      expect((held(tester), inPool(tester)), (0, 5));
      expect((cubit.state as TableActive).attachingEnergy, isFalse);
      expect(given(), isEmpty);
    });

    // Not as a wheel, unlike in a browser.
    testWidgets('takes it with two fingers on a touchpad', (tester) async {
      await show(tester, 5);
      final fingers = await tester.createGesture(kind: .trackpad);
      final pool = tester.getCenter(_pool);
      await fingers.panZoomStart(pool);
      Future<void> move(double to) async {
        clock += const Duration(milliseconds: 16);
        await fingers.panZoomUpdate(pool, pan: Offset(0, to), timeStamp: clock);
        await tester.pump();
      }

      await move(5);
      expect(held(tester), 1);
      for (var to = 10.0; to <= 100; to += 10) {
        await move(to);
      }
      expect(held(tester), 1);
      await move(115);
      expect((held(tester), inPool(tester)), (2, 3));
      // And back.
      await move(110);
      expect((held(tester), inPool(tester)), (1, 4));
      await fingers.panZoomEnd();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    for (final seat in PlayerSeat.values) {
      testWidgets(
        'takes it over a card of ${seat.name}, and a click gives it',
        (tester) async {
          await show(tester, 5, seat: seat);
          final card = cardOf(tester, 1, seat);
          final mouse = await mouseAt(tester, Offset.zero);
          await mouse.moveTo(card);
          await wheel(tester, card, times: 3);
          await wheel(tester, card, by: 100);
          expect((held(tester), inPool(tester)), (2, 3));
          // It is at the mouse, and the card says what comes of it.
          expect(result(tester), 2);
          expect(
            (tester.getCenter(_key('corsair_held_energy_0')) - card).distance,
            lessThan(40),
          );
          await mouse.down(card);
          await mouse.up();
          await tester.pump();
          expect(given(), [(charactersOf(seat)[1].instanceId, 2)]);
          answer(3, seat: seat);
          await tester.pumpAndSettle();
          expect((held(tester), inPool(tester)), (0, 3));
          // And again, although the mouse has not moved.
          await wheel(tester, card);
          expect((held(tester), result(tester)), (1, 1));
        },
      );
    }

    testWidgets('takes it over the Leader for another card, or back', (
      tester,
    ) async {
      await show(tester, 5);
      final at = tester.getCenter(_key(leader()));
      await wheel(tester, at, times: 2);
      expect((held(tester), result(tester)), (2, 2));
      await rightClick(tester, at);
      expect((held(tester), inPool(tester)), (0, 5));
      await wheel(tester, at, times: 2);
      await tester.tapAt(cardOf(tester), kind: .mouse);
      await tester.pump();
      expect(given(), [(charactersOf(.p1)[1].instanceId, 2)]);
      // Until the match has answered, nothing more is taken.
      await tester.sendEventToBinding(
        (TestPointer(9, .mouse)..hover(at)).scroll(
          const Offset(0, -100),
          timeStamp: clock += const Duration(seconds: 1),
        ),
      );
      await tester.pump();
      expect(held(tester), 0);
      answer(3);
      await tester.pumpAndSettle();
    });

    testWidgets('does nothing where or when nothing can be given', (
      tester,
    ) async {
      await show(tester, 5);
      await wheel(
        tester,
        tester.getCenter(_key('corsair_card_${start.p2.leader.instanceId}')),
      );
      await wheel(tester, const Offset(960, 940));
      expect(held(tester), 0);
      answer(0);
      await tester.pumpAndSettle();
      await wheel(tester, cardOf(tester));
      await wheel(tester, tester.getCenter(_pool));
      expect(held(tester), 0);
      expect(heard.all, isEmpty);
      // In the turn of the other player.
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(
            withEnergy(5, sequence: 44).copyWith(activePlayer: .p2),
            .p1,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
      await wheel(tester, cardOf(tester));
      await wheel(tester, tester.getCenter(_pool));
      expect((held(tester), inPool(tester)), (0, 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaves a Stage alone, also with some in the hand', (
      tester,
    ) async {
      await show(tester, 5);
      final stage = CardInstance(
        instanceId: 'stage',
        cardId: catalog.byId.values.firstWhere((c) => c.type == .stage).id,
      );
      final now = withEnergy(5, sequence: 41);
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(
            now.withBoard(.p1, now.p1.copyWith(stage: stage)),
            .p1,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
      final at = tester.getCenter(_key('corsair_card_stage'));
      await wheel(tester, at);
      expect(held(tester), 0);
      await wheel(tester, cardOf(tester), times: 2);
      final mouse = await mouseAt(tester, cardOf(tester));
      await mouse.moveTo(at);
      await tester.pumpAndSettle();
      await wheel(tester, at);
      await wheel(tester, at, by: 100);
      await wheel(tester, at, by: 100);
      expect((held(tester), inPool(tester)), (2, 3));
      expect(find.byType(EnergyResult), findsNothing);
    });

    testWidgets('can be turned off, also during a match', (tester) async {
      await show(tester, 5);
      await wheel(tester, tester.getCenter(_pool));
      looks.look = looks.look.copyWith(scrollsEnergy: false);
      await tester.pumpAndSettle();
      await wheel(tester, tester.getCenter(_pool));
      await wheel(tester, cardOf(tester));
      expect((held(tester), inPool(tester)), (1, 4));
      // The button has no hand that could hold it.
      looks.look = looks.look.copyWith(
        scrollsEnergy: true,
        energyGiving: .button,
      );
      await tester.pumpAndSettle();
      await wheel(tester, cardOf(tester));
      expect(held(tester), 0);
      expect((cubit.state as TableActive).attachingEnergy, isFalse);
    });

    testWidgets('counts the small steps of a smooth wheel or a touchpad', (
      tester,
    ) async {
      await show(tester, 10);
      final pool = tester.getCenter(_pool);
      const quick = Duration(milliseconds: 10);
      // One notch in eight parts.
      await wheel(tester, pool, by: -0.1);
      await wheel(tester, pool, by: -12.5, times: 7, pause: quick);
      expect(held(tester), 1);
      await wheel(
        tester,
        pool,
        by: -40,
        times: 6,
        pause: quick,
        kind: .trackpad,
      );
      expect(held(tester), 3);
      // The other way counts at once.
      await wheel(tester, pool, by: 5, pause: quick);
      expect(held(tester), 2);
      // Notches of a quick turn are never lost.
      await wheel(tester, pool, times: 4, pause: quick);
      expect(held(tester), 6);
    });

    testWidgets('does not reach a card through the log', (tester) async {
      await show(tester, 5);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pumpAndSettle();
      final log = tester.getRect(_key('corsair_action_log_sheet'));
      final card = cardOf(tester);
      await tester.dragFrom(
        log.topCenter + const Offset(-60, 12),
        card - log.center,
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(_key('corsair_action_log_sheet')).contains(card),
        isTrue,
      );
      await wheel(tester, card);
      expect(held(tester), 0);
    });

    testWidgets('scrolls a small table when there is nothing to take', (
      tester,
    ) async {
      await show(tester, 1, size: const Size(700, 420));
      final table = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .firstWhere(
            (s) =>
                s.position.axis == Axis.vertical &&
                s.position.maxScrollExtent > 0,
          )
          .position;
      table.jumpTo(table.maxScrollExtent);
      await tester.pumpAndSettle();
      final before = table.pixels;
      final card = _key(leader()).hitTestable();
      await wheel(tester, tester.getCenter(card));
      expect((held(tester), table.pixels), (1, before));
      await wheel(tester, tester.getCenter(card), by: 100);
      expect((held(tester), table.pixels), (0, before));
      answer(0);
      await tester.pumpAndSettle();
      await wheel(tester, tester.getCenter(card), by: -20);
      expect(held(tester), 0);
      expect(table.pixels, lessThan(before));
    });
  });

  testWidgets('the settings show what each choice does', (tester) async {
    final looks = PlayerLooks(MemoryAppStorage());
    addTearDown(looks.dispose);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF00695C,
        ),
        home: EnergyGivingOptions(looks: looks, label: 'Spark'),
      ),
    );
    expect(looks.look.energyGiving, EnergyGiving.boom);
    for (final giving in EnergyGiving.values.reversed) {
      await tester.tap(_key('corsair_energy_giving_${giving.name}'));
      await tester.pumpAndSettle();
      expect(looks.look.energyGiving, giving);
      expect(
        find.textContaining('take one Spark'),
        giving.hasPool ? findsOneWidget : findsNothing,
      );
      expect(PlayerLook.fromJson(looks.look.toJson()).energyGiving, giving);
      final wheel = _key('corsair_scrolls_energy');
      expect(wheel, giving.hasPool ? findsOneWidget : findsNothing);
      if (!giving.hasPool) continue;
      final was = looks.look.scrollsEnergy;
      await tester.tap(wheel);
      await tester.pumpAndSettle();
      expect(looks.look.scrollsEnergy, !was);
    }
  });

  for (final (size, back) in const [
    (Size(390, 700), 'Then tap a card. "Put Back" puts'),
    (Size(844, 390), 'Then tap a card. "Put Back" puts'),
    (
      Size(1920, 945),
      'Then click a card. A right-click, or a click next to the cards, puts',
    ),
  ]) {
    testWidgets('the settings say how to put it back at $size', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      final looks = PlayerLooks(MemoryAppStorage());
      addTearDown(looks.dispose);
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF00695C,
          ),
          home: EnergyGivingOptions(looks: looks, label: 'Spark'),
        ),
      );
      expect(find.textContaining(back), findsOneWidget);
      // Only a mouse has a wheel.
      expect(
        _key('corsair_scrolls_energy'),
        size.width > 1000 ? findsOneWidget : findsNothing,
      );
    });
  }

  group('Energy to return', () {
    /// Asks [seat], who is at the bottom, which Energy goes back.
    Future<void> ask(
      WidgetTester tester, {
      required int active,
      required int rested,
      PlayerSeat seat = .p1,
    }) async {
      final state = withEnergy(active, sequence: 41, of: seat);
      final board = seat == .p1 ? state.p1 : state.p2;
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(
            state
                .withBoard(seat, board.copyWith(restedEnergy: rested))
                .copyWith(
                  pendingPrompt: SelectTargetsPrompt(
                    player: seat,
                    sourceInstanceId: board.leader.instanceId,
                    abilityId: 'returns',
                    candidateInstanceIds: [
                      if (rested > 0) ReturnEnergyEffect.rested,
                      if (active > 0) ReturnEnergyEffect.active,
                    ],
                    minTargets: 1,
                    maxTargets: 1,
                    pendingEffect: const ReturnEnergyEffect(1),
                  ),
                ),
            seat == .p1 ? .p1 : .p2,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    final active = _key('corsair_target_${ReturnEnergyEffect.active}');
    final rested = _key('corsair_target_${ReturnEnergyEffect.rested}');

    bool looksRested(WidgetTester tester, Finder choice, EnergyGiving look) {
      final piece = find.descendant(
        of: choice,
        matching: find.byType(switch (look) {
          .boom => EnergyPoolArt,
          .chest || .fruit => EnergyPieceArt,
          .button => EnergyToken,
        }),
      );
      switch (tester.widget(piece)) {
        case EnergyPoolArt(look: final shown, :final count):
          expect(shown, look);
          return count == 0;
        case EnergyPieceArt(look: final shown, :final isRested):
          expect(shown, look);
          return isRested;
        case EnergyToken(:final active):
          return !active;
        case final other:
          return fail('$other is no Energy');
      }
    }

    for (final giving in EnergyGiving.values) {
      for (final size in const [
        Size(1920, 945),
        Size(1366, 650),
        Size(844, 390),
        Size(390, 844),
        Size(280, 653),
      ]) {
        testWidgets('looks like the ${giving.name} at $size', (tester) async {
          await show(tester, 2, giving: giving, size: size);
          await ask(tester, active: 2, rested: 3);
          expect(looksRested(tester, active, giving), isFalse);
          expect(looksRested(tester, rested, giving), isTrue);
          for (final (choice, word) in [
            (active, 'Active'),
            (rested, 'Rested'),
          ]) {
            expect(
              find.descendant(of: choice, matching: find.text(word)),
              findsOneWidget,
            );
            final place = tester.getRect(choice);
            expect(
              (Offset.zero & size).expandToInclude(place),
              Offset.zero & size,
            );
          }
          await tester.tap(rested);
          await tester.pumpAndSettle();
          final sent = repo.sentMessages.whereType<SubmitMatchActionMessage>();
          expect((sent.last.action as SelectTargetsAction).targetInstanceIds, [
            ReturnEnergyEffect.rested,
          ]);
        });
      }
    }

    testWidgets('only shows what there is, also for the second player', (
      tester,
    ) async {
      await show(tester, 2, giving: .chest, seat: .p2);
      await ask(tester, active: 2, rested: 0, seat: .p2);
      expect(active, findsOneWidget);
      expect(rested, findsNothing);
      await ask(tester, active: 0, rested: 2, seat: .p2);
      expect(active, findsNothing);
      expect(rested, findsOneWidget);
    });

    testWidgets('follows the settings while it is asked', (tester) async {
      await show(tester, 2, giving: .chest);
      await ask(tester, active: 2, rested: 3);
      looks.look = looks.look.copyWith(energyGiving: .fruit);
      await tester.pumpAndSettle();
      expect(looksRested(tester, active, .fruit), isFalse);
      expect(looksRested(tester, rested, .fruit), isTrue);
      looks.look = looks.look.copyWith(energyGiving: .button);
      await tester.pumpAndSettle();
      expect(looksRested(tester, rested, .button), isTrue);
    });
  });
}
