import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/attack_arrow.dart';
import 'package:corsair_table/src/ui/custom_frame.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

final _carried = _key('corsair_carried_card');
final _aim = _key('corsair_attack_aim');

/// How strongly the place [name] of the player lights up.
double _lightOf(WidgetTester tester, String name) =>
    ((tester.widget<DecoratedBox>(_key('corsair_landing_p1_$name')).decoration
                    as BoxDecoration)
                .border
            as Border?)
        ?.top
        .width ??
    0;

/// Whether the place [name] of the player lights up.
bool _lightsUp(WidgetTester tester, String name) =>
    (tester.widget<DecoratedBox>(_key('corsair_landing_p1_$name')).decoration
            as BoxDecoration)
        .border !=
    null;

void main() {
  final catalog = buildStarterCatalog();

  Future<TableCubit> pumpTurn3(
    WidgetTester tester, {
    Size size = const Size(1920, 1000),
    Brightness brightness = .dark,
    int seed = 0xFF6B2D5C,
    PlayerLook look = const PlayerLook(),
  }) async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red));
    await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
    await cubit.submitAction(const MulliganAction(keepHand: true));
    await cubit.endTurn();
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final looks = PlayerLooks(MemoryAppStorage())..look = look;
    addTearDown(looks.dispose);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
          home: BlocProvider.value(
            value: cubit,
            child: GameTableScreen(
              cardArtBuilder: (_, card, _) => Text('picture of ${card.id}'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  TableActive now(TableCubit cubit) => cubit.state as TableActive;

  /// A Character of the hand that can be played.
  CardInstance playable(TableCubit cubit) =>
      now(cubit).bottomBoard.visibleHand!.firstWhere(
        (card) =>
            now(cubit).legalHints!.playableHandIds.contains(card.instanceId) &&
            catalog.require(card.cardId).type == .character,
      );

  bool isInHand(TableCubit cubit, CardInstance card) =>
      now(cubit).bottomBoard.visibleHand!
          .any((c) => c.instanceId == card.instanceId);

  for (final (kind, size, brightness, seed) in const [
    (PointerDeviceKind.mouse, Size(1920, 1000), Brightness.dark, 0xFF6B2D5C),
    (PointerDeviceKind.touch, Size(390, 844), Brightness.light, 0xFF1B5E20),
  ]) {
    testWidgets('a card of the hand is carried to its place (${kind.name})', (
      tester,
    ) async {
      final cubit = await pumpTurn3(
        tester,
        size: size,
        brightness: brightness,
        seed: seed,
      );
      final card = playable(cubit);
      final inHand = _key('corsair_hand_${card.instanceId}');
      await tester.ensureVisible(inHand);
      await tester.pumpAndSettle();
      // The next card may cover all of it but its left edge.
      final grip = tester.getRect(inHand).centerLeft + const Offset(10, 0);

      final drag = await tester.startGesture(grip, kind: kind);
      await drag.moveBy(const Offset(0, -30));
      await tester.pumpAndSettle();
      // The real picture, and where it would go.
      expect(
        find.descendant(
          of: _carried,
          matching: find.text('picture of ${card.cardId}'),
        ),
        findsOneWidget,
      );
      expect(_lightsUp(tester, 'char_0'), isTrue);
      // Any other free place can be chosen, too.
      expect(_lightsUp(tester, 'char_4'), isTrue);
      expect(_lightOf(tester, 'char_0'), _lightOf(tester, 'char_4'));

      // Let go beside the table, it goes back.
      await drag.up();
      await tester.pump(const Duration(milliseconds: 16));
      expect(_carried, findsOneWidget);
      await tester.pumpAndSettle();
      expect(_carried, findsNothing);
      expect(_lightsUp(tester, 'char_0'), isFalse);
      expect(isInHand(cubit, card), isTrue);

      // Anywhere on the table is good enough.
      final again = await tester.startGesture(grip, kind: kind);
      await again.moveBy(const Offset(0, -30));
      await again.moveTo(
        tester.getRect(_key('corsair_drop_zone')).topCenter +
            const Offset(0, 40),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        _lightOf(tester, 'char_0'),
        greaterThan(_lightOf(tester, 'char_1')),
      );
      await again.up();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(_carried, findsNothing);
      expect(isInHand(cubit, card), isFalse);
      expect(
        now(cubit).bottomBoard.characters.single.instanceId,
        card.instanceId,
      );
    });

    testWidgets('the player chooses the place of a card (${kind.name})', (
      tester,
    ) async {
      final cubit = await pumpTurn3(
        tester,
        size: size,
        brightness: brightness,
        seed: seed,
      );
      final card = playable(cubit);
      final inHand = _key('corsair_hand_${card.instanceId}');
      await tester.ensureVisible(inHand);
      await tester.pumpAndSettle();
      Rect place(int i) => tester.getRect(_key('corsair_landing_p1_char_$i'));
      // A finger is below the card that it carries.
      Offset over(int i) =>
          place(i).center +
          Offset(0, kind == .touch ? place(i).height * 0.4 : 0);
      final drag = await tester.startGesture(
        tester.getRect(inHand).centerLeft + const Offset(10, 0),
        kind: kind,
      );
      await drag.moveBy(const Offset(0, -30));
      for (final i in [1, 3]) {
        await drag.moveTo(over(i));
        await tester.pumpAndSettle();
        for (var other = 0; other < 5; other++) {
          expect(
            _lightOf(tester, 'char_$other'),
            other == i ? 4 : 2,
            reason: 'over $i: $other',
          );
        }
      }
      await drag.up();
      await tester.pumpAndSettle();
      final board = now(cubit).bottomBoard;
      expect(board.characterSpots, [3]);
      expect(board.characters.single.instanceId, card.instanceId);
      final there = tester.getRect(_key('corsair_card_${card.instanceId}'));
      expect((there.center - place(3).center).distance, lessThan(2));
      for (var i = 0; i < 5; i++) {
        expect(_lightsUp(tester, 'char_$i'), isFalse);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('an attack is an arrow that finds its target (${kind.name})', (
      tester,
    ) async {
      final cubit = await pumpTurn3(
        tester,
        size: size,
        brightness: brightness,
        seed: seed,
      );
      final own = now(cubit).bottomBoard.leader.instanceId;
      final other = now(cubit).topBoard.leader.instanceId;
      final from = tester.getCenter(_key('corsair_card_$own'));
      final target = tester.getRect(_key('corsair_card_$other'));
      BoardCardTile tile(String id) => tester.widget(_key('corsair_card_$id'));

      final drag = await tester.startGesture(from, kind: kind);
      await drag.moveBy(const Offset(0, -30));
      await tester.pumpAndSettle();
      expect(_aim, findsOneWidget);
      expect(_carried, findsNothing);
      expect(tile(other).highlighted, isTrue);
      expect(tile(other).inBattle, isFalse);

      // A little beside it counts, too.
      await drag.moveTo(target.bottomCenter + const Offset(0, 3));
      await tester.pumpAndSettle();
      expect(tile(other).inBattle, isTrue);

      // Away from it again, nothing happens.
      await drag.moveTo(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(tile(other).inBattle, isFalse);
      await drag.up();
      await tester.pumpAndSettle();
      expect(_aim, findsNothing);
      expect(now(cubit).bottomBoard.leader.rested, isFalse);

      final again = await tester.startGesture(from, kind: kind);
      await again.moveBy(const Offset(0, -30));
      await again.moveTo(target.center);
      await again.up();
      await tester.pumpAndSettle();
      expect(_aim, findsNothing);
      expect(now(cubit).bottomBoard.leader.rested, isTrue);
    });
  }

  testWidgets('a tap on a free place plays the chosen card there', (
    tester,
  ) async {
    final cubit = await pumpTurn3(tester);
    final place = _key('corsair_landing_p1_char_2');
    // Without a card, it does nothing.
    await tester.tap(place);
    await tester.pumpAndSettle();
    expect(now(cubit).bottomBoard.characters, isEmpty);
    expect(_lightsUp(tester, 'char_2'), isFalse);

    final card = playable(cubit);
    cubit.selectHandCard(card.instanceId);
    await tester.pumpAndSettle();
    expect(_lightsUp(tester, 'char_2'), isTrue);
    expect(_lightsUp(tester, 'stage'), isFalse);
    expect(find.bySemanticsLabel(RegExp('^Play to .* 3')), findsOneWidget);
    await tester.tap(place);
    await tester.pumpAndSettle();
    expect(now(cubit).bottomBoard.characterSpots, [2]);
    expect(isInHand(cubit, card), isFalse);
    expect(_lightsUp(tester, 'char_1'), isFalse);
  });

  testWidgets('a mouse drags sideways, and Escape puts the card back', (
    tester,
  ) async {
    final cubit = await pumpTurn3(tester);
    final card = playable(cubit);
    final at = tester.getCenter(_key('corsair_hand_${card.instanceId}'));
    final drag = await tester.startGesture(at, kind: .mouse);
    await drag.moveBy(const Offset(20, 0));
    await tester.pumpAndSettle();
    expect(_carried, findsOneWidget);
    await drag.moveTo(tester.getCenter(_key('corsair_drop_zone')));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_carried, findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    expect(isInHand(cubit, card), isTrue);
  });

  for (final isStill in [false, true]) {
    testWidgets('the light of the arrow runs only while it is there, and '
        'not for those who want less motion: $isStill', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: isStill);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final cubit = await pumpTurn3(tester);
      final own = now(cubit).bottomBoard.leader.instanceId;
      final drag = await tester.startGesture(
        tester.getCenter(_key('corsair_card_$own')),
        kind: .mouse,
      );
      expect(customFrameClock.isRunning, isFalse);
      await drag.moveTo(tester.getCenter(_key('corsair_drop_zone')));
      await tester.pump();
      expect(_aim, findsOneWidget);
      expect(customFrameClock.isRunning, !isStill);
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
      await drag.up();
      await tester.pumpAndSettle();
      expect(_aim, findsNothing);
      expect(customFrameClock.isRunning, isFalse);
    });
  }

  testWidgets('an attack is aimed with the chosen arrow', (tester) async {
    final cubit = await pumpTurn3(
      tester,
      look: const PlayerLook(arrow: .fire, theirArrow: .brush),
    );
    ArrowStyle style() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<AttackArrowPainter>()
        .single
        .style;
    final own = now(cubit).bottomBoard.leader.instanceId;
    final other = now(cubit).topBoard.leader.instanceId;
    final drag = await tester.startGesture(
      tester.getCenter(_key('corsair_card_$own')),
      kind: .mouse,
    );
    await drag.moveTo(tester.getCenter(_key('corsair_card_$other')));
    await tester.pump();
    expect(_aim, findsOneWidget);
    expect(style(), ArrowStyle.fire);
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a mouse that shakes a little still clicks', (tester) async {
    final cubit = await pumpTurn3(tester);
    final own = now(cubit).bottomBoard.leader.instanceId;
    final click = await tester.startGesture(
      tester.getCenter(_key('corsair_card_$own')),
      kind: .mouse,
    );
    await click.moveBy(const Offset(3, 2));
    await click.up();
    await tester.pumpAndSettle();
    expect(now(cubit).selectedAttackerInstanceId, own);
  });

  testWidgets('a chosen card with its buttons can still be dragged', (
    tester,
  ) async {
    final cubit = await pumpTurn3(tester);
    final own = now(cubit).bottomBoard.leader.instanceId;
    final other = now(cubit).topBoard.leader.instanceId;
    await tester.tap(_key('corsair_card_$own'));
    await tester.pumpAndSettle();
    expect(now(cubit).selectedAttackerInstanceId, own);
    final drag = await tester.startGesture(
      tester.getRect(_key('corsair_card_$own')).topCenter + const Offset(0, 40),
      kind: .mouse,
    );
    await drag.moveBy(const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(_aim, findsOneWidget);
    await drag.moveTo(tester.getCenter(_key('corsair_card_$other')));
    await drag.up();
    await tester.pumpAndSettle();
    expect(now(cubit).bottomBoard.leader.rested, isTrue);
  });

  testWidgets('a card goes back if the turn ends while it is held', (
    tester,
  ) async {
    final cubit = await pumpTurn3(tester);
    final card = playable(cubit);
    final inHand = _key('corsair_hand_${card.instanceId}');
    final drag = await tester.startGesture(
      tester.getCenter(inHand),
      kind: .mouse,
    );
    await drag.moveTo(tester.getCenter(_key('corsair_drop_zone')));
    await tester.pumpAndSettle();
    expect(_carried, findsOneWidget);
    await cubit.concede();
    await tester.pumpAndSettle();
    expect(_carried, findsNothing);
    expect(isInHand(cubit, card), isTrue);
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a second pointer does not take over a drag', (tester) async {
    final cubit = await pumpTurn3(tester);
    final card = playable(cubit);
    final own = now(cubit).bottomBoard.leader.instanceId;
    final drag = await tester.startGesture(
      tester.getCenter(_key('corsair_hand_${card.instanceId}')),
    );
    await drag.moveBy(const Offset(0, -40));
    final second = await tester.startGesture(
      tester.getCenter(_key('corsair_card_$own')),
      pointer: 7,
    );
    await second.moveBy(const Offset(0, -40));
    await tester.pumpAndSettle();
    expect(_carried, findsOneWidget);
    expect(_aim, findsNothing);
    await second.up();
    await tester.pumpAndSettle();
    expect(_carried, findsOneWidget);
    await drag.up();
    await tester.pumpAndSettle();
    expect(_carried, findsNothing);
  });

  group('online', () {
    final start = GameEngine(catalog)
        .createMatch(
          matchId: 'drag',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 5,
        )
        .valueOrNull!;
    final characters = [
      for (final card in start.p1.deck)
        if (catalog.require(card.cardId).type == .character) card,
    ];
    final card = characters[5];
    GameState withBoard(int inPlay, {bool isPlayed = false}) => start
        .withBoard(
          .p1,
          start.p1.copyWith(
            characters: [...characters.take(inPlay), if (isPlayed) card],
            hand: [if (!isPlayed) card],
            activeEnergy: 10,
            energyDeck: 0,
          ),
        )
        .copyWith(
          clearPrompt: true,
          phase: .main,
          activePlayer: .p1,
          turnNumber: 5,
          sequence: isPlayed ? 21 : 20,
        );

    late FakeMatchSessionRepository repo;

    void emit(GameState state) => repo.emit(
      MatchSnapshotMessage(
        state: projectGameState(state, .p1),
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
      ),
    );

    Iterable<GameAction> sent() => repo.sentMessages
        .whereType<SubmitMatchActionMessage>()
        .map((message) => message.action);

    /// Drops the card on the table, and waits a little.
    Future<void> drop(
      WidgetTester tester,
      GameState state, {
      bool isStill = false,
    }) async {
      repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'drag');
      emit(state);
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(1280, 800),
              disableAnimations: isStill,
            ),
            child: BlocProvider.value(
              value: cubit,
              child: const GameTableScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(
        tester.getCenter(_key('corsair_hand_${card.instanceId}')),
        kind: .mouse,
      );
      await drag.moveTo(tester.getCenter(_key('corsair_drop_zone')));
      await tester.pump();
      expect(_carried, findsOneWidget);
      await drag.up();
      await tester.pumpAndSettle();
    }

    for (final isStill in [false, true]) {
      testWidgets('a dropped card waits for the answer, still: $isStill', (
        tester,
      ) async {
        await drop(tester, withBoard(0), isStill: isStill);
        expect(sent().single, isA<PlayCardAction>());
        expect(_carried, findsOneWidget);
        emit(withBoard(0, isPlayed: true));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(_carried, findsNothing);
        expect(_key('corsair_card_${card.instanceId}'), findsOneWidget);
      });
    }

    testWidgets('a refused card goes back', (tester) async {
      await drop(tester, withBoard(0));
      repo.emit(
        const MatchActionRejectedMessage(
          code: .invalidDeck,
          message: 'Not now',
          currentSequence: 20,
        ),
      );
      await tester.pumpAndSettle();
      expect(_carried, findsNothing);
      expect(_key('corsair_hand_${card.instanceId}'), findsOneWidget);
    });

    testWidgets('without an answer it goes back, and one still counts', (
      tester,
    ) async {
      await drop(tester, withBoard(0));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(_carried, findsNothing);
      emit(withBoard(0, isPlayed: true));
      await tester.pumpAndSettle();
      expect(_key('corsair_card_${card.instanceId}'), findsOneWidget);
    });

    testWidgets('the Characters of both sides stay where they are', (
      tester,
    ) async {
      Rect place(PlayerSeat seat, int i) =>
          tester.getRect(_key('corsair_landing_${seat.name}_char_$i'));
      Offset at(String id) => tester.getCenter(_key('corsair_card_$id'));
      final theirs = [
        for (final card in start.p2.deck)
          if (catalog.require(card.cardId).type == .character) card,
      ];
      // Each side has its Characters on the spots 0, 1, and 4.
      final before = [(start.p1, characters), (start.p2, theirs)].fold(
        withBoard(0),
        (state, side) {
          final (board, all) = side;
          return state.withBoard(
            board.seat,
            state
                .boardOf(board.seat)
                .copyWith(characters: all.take(2).toList())
                .copyWith(characters: all.take(3).toList(), newSpot: 4),
          );
        },
      );
      await drop(tester, before);
      // The first free place, because the player has chosen none.
      expect((sent().single as PlayCardAction).spot, isNull);
      expect(_lightOf(tester, 'char_2'), 4);

      // The first one of each side leaves.
      emit(
        PlayerSeat.values
            .fold(before, (state, seat) {
              final board = state.boardOf(seat);
              return state.withBoard(
                seat,
                board.copyWith(characters: board.characters.sublist(1)),
              );
            })
            .copyWith(sequence: 22),
      );
      await tester.pumpAndSettle();
      for (final (seat, all) in [
        (PlayerSeat.p1, characters),
        (PlayerSeat.p2, theirs),
      ]) {
        for (final (index, spot) in [(1, 1), (2, 4)]) {
          expect(
            (at(all[index].instanceId) - place(seat, spot).center).distance,
            lessThan(2),
          );
        }
        expect(
          find.descendant(
            of: _key('corsair_landing_${seat.name}_char_0'),
            matching: _key('zone_empty_char_0'),
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('on a full board it goes back until there is room', (
      tester,
    ) async {
      await drop(tester, withBoard(5));
      expect(sent(), isEmpty);
      expect(_carried, findsNothing);
      expect(_key('corsair_room_banner'), findsOneWidget);
    });
  });
}
