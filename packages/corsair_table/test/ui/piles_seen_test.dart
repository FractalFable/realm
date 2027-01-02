import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/table_effects.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// A pile changes on the table when a card is seen to leave it or to get there,
/// and not before.
void main() {
  final catalog = buildStarterCatalog();
  final engine = GameEngine(catalog);
  final start = engine
      .createMatch(
        matchId: 'm',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 1,
      )
      .valueOrNull!
      .copyWith(phase: .main, clearPrompt: true);
  final caption = find.byKey(const ValueKey('corsair_reveal_text'));

  var seen = <PlayerSeat, PilesSeen>{};
  var draws = 0;

  GameState next(
    GameState state,
    PlayerSeat seat,
    PlayerBoardState board, {
    String type = 'cardsMoved',
    String? source,
    List<CardInstance> targets = const [],
    List<CardInstance> revealed = const [],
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
            targetInstanceIds: [for (final card in targets) card.instanceId],
            revealedCardIds: [for (final card in revealed) card.cardId],
          ),
        ],
      );

  /// The next [count] cards of the deck of [seat] are in its trash.
  GameState milled(GameState state, PlayerSeat seat, int count) {
    final board = state.boardOf(seat);
    final cards = board.deck.take(count).toList();
    return next(
      state,
      seat,
      board.copyWith(
        deck: board.deck.skip(count).toList(),
        trash: [...board.trash, ...cards],
      ),
      targets: cards,
      revealed: cards,
    );
  }

  TableActive table(GameState state, ViewerRole viewer) => TableActive(
    mode: .online,
    p1Handle: 'Ana',
    p2Handle: 'Ben',
    projectedState: projectGameState(state, viewer),
  );

  Future<void> show(
    WidgetTester tester,
    GameState state, {
    ViewerRole viewer = .p1,
    bool isStill = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: isStill);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final active = table(state, viewer);
    Widget place(TablePlace place, double x, double y) => Align(
      alignment: Alignment(x, y),
      child: EffectAnchor(
        place: place,
        child: const SizedBox(width: 40, height: 56),
      ),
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
          catalog: catalog,
          onDraw: () => draws++,
          child: EffectAnchor(
            place: const .boards(),
            child: Builder(
              builder: (context) {
                final boards = [
                  for (final seat in PlayerSeat.values)
                    active.projectedState.boardOf(seat),
                ];
                seen = {
                  for (final board in boards)
                    board.seat: pilesSeen(context, board),
                };
                return Stack(
                  fit: .expand,
                  children: [
                    for (final board in boards) ...[
                      for (final (index, pile) in [
                        TablePlace.deck(board.seat),
                        TablePlace.trash(board.seat),
                        TablePlace.life(board.seat),
                        TablePlace.hand(board.seat),
                      ].indexed)
                        place(pile, index / 2 - 1, board.seat == .p1 ? 1 : -1),
                      for (final (index, card) in [
                        board.leader,
                        ?board.stage,
                        ...board.laidCharacters,
                        ...?board.visibleHand,
                      ].indexed)
                        KeyedSubtree(
                          key: ValueKey(card.instanceId),
                          child: place(
                            .card(card.instanceId),
                            index / 10 - 1,
                            board.seat == .p1 ? 0.5 : -0.5,
                          ),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  (int, int, int, int) counts(PlayerSeat seat) {
    final (:trash, :life, :deck, :hand) = seen[seat]!;
    return (trash.length, life.length, deck, hand);
  }

  (int, int, int, int) countsIn(GameState state, PlayerSeat seat) {
    final board = state.boardOf(seat);
    return (
      board.trash.length,
      board.life.length,
      board.deck.length,
      board.hand.length,
    );
  }

  for (final seat in PlayerSeat.values) {
    for (final viewer in [ViewerRole.p1, ViewerRole.p2]) {
      for (final isStill in [false, true]) {
        testWidgets(
          '${viewer.name} sees the trash of ${seat.name} get its cards '
          'after they were shown${isStill ? ', also without animations' : ''}',
          (tester) async {
            final before = milled(start, seat, 1);
            final after = milled(before, seat, 3);
            Future<void> go(GameState state) =>
                show(tester, state, viewer: viewer, isStill: isStill);
            await go(before);
            await tester.pumpAndSettle();
            await go(after);
            final old = countsIn(before, seat);
            expect(counts(seat), old);
            expect(seen[seat]!.trash.last, before.boardOf(seat).trash.last);
            await tester.pump();
            await tester.pump(const Duration(seconds: 2));
            expect(caption, findsOneWidget);
            // They have left the deck, and lie in the middle.
            expect(counts(seat), (old.$1, old.$2, old.$3 - 3, old.$4));
            expect(seen[seat]!.trash.last, before.boardOf(seat).trash.last);
            await tester.pumpAndSettle();
            expect(caption, findsNothing);
            expect(counts(seat), countsIn(after, seat));
            expect(seen[seat]!.trash, after.boardOf(seat).trash);
          },
        );
      }
    }
  }

  testWidgets('a hand loses cards by chance once they are shown', (
    tester,
  ) async {
    final board = start.p2;
    final full = start.withBoard(
      .p2,
      board.copyWith(
        hand: board.deck.take(5).toList(),
        deck: board.deck.skip(5).toList(),
      ),
    );
    final cards = full.p2.hand.take(2).toList();
    final after = next(
      full,
      .p2,
      full.p2.copyWith(hand: full.p2.hand.skip(2).toList(), trash: cards),
      type: 'cardsWentAtRandom',
      targets: cards,
      revealed: cards,
    );
    await show(tester, full);
    await tester.pumpAndSettle();
    await show(tester, after);
    final old = countsIn(full, .p2);
    expect(counts(.p2), old);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(caption, findsOneWidget);
    expect(counts(.p2), (old.$1, old.$2, old.$3, old.$4 - 2));
    await tester.pumpAndSettle();
    expect(counts(.p2), countsIn(after, .p2));
  });

  testWidgets('the next cards wait until the first ones were shown', (
    tester,
  ) async {
    await show(tester, start);
    await tester.pumpAndSettle();
    final first = milled(start, .p1, 2);
    await show(tester, first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final second = milled(first, .p1, 3);
    await show(tester, second);
    await tester.pump();
    expect(counts(.p1).$1, 0);
    // The first two are there, and the others are shown.
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pump();
    expect(counts(.p1).$1, 2);
    await tester.pumpAndSettle();
    expect(counts(.p1), countsIn(second, .p1));
  });

  testWidgets('a press sends the cards to the trash at once', (tester) async {
    await show(tester, start);
    await tester.pumpAndSettle();
    await show(tester, milled(start, .p1, 3));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(const Offset(640, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump();
    expect(caption, findsNothing);
    expect(counts(.p1).$1, 3);
  });

  testWidgets('another match or side of the table shows what is there', (
    tester,
  ) async {
    final after = milled(start, .p1, 3);
    final other = engine
        .createMatch(
          matchId: 'other',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 2,
        )
        .valueOrNull!
        .copyWith(phase: .main, clearPrompt: true);
    for (final (state, viewer) in [
      (other, ViewerRole.p1),
      (after, ViewerRole.p2),
    ]) {
      await show(tester, start);
      await tester.pumpAndSettle();
      await show(tester, after);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await show(tester, state, viewer: viewer);
      await tester.pump();
      expect(counts(.p1), countsIn(state, .p1));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets(
    'a card that was looked for gets to the hand after it was shown',
    (tester) async {
      final board = start.p2;
      final card = board.deck[2];
      final after = next(
        start,
        .p2,
        board.copyWith(
          deck: [...board.deck]..remove(card),
          hand: [...board.hand, card],
        ),
        type: 'searchResolved',
        revealed: [card],
      );
      await show(tester, start);
      await tester.pumpAndSettle();
      draws = 0;
      await show(tester, after);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(caption, findsOneWidget);
      expect(find.byType(CardBackTile), findsNothing);
      expect(counts(.p2).$4, board.hand.length);
      await tester.pumpAndSettle();
      expect(counts(.p2), countsIn(after, .p2));
      // It is heard once, as it leaves the deck.
      expect(draws, 1);
    },
  );

  testWidgets(
    'a used trigger leaves the Life, and is in the trash at the end',
    (tester) async {
      final deck = start.p2.deck;
      final board = start.p2.copyWith(
        life: deck.take(4).toList(),
        deck: deck.skip(4).toList(),
      );
      final before = start.withBoard(.p2, board);
      final card = board.life.first;
      final after = next(
        before,
        .p2,
        board.copyWith(life: board.life.skip(1).toList(), trash: [card]),
        type: 'lifeTriggerActivated',
        source: card.instanceId,
        revealed: [card],
      );
      await show(tester, before);
      await tester.pumpAndSettle();
      await show(tester, after);
      expect(counts(.p2), countsIn(before, .p2));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(counts(.p2).$1, 0);
      expect(counts(.p2).$2, board.life.length - 1);
      await tester.pumpAndSettle();
      expect(counts(.p2), countsIn(after, .p2));
    },
  );

  for (final viewer in [ViewerRole.p1, ViewerRole.p2]) {
    testWidgets('no pile of a whole match jumps or stays wrong for '
        '${viewer.name}', (tester) async {
      final bot = SoloBot(catalog);
      var state = engine
          .createMatch(
            matchId: 'whole',
            p1Deck: buildStarterDeck(.yellow),
            p2Deck: buildStarterDeck(.black),
            seed: 3,
          )
          .valueOrNull!;
      await show(tester, state, viewer: viewer);
      await tester.pumpAndSettle();
      for (var i = 0; i < 400 && !state.isGameOver; i++) {
        final actor = state.waitsFor!;
        final after = engine
            .applyAction(state, actor, bot.chooseAction(state, actor))
            .valueOrNull!;
        await show(tester, after, viewer: viewer);
        for (final seat in PlayerSeat.values) {
          final was = countsIn(state, seat);
          final now = countsIn(after, seat);
          final shown = counts(seat);
          // What nobody sees moving changes at once.
          expect(shown.$1, was.$1, reason: after.log.last.message);
          for (final (old, current, count) in [
            (was.$2, now.$2, shown.$2),
            (was.$3, now.$3, shown.$3),
            (was.$4, now.$4, shown.$4),
          ]) {
            expect(count, anyOf(old, current), reason: after.log.last.message);
          }
        }
        await tester.pumpAndSettle();
        for (final seat in PlayerSeat.values) {
          expect(
            counts(seat),
            countsIn(after, seat),
            reason: after.log.last.message,
          );
        }
        state = after;
      }
      expect(state.isGameOver, isTrue);
    });
  }
}
