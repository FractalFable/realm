import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/cubit/revealed_cards.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:corsair_table/src/ui/table_effects.dart';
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
      .valueOrNull!
      .copyWith(phase: .main, clearPrompt: true);
  final caption = find.byKey(const ValueKey('corsair_reveal_text'));

  /// The next [count] cards of the deck of [owner] are in the trash, because of
  /// an effect of [by]. If one [isPicked], the first goes to the hand before.
  GameState trashed(
    int count, {
    PlayerSeat owner = .p2,
    PlayerSeat by = .p2,
    String type = 'cardsMoved',
    bool isPicked = false,
  }) {
    final board = start.boardOf(owner);
    final picked = board.deck.take(isPicked ? 1 : 0).toList();
    final cards = board.deck.skip(picked.length).take(count).toList();
    return start
        .withBoard(
          owner,
          board.copyWith(
            deck: board.deck.skip(picked.length + count).toList(),
            hand: [...board.hand, ...picked],
            trash: cards,
          ),
        )
        .copyWith(
          sequence: start.sequence + 1,
          log: [
            ...start.log,
            GameLogEntry(
              sequence: start.sequence + 1,
              turnNumber: 1,
              actor: by,
              type: type,
              message: 'P2 moved cards to the trash.',
              targetInstanceIds: [for (final card in cards) card.instanceId],
              revealedCardIds: [for (final card in cards) card.cardId],
            ),
          ],
        );
  }

  TableActive table(GameState state, [ViewerRole viewer = .p1]) => TableActive(
    mode: .online,
    p1Handle: 'Ana',
    p2Handle: 'Ben',
    projectedState: projectGameState(state, viewer),
  );

  Future<void> show(
    WidgetTester tester,
    TableActive active, {
    Size size = const Size(1280, 800),
    Brightness brightness = .dark,
    int color = 0xFF6B2D5C,
    CardInstance? hand,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    Widget pile(TablePlace place, Alignment where) => Align(
      alignment: where,
      child: EffectAnchor(
        place: place,
        child: const SizedBox(width: 40, height: 56),
      ),
    );
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        home: TableEffects(
          active: active,
          catalog: catalog,
          child: EffectAnchor(
            place: const .boards(),
            child: Stack(
              fit: .expand,
              children: [
                for (final seat in PlayerSeat.values) ...[
                  pile(.deck(seat), seat == .p1 ? .bottomLeft : .topLeft),
                  pile(.trash(seat), seat == .p1 ? .bottomRight : .topRight),
                ],
                if (hand != null) pile(.card(hand.instanceId), .center),
              ],
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('both players see them large, with whose deck lost them', (
    tester,
  ) async {
    final after = trashed(3);
    for (final (viewer, text, brightness, color) in [
      (
        ViewerRole.p1,
        "3 cards go from Ben's deck to the trash",
        Brightness.dark,
        0xFF6B2D5C,
      ),
      (
        ViewerRole.p2,
        '3 cards go from your deck to the trash',
        Brightness.light,
        0xFF1D6F42,
      ),
    ]) {
      Future<void> next(GameState state) => show(
        tester,
        table(state, viewer),
        brightness: brightness,
        color: color,
      );
      await next(start);
      await tester.pumpAndSettle();
      await next(after);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(tester.widget<Text>(caption).data, text);
      expect(
        tester
            .widgetList<BoardCardTile>(find.byType(BoardCardTile))
            .map((tile) => tile.definition.id),
        after.p2.trash.map((card) => card.cardId),
      );
      expect(
        tester.getSize(find.byType(BoardCardTile).first).width,
        greaterThan(200),
      );
      await tester.pumpAndSettle();
      expect(caption, findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  final holding = start.withBoard(
    .p2,
    start.p2.copyWith(
      hand: start.p2.deck.take(5).toList(),
      deck: start.p2.deck.skip(5).toList(),
    ),
  );

  /// The first [count] cards of the hand of Ben are in the trash by chance.
  GameState lost(int count) {
    final cards = holding.p2.hand.take(count).toList();
    return holding
        .withBoard(
          .p2,
          holding.p2.copyWith(
            hand: holding.p2.hand.skip(count).toList(),
            trash: cards,
          ),
        )
        .copyWith(
          sequence: start.sequence + 1,
          log: [
            ...start.log,
            GameLogEntry(
              sequence: start.sequence + 1,
              turnNumber: 1,
              actor: .p2,
              type: 'cardsWentAtRandom',
              message: 'At random, cards went to the trash.',
              targetInstanceIds: [for (final card in cards) card.instanceId],
              revealedCardIds: [for (final card in cards) card.cardId],
            ),
          ],
        );
  }

  testWidgets('those that a hand loses by chance say so to both players', (
    tester,
  ) async {
    final name = catalog.of(holding.p2.hand.first).nameWithId;
    for (final (viewer, count, text) in [
      (ViewerRole.p1, 2, "2 cards go from Ben's hand to the trash at random"),
      (ViewerRole.p2, 2, '2 cards go from your hand to the trash at random'),
      (ViewerRole.p1, 1, "$name goes from Ben's hand to the trash at random"),
    ]) {
      await show(tester, table(holding, viewer));
      await tester.pumpAndSettle();
      await show(tester, table(lost(count), viewer));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(tester.widget<Text>(caption).data, text);
      expect(find.byType(BoardCardTile), findsNWidgets(count));
      await tester.pumpAndSettle();
      expect(caption, findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('those that a hand loses by chance fly once, and leave no deck', () {
    for (final viewer in [ViewerRole.p1, ViewerRole.p2]) {
      final effects = tableEffectsBetween(
        table(holding, viewer).projectedState,
        table(lost(2), viewer).projectedState,
      );
      final shown = effects.whereType<CardsRevealed>().single.cards;
      expect(shown.seat, PlayerSeat.p2);
      expect(shown.reason, RevealReason.trashedAtRandom);
      expect(effects.whereType<CardMoved>(), isEmpty);
    }
  });

  testWidgets('they turn face up one after the other', (tester) async {
    await show(tester, table(start));
    await tester.pumpAndSettle();
    await show(tester, table(trashed(3)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byType(CardBackTile), findsNWidgets(3));
    await tester.pump(const Duration(milliseconds: 430));
    expect(find.byType(BoardCardTile), findsOneWidget);
    expect(find.byType(CardBackTile), findsNWidgets(2));
    await tester.pumpAndSettle();
  });

  testWidgets('a press sends them on, but not one right after the last', (
    tester,
  ) async {
    await show(tester, table(start));
    await tester.pumpAndSettle();
    await show(tester, table(trashed(3)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(const Offset(640, 400));
    await tester.pump(const Duration(milliseconds: 500));
    expect(caption, findsOneWidget);
    await tester.tapAt(const Offset(640, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(caption, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 170));
    await tester.pump();
    expect(caption, findsNothing);
  });

  testWidgets('ten of them fit, also on a phone', (tester) async {
    for (final size in const [
      Size(1280, 800),
      Size(390, 700),
      Size(740, 360),
    ]) {
      await show(tester, table(start), size: size);
      await tester.pumpAndSettle();
      await show(tester, table(trashed(10)), size: size);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(BoardCardTile), findsNWidgets(10));
      for (final tile in find.byType(BoardCardTile).evaluate()) {
        final rect = tester.getRect(find.byWidget(tile.widget));
        expect((Offset.zero & size).contains(rect.topLeft), isTrue);
        expect((Offset.zero & size).contains(rect.bottomRight), isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('they belong to the deck, not to who trashes them, and fly once', () {
    final effects = tableEffectsBetween(
      table(start).projectedState,
      table(trashed(2, owner: .p1)).projectedState,
    );
    final shown = effects.whereType<CardsRevealed>().single.cards;
    expect(shown.seat, PlayerSeat.p1);
    expect(shown.reason, RevealReason.trashed);
    expect(effects.whereType<CardMoved>(), isEmpty);
  });

  group('the rest of a search', () {
    final [pick, ...rest] = start.p2.deck.take(3).toList();
    final before = start.copyWith(
      pendingPrompt: SelectFromRevealedPrompt(
        player: .p2,
        sourceInstanceId: start.p2.leader.instanceId,
        revealedCards: [pick, ...rest],
        eligibleInstanceIds: [pick.instanceId],
      ),
    );
    final after = trashed(2, type: 'cardsWent', isPicked: true);

    test('is shown to both players, also to who made it', () {
      for (final viewer in [ViewerRole.p1, ViewerRole.p2]) {
        final effects = tableEffectsBetween(
          table(before, viewer).projectedState,
          table(after, viewer).projectedState,
        );
        final shown = effects.whereType<CardsRevealed>().single;
        expect(shown.cards.trashedIds, [
          for (final card in rest) card.instanceId,
        ]);
        expect(shown.isRest, viewer == .p2);
        expect(effects.whereType<CardMoved>(), hasLength(1));
      }
    });

    testWidgets('comes once the chosen card is in the hand', (tester) async {
      await show(tester, table(before, .p2), hand: pick);
      await tester.pumpAndSettle();
      await show(tester, table(after, .p2), hand: pick);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      double shown() => tester
          .widgetList<Opacity>(
            find.ancestor(of: caption, matching: find.byType(Opacity)),
          )
          .fold(1, (all, part) => all * part.opacity);
      // It is still on its way.
      expect(shown(), 0);
      await tester.pump(const Duration(seconds: 2));
      expect(shown(), 1);
      expect(
        tester.widget<Text>(caption).data,
        '2 cards go from your deck to the trash',
      );
      expect(
        tester
            .widgetList<BoardCardTile>(find.byType(BoardCardTile))
            .map((tile) => tile.definition.id),
        rest.map((card) => card.cardId),
      );
      await tester.pumpAndSettle();
      expect(caption, findsNothing);
    });
  });
}
