import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/hand_row.dart';
import 'package:corsair_table/src/ui/table_effects.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'moment_matches.dart';

/// A hand makes room for a card when it lands there, and not before.
void main() {
  /// A match in which each player has five cards in the hand and four Life.
  GameState match(String id) {
    final dealt = GameEngine(momentCatalog)
        .createMatch(
          matchId: id,
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 1,
        )
        .valueOrNull!
        .copyWith(phase: .main, clearPrompt: true);
    return PlayerSeat.values.fold(dealt, (state, seat) {
      final board = state.boardOf(seat);
      final cards = [...board.hand, ...board.life, ...board.deck];
      return state.withBoard(
        seat,
        board.copyWith(
          hand: cards.take(5).toList(),
          life: cards.skip(5).take(4).toList(),
          deck: cards.skip(9).toList(),
        ),
      );
    });
  }

  final start = match('m');

  GameState next(
    GameState state,
    PlayerSeat seat,
    PlayerBoardState board, {
    String type = 'cardsMoved',
    String? source,
  }) => state
      .withBoard(seat, board)
      .copyWith(
        sequence: state.sequence + 1,
        log: [
          ...state.log,
          GameLogEntry(
            sequence: state.sequence + 1,
            turnNumber: 1,
            actor: seat,
            type: type,
            message: 'Cards moved.',
            sourceInstanceId: source,
          ),
        ],
      );

  GameState drawn(GameState state, PlayerSeat seat, int count) {
    final board = state.boardOf(seat);
    return next(
      state,
      seat,
      board.copyWith(
        deck: board.deck.skip(count).toList(),
        hand: [...board.hand, ...board.deck.take(count)],
      ),
      type: 'cardsDrawn',
    );
  }

  Future<void> show(
    WidgetTester tester,
    GameState state,
    ViewerRole viewer, {
    double width = 1280,
    bool isStill = false,
    ValueChanged<String>? onSlide,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: isStill);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final active = TableActive(
      mode: .online,
      p1Handle: 'Ana',
      p2Handle: 'Ben',
      projectedState: projectGameState(state, viewer),
    );
    final board = active.bottomBoard;
    Widget anchor(TablePlace place) => EffectAnchor(
      place: place,
      child: const SizedBox(width: 80, height: 112),
    );
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: TableEffects(
          active: active,
          catalog: momentCatalog,
          child: EffectAnchor(
            place: const .boards(),
            child: Column(
              children: [
                anchor(.deck(board.seat)),
                anchor(.life(board.seat)),
                for (final card in [board.leader, ...board.laidCharacters])
                  KeyedSubtree(
                    key: ValueKey(card.instanceId),
                    child: anchor(.card(card.instanceId)),
                  ),
                const Spacer(),
                SizedBox(
                  height: 120,
                  child: HandRow(
                    ids: [
                      for (final card in board.visibleHand!) card.instanceId,
                    ],
                    cardWidth: 80,
                    open: null,
                    isUp: (_) => false,
                    front: null,
                    isCarrying: false,
                    staysOpen: false,
                    onSlide: onSlide ?? (_) {},
                    cardBuilder: (id) => anchor(.card(id)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Finder placeOf(String id) => find.byKey(ValueKey('hand_place_$id'));
  double leftOf(WidgetTester tester, String id) =>
      tester.getTopLeft(placeOf(id)).dx;
  List<double> leftsOf(WidgetTester tester, Iterable<CardInstance> cards) => [
    for (final card in cards) leftOf(tester, card.instanceId),
  ];
  double opacityOf(WidgetTester tester, String id) => tester
      .widget<Opacity>(
        find.descendant(of: placeOf(id), matching: find.byType(Opacity)).first,
      )
      .opacity;

  /// The left edges of [count] cards that all have room side by side.
  List<double> sideBySide(int count) => [
    for (var i = 0; i < count; i++) (1280 - 80 - 88 * (count - 1)) / 2 + i * 88,
  ];

  for (final seat in PlayerSeat.values) {
    final viewer = seat == .p1 ? ViewerRole.p1 : ViewerRole.p2;

    testWidgets('a drawn card gets its room when it lands, ${seat.name}', (
      tester,
    ) async {
      await show(tester, start, viewer);
      await tester.pumpAndSettle();
      final old = start.boardOf(seat).hand;
      final before = leftsOf(tester, old);
      expect(before, sideBySide(old.length));

      final after = drawn(start, seat, 1);
      final id = after.boardOf(seat).hand.last.instanceId;
      await show(tester, after, viewer);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        expect(leftsOf(tester, old), before, reason: '${i * 20} ms');
        expect(opacityOf(tester, id), 0);
        await tester.pump(const Duration(milliseconds: 20));
      }
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(leftOf(tester, old.first.instanceId), lessThan(before.first));
      expect(opacityOf(tester, id), 0, reason: 'The room comes first.');
      await tester.pumpAndSettle();
      expect(opacityOf(tester, id), 1);
      expect(
        leftsOf(tester, after.boardOf(seat).hand),
        sideBySide(old.length + 1),
      );
    });

    testWidgets('each of several cards gets its own room, ${seat.name}', (
      tester,
    ) async {
      await show(tester, start, viewer);
      await tester.pumpAndSettle();
      final old = start.boardOf(seat).hand;
      final after = drawn(start, seat, 3);
      await show(tester, after, viewer);
      await tester.pump();
      final seen = <double>{};
      var landed = Offset.infinite;
      for (var i = 0; i < 100; i++) {
        seen.add(leftOf(tester, old.first.instanceId));
        // The others move the place of a card while it flies there.
        final flying = find.byType(BoardCardTile);
        if (flying.evaluate().length == 1) {
          final last = after.boardOf(seat).hand.last.instanceId;
          landed = tester.getCenter(flying) - tester.getCenter(placeOf(last));
        }
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(landed.dx.abs(), lessThan(3));
      final lefts = [...seen];
      // It only ever goes outwards, and takes more than one step to do so.
      expect(lefts, [...lefts]..sort((a, b) => b.compareTo(a)));
      expect(lefts.length, greaterThan(10));
      await tester.pumpAndSettle();
      expect(
        leftsOf(tester, after.boardOf(seat).hand),
        sideBySide(old.length + 3),
      );
    });

    testWidgets('a card from play or from Life waits, too, ${seat.name}', (
      tester,
    ) async {
      final board = start.boardOf(seat);
      final inPlay = start.withBoard(
        seat,
        board.copyWith(
          characters: [board.deck.first],
          deck: board.deck.skip(1).toList(),
        ),
      );
      final from = inPlay.boardOf(seat);
      for (final after in [
        next(
          inPlay,
          seat,
          from.copyWith(
            characters: const [],
            hand: [...from.hand, ...from.characters],
          ),
        ),
        next(
          inPlay,
          seat,
          from.copyWith(
            life: from.life.skip(1).toList(),
            hand: [...from.hand, from.life.first],
          ),
          type: 'lifeAddedToHand',
        ),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await show(tester, inPlay, viewer);
        await tester.pumpAndSettle();
        final before = leftsOf(tester, from.hand);
        await show(tester, after, viewer);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(leftsOf(tester, from.hand), before);
        await tester.pumpAndSettle();
        expect(
          leftsOf(tester, after.boardOf(seat).hand),
          sideBySide(from.hand.length + 1),
        );
      }
    });
  }

  testWidgets('the match goes on while cards are on their way', (tester) async {
    await show(tester, start, .p1);
    await tester.pumpAndSettle();
    final two = drawn(start, .p1, 2);
    await show(tester, two, .p1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // One of them leaves again before it was there, and another one comes.
    final board = two.p1;
    final left = next(
      two,
      .p1,
      board.copyWith(
        hand: board.hand.take(board.hand.length - 1).toList(),
        characters: [board.hand.last],
      ),
    );
    await show(tester, left, .p1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final more = drawn(left, .p1, 1);
    await show(tester, more, .p1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(leftsOf(tester, more.p1.hand), sideBySide(more.p1.hand.length));
    for (final card in more.p1.hand) {
      expect(opacityOf(tester, card.instanceId), 1);
    }
  });

  testWidgets('another match has its own hand at once', (tester) async {
    await show(tester, start, .p1);
    await tester.pumpAndSettle();
    await show(tester, drawn(start, .p1, 2), .p1);
    await tester.pump();
    final other = drawn(match('other'), .p1, 1);
    await show(tester, other, .p1);
    await tester.pumpAndSettle();
    expect(leftsOf(tester, other.p1.hand), sideBySide(other.p1.hand.length));
  });

  testWidgets('the table turns while a card is on its way', (tester) async {
    await show(tester, start, .p1);
    await tester.pumpAndSettle();
    final after = drawn(start, .p1, 2);
    await show(tester, after, .p1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    for (final (viewer, seat) in const [
      (ViewerRole.p2, PlayerSeat.p2),
      (ViewerRole.p1, PlayerSeat.p1),
    ]) {
      await show(tester, after, viewer);
      await tester.pump();
      final hand = after.boardOf(seat).hand;
      expect(leftsOf(tester, hand), sideBySide(hand.length));
      for (final card in hand) {
        expect(opacityOf(tester, card.instanceId), 1);
      }
      await tester.pumpAndSettle();
      expect(leftsOf(tester, hand), sideBySide(hand.length));
    }
  });

  testWidgets('a finger slides over the cards that are there', (tester) async {
    final full = drawn(start, .p1, 10);
    final slid = <String>[];
    await show(tester, full, .p1, width: 280, onSlide: slid.add);
    await tester.pumpAndSettle();
    final after = drawn(full, .p1, 1);
    await show(tester, after, .p1, width: 280, onSlide: slid.add);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final row = tester.getRect(find.byType(HandRow));
    final finger = await tester.startGesture(row.center);
    await finger.moveBy(const Offset(30, 0));
    await finger.moveTo(row.centerRight - const Offset(1, 0));
    // The last one is not there yet.
    expect(slid.last, full.p1.hand.last.instanceId);
    // It lands below the finger, which finds it then.
    await tester.pumpAndSettle();
    await finger.moveBy(const Offset(-1, 0));
    expect(slid.last, after.p1.hand.last.instanceId);
    await finger.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a place that gets another parent is still found', (
    tester,
  ) async {
    final key = GlobalKey();
    final place = TablePlace.card('moved');
    Widget table({required bool isLeft}) {
      final anchor = EffectAnchor(
        key: key,
        place: place,
        child: const SizedBox(width: 40, height: 56),
      );
      return RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: TableEffects(
          active: TableActive(
            mode: .online,
            p1Handle: 'Ana',
            p2Handle: 'Ben',
            projectedState: projectGameState(start, .p1),
          ),
          catalog: momentCatalog,
          child: Row(
            children: [
              SizedBox(width: 200, child: isLeft ? anchor : null),
              SizedBox(width: 200, child: isLeft ? null : anchor),
            ],
          ),
        ),
      );
    }

    await tester.pumpWidget(table(isLeft: true));
    expect(pageRectOf(key.currentContext!, place)!.left, lessThan(200));
    await tester.pumpWidget(table(isLeft: false));
    expect(
      pageRectOf(key.currentContext!, place)!.left,
      greaterThanOrEqualTo(200),
    );
  });

  testWidgets('without animations the room is there at once', (tester) async {
    await show(tester, start, .p1, isStill: true);
    await tester.pumpAndSettle();
    final after = drawn(start, .p1, 1);
    await show(tester, after, .p1, isStill: true);
    await tester.pump();
    expect(leftsOf(tester, after.p1.hand), sideBySide(after.p1.hand.length));
    expect(opacityOf(tester, after.p1.hand.last.instanceId), 1);
  });

  testWidgets('a card on its way covers no other in a full hand', (
    tester,
  ) async {
    final full = drawn(start, .p1, 30 - start.p1.hand.length);
    await show(tester, full, .p1, width: 280);
    await tester.pumpAndSettle();
    final last = full.p1.hand.last.instanceId;
    final after = drawn(full, .p1, 1);
    await show(tester, after, .p1, width: 280);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final target = tester.renderObject(
      find
          .descendant(of: placeOf(last), matching: find.byType(MouseRegion))
          .first,
    );
    final rect = tester.getRect(placeOf(last));
    for (final at in [
      rect.centerLeft + const Offset(1, 0),
      rect.centerRight - const Offset(1, 0),
    ]) {
      expect(
        tester.hitTestOnBinding(at).path.map((entry) => entry.target),
        contains(target),
      );
    }
    // Nothing covers the new one once it is there.
    await tester.pumpAndSettle();
    final landed = after.p1.hand.last.instanceId;
    final own = tester.renderObject(
      find
          .descendant(of: placeOf(landed), matching: find.byType(MouseRegion))
          .first,
    );
    final place = tester.getRect(placeOf(landed));
    for (final at in [
      place.centerLeft + const Offset(1, 0),
      place.centerRight - const Offset(1, 0),
    ]) {
      expect(
        tester.hitTestOnBinding(at).path.map((entry) => entry.target),
        contains(own),
      );
    }
  });

  for (final style in [MomentStyle.values.first, MomentStyle.slam]) {
    testWidgets('no hand of a whole match makes room too early, '
        '${style.name}', (tester) async {
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: momentCatalog, onlineRepository: repo);
      addTearDown(cubit.close);
      final looks = PlayerLooks(MemoryAppStorage())
        ..look = const PlayerLook().withMoments(CardMoment.values, style);
      addTearDown(looks.dispose);
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<void> emit(GameState state) async {
        repo.emit(
          MatchSnapshotMessage(
            state: projectGameState(state, .p1),
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
          ),
        );
        for (var i = 0; i < 3; i++) {
          await tester.pump();
        }
      }

      final states = momentMatches.first;
      await cubit.joinOnlineMatch(matchId: 'm');
      await emit(states.first);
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
              child: GameTableScreen(onBack: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      var gains = 0;
      for (var i = 1; i < states.length; i++) {
        final was = {for (final card in states[i - 1].p1.hand) card.instanceId};
        final now = [for (final card in states[i].p1.hand) card.instanceId];
        final isGain = now.length > was.length && now.toSet().containsAll(was);
        final before = [
          if (isGain)
            for (final id in was) leftOf(tester, id),
        ];
        await emit(states[i]);
        if (isGain) {
          gains++;
          await tester.pump(const Duration(milliseconds: 60));
          expect(
            [for (final id in was) leftOf(tester, id)],
            before,
            reason: 'step $i',
          );
        }
        await tester.pumpAndSettle();
        if (!isGain) continue;
        for (final id in now) {
          expect(opacityOf(tester, id), 1, reason: 'step $i');
        }
      }
      expect(gains, greaterThan(3));
      expect(tester.takeException(), isNull);
    });
  }
}
