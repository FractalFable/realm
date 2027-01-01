import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/cubit/revealed_cards.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:corsair_table/src/ui/table_effects.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final catalog = buildStarterCatalog();
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'm',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 1,
      )
      .valueOrNull!;
  final caption = find.byKey(const ValueKey('corsair_reveal_text'));

  /// The table as P1 sees it, after [reveals], one step for each.
  TableActive table(
    List<(PlayerSeat, List<String>, String)> reveals, {
    PlayerSeat turnOf = .p2,
    bool reconnecting = false,
  }) => TableActive(
    mode: .online,
    p1Handle: 'Ana',
    p2Handle: 'Ben',
    reconnecting: reconnecting,
    projectedState: projectGameState(
      start.copyWith(
        phase: .main,
        clearPrompt: true,
        activePlayer: turnOf,
        p1: start.p1.copyWith(hand: start.p1.deck.take(1).toList()),
        sequence: start.sequence + reveals.length,
        log: [
          ...start.log,
          for (final (seat, cards, type) in reveals)
            GameLogEntry(
              sequence: start.sequence + 1,
              turnNumber: 1,
              actor: seat,
              type: type,
              message: 'P2 revealed something.',
              revealedCardIds: cards,
            ),
        ],
      ),
      .p1,
    ),
  );

  /// How long one card can be read.
  const oneTime = Duration(milliseconds: 2600);

  Future<void> show(
    WidgetTester tester,
    TableActive active, {
    bool still = false,
    Size size = const Size(1280, 800),
    Brightness brightness = .dark,
    int color = 0xFF6B2D5C,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher
      ..platformBrightnessTestValue = brightness
      ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
        disableAnimations: still,
      );
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        home: TableEffects(
          active: active,
          catalog: catalog,
          child: const EffectAnchor(place: .boards(), child: SizedBox.expand()),
        ),
      ),
    );
  }

  const search = 'searchResolved';
  const reveal = 'cardsRevealed';

  testWidgets('a card that the opponent has searched is large in the middle', (
    tester,
  ) async {
    for (final (brightness, color) in [
      (Brightness.dark, 0xFF6B2D5C),
      (Brightness.light, 0xFF1D6F42),
    ]) {
      Future<void> next(TableActive active) =>
          show(tester, active, brightness: brightness, color: color);
      await next(table([]));
      await tester.pumpAndSettle();
      await next(
        table([
          (.p2, const ['EX01-003'], search),
        ]),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      final card = tester.widget<BoardCardTile>(find.byType(BoardCardTile));
      expect(card.definition.id, 'EX01-003');
      expect(tester.getSize(find.byType(BoardCardTile)).width, 300);
      // With its number, because names are not unique.
      expect(
        tester.widget<Text>(caption).data,
        'Ben reveals Ember Quartermaster (EX01-003)',
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(BoardCardTile), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('several cards fit, also on a phone', (tester) async {
    const ids = [
      'EX01-002', 'EX01-003', 'EX01-004', 'EX01-005', 'EX01-006', //
      'EX01-007', 'EX01-008',
    ];
    for (final size in const [
      Size(1280, 800),
      Size(390, 700),
      Size(740, 360),
    ]) {
      await show(tester, table([]), size: size);
      await tester.pumpAndSettle();
      await show(tester, table([(.p2, ids, reveal)]), size: size);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(BoardCardTile), findsNWidgets(ids.length));
      expect(tester.widget<Text>(caption).data, 'Ben reveals 7 cards');
      for (final tile in find.byType(BoardCardTile).evaluate()) {
        final rect = tester.getRect(find.byWidget(tile.widget));
        expect((Offset.zero & size).contains(rect.topLeft), isTrue);
        expect((Offset.zero & size).contains(rect.bottomRight), isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the number of a card is not cut off on a phone', (tester) async {
    const size = Size(320, 500);
    await show(tester, table([]), size: size);
    await tester.pumpAndSettle();
    await show(
      tester,
      table([
        (.p2, const ['EX01-003'], search),
      ]),
      size: size,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    final text = tester.getRect(caption);
    expect(text.left, greaterThanOrEqualTo(0));
    expect(text.right, lessThanOrEqualTo(size.width));
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(of: caption, matching: find.byType(RichText)),
          )
          .didExceedMaxLines,
      isFalse,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('the next one waits until the one before has been read', (
    tester,
  ) async {
    await show(tester, table([]));
    await tester.pumpAndSettle();
    const first = (PlayerSeat.p2, ['EX01-003'], search);
    const second = (PlayerSeat.p2, ['EX01-004'], search);
    await show(tester, table([first]));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await show(tester, table([first, second]));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Text>(caption).data, contains('EX01-003'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Text>(caption).data, contains('EX01-004'));
    await tester.pumpAndSettle();
    expect(caption, findsNothing);
  });

  testWidgets('several in one step take as long as the bot waits', (
    tester,
  ) async {
    final before = table([]);
    final after = table([
      (.p2, const ['EX01-003'], reveal),
      (.p2, const ['EX01-004'], reveal),
    ], turnOf: .p1);
    // The turn is announced before them, once.
    const turn = Duration(milliseconds: 1600);
    const half = Duration(milliseconds: 1300);
    expect(
      timeToRead(before.projectedState, after.projectedState),
      turn + oneTime * 2,
    );
    await show(tester, before);
    await tester.pumpAndSettle();
    await show(tester, after);
    await tester.pump();
    await tester.pump(turn + half);
    expect(tester.widget<Text>(caption).data, contains('EX01-003'));
    // An animation is over in the first frame after its time.
    const frame = Duration(milliseconds: 20);
    await tester.pump(oneTime - half + frame);
    await tester.pump();
    await tester.pump(half);
    expect(tester.widget<Text>(caption).data, contains('EX01-004'));
    await tester.pump(oneTime - half + frame);
    await tester.pump();
    expect(caption, findsNothing);
  });

  testWidgets('what was missed without a connection covers nothing', (
    tester,
  ) async {
    await show(tester, table([], reconnecting: true));
    await tester.pumpAndSettle();
    await show(
      tester,
      table([
        (.p2, const ['EX01-003'], search),
      ]),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(caption, findsNothing);
  });

  testWidgets('it is also there without animations, and just as long', (
    tester,
  ) async {
    await show(tester, table([]), still: true);
    await tester.pumpAndSettle();
    await show(
      tester,
      table([
        (.p2, const ['EX01-003'], search),
      ]),
      still: true,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final place = tester.getRect(find.byType(BoardCardTile));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getRect(find.byType(BoardCardTile)), place);
    await tester.pumpAndSettle();
    expect(find.byType(BoardCardTile), findsNothing);
  });

  test('cards that the viewer sees anyway are not shown again', () {
    final before = table([]).projectedState;
    final inHand = before.p1.visibleHand!.first.cardId;
    List<RevealedCards> found(
      PlayerSeat seat,
      String id, [
      String type = search,
    ]) => cardsRevealedBetween(
      before,
      table([
        (seat, [id], type),
      ]).projectedState,
    );
    expect(found(.p1, inHand), isEmpty);
    // From the top of the deck, it is a second copy.
    expect(found(.p1, inHand, reveal), hasLength(1));
    // The opponent can have the same card.
    expect(found(.p2, inHand), hasLength(1));
    expect(found(.p1, 'EX02-001'), hasLength(1));
  });

  testWidgets('the bot waits until a card that it reveals has been read', (
    tester,
  ) async {
    const interval = Duration(milliseconds: 900);
    var waits = 0;
    for (var seed = 1; seed <= 12 && waits == 0; seed++) {
      final cubit = TableCubit(
        catalog: catalog,
        opponentStepInterval: interval,
      );
      await cubit.startSoloBot(
        playerDeck: buildStarterDeck(.blue),
        botDeck: buildStarterDeck(.red),
        seed: seed,
      );
      TableActive now() => cubit.state as TableActive;
      for (var turn = 0; turn < 30 && waits == 0; turn++) {
        while (now().opponentActing) {
          final before = now().projectedState;
          await tester.pump(interval);
          final after = now();
          if (!after.opponentActing ||
              cardsRevealedBetween(before, after.projectedState).isEmpty) {
            continue;
          }
          waits++;
          // Two more intervals, and then it goes on.
          await tester.pump(interval * 2);
          expect(now(), same(after));
          await tester.pump(interval);
          expect(now(), isNot(same(after)));
        }
        if (now().projectedState.isGameOver) break;
        final record = cubit.localReplayRecord!;
        final state = replayToStep(
          catalog,
          record,
          record.actions.length,
        ).valueOrNull!;
        await cubit.submitAction(
          SoloBot(catalog).chooseAction(state, state.waitsFor!),
        );
      }
      await cubit.close();
    }
    expect(waits, 1);
  });
}
