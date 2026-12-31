import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/energy_gauge.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../with_energy_button.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  final catalog = buildStarterCatalog();
  final engine = GameEngine(catalog);
  final start = engine
      .createMatch(
        matchId: 'giving',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;
  final characters = [
    for (final card in start.p1.deck)
      if (catalog.require(card.cardId).type == .character) card,
  ].take(4).toList();
  final [_, _, chosen, other] = [for (final c in characters) c.instanceId];

  GameState withEnergy(int active) => start
      .withBoard(
        .p1,
        start.p1.copyWith(
          characters: characters,
          hand: start.p1.deck.reversed.take(5).toList(),
          activeEnergy: active,
          energyDeck: 0,
        ),
      )
      .copyWith(
        phase: .main,
        turnNumber: 5,
        activePlayer: .p1,
        clearPrompt: true,
      );

  late FakeMatchSessionRepository repo;
  late TableCubit cubit;

  Future<void> show(WidgetTester tester, int energy, Size size) async {
    repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'giving');
    repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(withEnergy(energy), .p1),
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
    await tester.tap(_key(key));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  List<(String, int)> given() => [
    for (final message
        in repo.sentMessages.whereType<SubmitMatchActionMessage>())
      if (message.action case AttachEnergyAction(
        :final targetInstanceId,
        :final amount,
      ))
        (targetInstanceId, amount),
  ];

  const sizes = [
    Size(1920, 945),
    Size(1366, 650),
    Size(844, 390),
    Size(390, 844),
    Size(360, 640),
  ];
  for (final size in sizes) {
    for (final energy in [2, 10, 24]) {
      testWidgets('a finger slides to any of $energy at $size', (tester) async {
        await show(tester, energy, size);
        await tap(tester, 'corsair_attach_energy');
        await tap(tester, 'corsair_card_$chosen');
        final gauge = tester.getRect(_key('corsair_energy_gauge'));
        expect((Offset.zero & size).expandToInclude(gauge), Offset.zero & size);
        // Where the finger is lifted, the amount stays, and nothing is given.
        for (final amount in [energy, 1, energy ~/ 2 + 1]) {
          await tester.tap(_key('corsair_energy_level_$amount'));
          await tester.pumpAndSettle();
          expect(find.text('Give $amount'), findsOneWidget);
        }
        final from = tester.getCenter(_key('corsair_energy_level_1'));
        final to = tester.getCenter(_key('corsair_energy_level_$energy'));
        await tester.timedDragFrom(
          from,
          // Beyond the end is the end.
          Offset(0, to.dy - from.dy - 15),
          const Duration(milliseconds: 200),
        );
        await tester.pumpAndSettle();
        expect(given(), isEmpty);
        await tap(tester, 'corsair_give_energy');
        expect(given(), [(chosen, energy)]);
      });
    }
  }

  testWidgets('a mouse points at a level and clicks', (tester) async {
    await show(tester, 10, const Size(1920, 945));
    await tap(tester, 'corsair_attach_energy');
    await tap(tester, 'corsair_card_$chosen');
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    // No large card is in the way.
    await mouse.moveTo(tester.getCenter(_key('corsair_card_$chosen')));
    await tester.pump(CardPreviewHost.delay * 2);
    expect(_key('corsair_card_preview'), findsNothing);

    final seventh = tester.getCenter(_key('corsair_energy_level_7'));
    await mouse.moveTo(seventh);
    await tester.pump();
    expect(find.text('Give 7'), findsOneWidget);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: seventh, scrollDelta: const Offset(0, -20)),
    );
    await tester.pump();
    expect(find.text('Give 8'), findsOneWidget);
    // Two fingers on a touchpad are the same wheel, and drag nothing.
    final fingers = await tester.createGesture(kind: .trackpad);
    await fingers.panZoomStart(seventh);
    for (var to = 10.0; to <= 80; to += 10) {
      await fingers.panZoomUpdate(
        seventh,
        pan: Offset(0, to),
        timeStamp: const Duration(seconds: 1),
      );
      await tester.pump();
    }
    await fingers.panZoomEnd();
    await tester.pump();
    expect(find.text('Give 9'), findsOneWidget);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: seventh,
        scrollDelta: const Offset(0, 100),
        timeStamp: const Duration(seconds: 2),
      ),
    );
    await tester.pump();
    expect(find.text('Give 8'), findsOneWidget);
    // On its way to the button it crosses other levels, which do not count.
    for (final level in [6, 3, 1]) {
      await mouse.moveTo(tester.getCenter(_key('corsair_energy_level_$level')));
      await tester.pump();
      expect(find.text('Give $level'), findsOneWidget);
    }
    await mouse.moveTo(tester.getCenter(_key('corsair_give_energy')));
    await tester.pump();
    expect(find.text('Give 8'), findsOneWidget);
    await mouse.moveTo(seventh);
    await mouse.down(seventh);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(given(), [(chosen, 7)]);
  });

  testWidgets('a chosen card needs no second tap, and keys work', (
    tester,
  ) async {
    await show(tester, 10, const Size(1366, 650));
    await tap(tester, 'corsair_card_$chosen');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    expect(_key('corsair_energy_gauge'), findsOneWidget);
    expect(find.text('How many?'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4, character: '4');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(find.text('Give 5'), findsOneWidget);
    // Another card, and then none.
    await tap(tester, 'corsair_card_$other');
    expect(find.text('Give 1'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_key('corsair_energy_gauge'), findsNothing);
    expect((cubit.state as TableActive).attachingEnergy, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    await tap(tester, 'corsair_card_$other');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    // It gives, and does not end the turn.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(repo.sentMessages.whereType<SubmitMatchActionMessage>().length, 1);
    expect(given(), [(other, 2)]);
  });

  testWidgets('numbers with two digits can be typed', (tester) async {
    await show(tester, 24, const Size(1366, 650));
    await tap(tester, 'corsair_attach_energy');
    await tap(tester, 'corsair_card_$chosen');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5, character: '5');
    await tester.pump();
    expect(find.text('Give 15'), findsOneWidget);
    // There are no 157, so it is a new number.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7, character: '7');
    await tester.pump();
    expect(find.text('Give 7'), findsOneWidget);
    // Holding the key that gives does not end the turn.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(given(), [(chosen, 7)]);
    expect(repo.sentMessages.whereType<SubmitMatchActionMessage>().length, 1);
  });

  testWidgets('the gauge stays beside a card that is scrolled', (tester) async {
    // So low that both boards do not fit.
    await show(tester, 10, const Size(320, 420));
    await tap(tester, 'corsair_attach_energy');
    await tester.ensureVisible(_key('corsair_card_$chosen'));
    await tester.pumpAndSettle();
    await tap(tester, 'corsair_card_$chosen');
    final card = tester.getRect(_key('corsair_card_$chosen'));
    final position = tester
        .stateList<ScrollableState>(
          find.ancestor(
            of: _key('corsair_card_$chosen'),
            matching: find.byType(Scrollable),
          ),
        )
        .map((scrollable) => scrollable.position)
        .firstWhere((position) => position.maxScrollExtent > 20);
    position.jumpTo(position.pixels > 20 ? position.pixels - 20 : 20);
    await tester.pumpAndSettle();
    final now = tester.getRect(_key('corsair_card_$chosen'));
    expect(now.top, isNot(card.top));
    final place = tester
        .widget<CustomSingleChildLayout>(
          find.ancestor(
            of: _key('corsair_energy_gauge'),
            matching: find.byType(CustomSingleChildLayout),
          ),
        )
        .delegate;
    const small = Size.square(10);
    expect(
      place.getPositionForChild(const Size(700, 900), small).dy + 10,
      moreOrLessEquals(now.bottom),
    );
  });

  testWidgets('the last one is given at once', (tester) async {
    await show(tester, 1, const Size(1366, 650));
    await tap(tester, 'corsair_attach_energy');
    await tap(tester, 'corsair_card_$chosen');
    expect(given(), [(chosen, 1)]);
  });

  for (final size in sizes) {
    testWidgets('a card fills up to where Energy is dragged at $size', (
      tester,
    ) async {
      await show(tester, 10, size);
      final card = tester.getRect(_key('corsair_card_$chosen'));
      final drag = await tester.startGesture(
        tester.getCenter(_key('corsair_attach_energy')),
      );
      for (final (part, amount) in [(0.05, 1), (0.55, 6), (0.95, 10)]) {
        await drag.moveTo(card.bottomCenter - Offset(0, card.height * part));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.widget<EnergyFill>(find.byType(EnergyFill)).amount,
          amount,
        );
        expect(find.text('+$amount'), findsWidgets);
        // The line around the board is not over it, and no edge cuts it off.
        final outcome = _key('corsair_energy_outcome');
        final board = tester.renderObject(_key('corsair_landing_p1_board'));
        RenderObject? above = tester.renderObject(outcome);
        while (above != null && above != board) {
          above = above.parent;
        }
        expect(above, isNull, reason: 'It is painted as a part of the board');
        final label = tester.getRect(outcome);
        expect((Offset.zero & size).expandToInclude(label), Offset.zero & size);
        expect(label.bottom, lessThan(card.top));
      }
      // Beside the card, nothing is given.
      await drag.moveTo(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(EnergyFill), findsNothing);
      await drag.moveTo(card.bottomCenter - Offset(0, card.height * 0.35));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(given(), [(chosen, 4)]);
    });
  }

  testWidgets('beside the card, only breakpoints and the amount have a power', (
    tester,
  ) async {
    await show(tester, 10, const Size(1920, 945));
    final card = tester.getRect(_key('corsair_card_$chosen'));
    final drag = await tester.startGesture(
      tester.getCenter(_key('corsair_attach_energy')),
    );
    for (final (part, amount) in [(0.05, 1), (0.95, 10)]) {
      final pointer = card.bottomCenter - Offset(0, card.height * part);
      await drag.moveTo(pointer);
      await tester.pumpAndSettle();
      final steps = tester.widget<EnergyFill>(find.byType(EnergyFill)).steps;
      expect(steps.where((step) => step.isBreakpoint), isNotEmpty);
      for (final step in steps) {
        final level = _key('corsair_energy_level_${step.amount}');
        expect(
          find.descendant(of: level, matching: find.text('${step.power}')),
          step.isBreakpoint || step.amount == amount
              ? findsOneWidget
              : findsNothing,
        );
        // It does not cover the card that it is about.
        expect(tester.getRect(level).overlaps(card), isFalse);
      }
      // The level is as high as the pointer that chose it.
      final level = tester.getRect(_key('corsair_energy_level_$amount'));
      expect(pointer.dy, inInclusiveRange(level.top - 3, level.bottom));
    }
    await drag.up();
    await tester.pumpAndSettle();
  });

  test('each step has the power that the engine then gives', () {
    final state = withEnergy(6);
    final foe = state.p2.leader;
    for (final card in [state.p1.leader, ...characters]) {
      final steps = energySteps(
        projectGameState(state, .p1),
        catalog,
        seat: .p1,
        card: card,
        targets: {foe.instanceId},
      );
      expect(steps, hasLength(6));
      for (final EnergyStep(:amount, :power) in steps) {
        final after = engine
            .applyAction(
              state,
              .p1,
              AttachEnergyAction(
                targetInstanceId: card.instanceId,
                amount: amount,
              ),
            )
            .valueOrNull!;
        final now = after.findInPlay(card.instanceId)!.$2;
        expect(power, after.effectivePower(.p1, now, catalog));
      }
      // The Leader is on the first step that is enough for it, if not before.
      final need = state.effectivePower(.p2, foe, catalog);
      final before = state.effectivePower(.p1, card, catalog);
      final first = before >= need
          ? null
          : steps.where((step) => step.power >= need).firstOrNull;
      for (final step in steps) {
        expect(step.beats, step == first ? hasLength(1) : isEmpty);
      }
    }
  });
}
