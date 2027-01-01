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
  final definition = catalog.manifest.cards.firstWhere(
    (card) => card.hasLifeTrigger && card.triggerText.isNotEmpty,
  );
  final lifeCard = CardInstance(instanceId: 'life', cardId: definition.id);
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'm',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 1,
      )
      .valueOrNull!;
  final caption = find.byKey(const ValueKey('corsair_trigger_text'));
  const time = Duration(milliseconds: 3200);

  TableActive table(
    GameState state, {
    TableMode mode = .online,
    bool reconnecting = false,
  }) => TableActive(
    mode: mode,
    p1Handle: 'Ana',
    p2Handle: 'Ben',
    replayStep: mode == .replay ? state.sequence : null,
    reconnecting: reconnecting,
    projectedState: projectGameState(state, .p1),
  );

  /// [seat] is asked about the trigger of a Life card.
  GameState asked(PlayerSeat seat) => start.copyWith(
    phase: .main,
    activePlayer: seat.opponent,
    pendingPrompt: LifeTriggerPrompt(player: seat, lifeCard: lifeCard),
  );

  /// [seat] has used it, and the card is where the engine put it.
  GameState used(PlayerSeat seat) => GameEngine(catalog)
      .applyAction(
        asked(seat),
        seat,
        const ResolveLifeTriggerAction(activateTrigger: true),
      )
      .valueOrNull!;

  List<RevealedCards> revealed(PlayerSeat seat, {bool isWatched = false}) =>
      cardsRevealedBetween(
        table(asked(seat)).projectedState,
        table(used(seat)).projectedState,
        isWatched: isWatched,
      );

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
                  pile(.life(seat), seat == .p1 ? .bottomLeft : .topLeft),
                  pile(.trash(seat), seat == .p1 ? .bottomRight : .topRight),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  test('only a trigger that the viewer has not decided on is shown', () {
    final cards = revealed(.p2).single;
    expect(cards.reason, RevealReason.trigger);
    expect(cards.cardIds, [definition.id]);
    expect(cards.lifeCardId, 'life');
    expect(revealed(.p1), isEmpty);
    // Nobody who watches has been asked, so they see both.
    expect(revealed(.p1, isWatched: true), hasLength(1));
    expect(revealed(.p2, isWatched: true), hasLength(1));
  });

  test('one that asks about a copy of its own card is shown too', () {
    // As in a replay from the side of the one who chooses.
    final asks = used(.p1).copyWith(
      pendingPrompt: SelectFromRevealedPrompt(
        player: .p1,
        sourceInstanceId: 'life',
        revealedCards: [
          CardInstance(instanceId: 'copy', cardId: definition.id),
        ],
        eligibleInstanceIds: const ['copy'],
      ),
    );
    expect(
      cardsRevealedBetween(
        table(asked(.p1)).projectedState,
        table(asks).projectedState,
        isWatched: true,
      ),
      hasLength(1),
    );
  });

  test('a Life card that goes to the hand stays secret', () {
    final kept = GameEngine(catalog)
        .applyAction(
          asked(.p2),
          .p2,
          const ResolveLifeTriggerAction(activateTrigger: false),
        )
        .valueOrNull!;
    expect(
      cardsRevealedBetween(
        table(asked(.p2)).projectedState,
        table(kept).projectedState,
        isWatched: true,
      ),
      isEmpty,
    );
  });

  test('the card goes to the trash once, and the bot waits for it', () {
    List<TableEffect> between(PlayerSeat seat) => tableEffectsBetween(
      table(asked(seat)).projectedState,
      table(used(seat)).projectedState,
    );
    bool goesToTrash(TableEffect effect) =>
        effect is CardMoved && effect.card?.instanceId == 'life';
    expect(between(.p2).where(goesToTrash), isEmpty);
    expect(between(.p2).whereType<CardsRevealed>(), hasLength(1));
    // The own card still flies there.
    expect(between(.p1).where(goesToTrash), hasLength(1));
    expect(
      timeToRead(
        table(asked(.p2)).projectedState,
        table(used(.p2)).projectedState,
      ),
      time,
    );
  });

  testWidgets('it says who uses which card, and fits on every screen', (
    tester,
  ) async {
    for (final (size, brightness, color) in const [
      (Size(1920, 720), Brightness.dark, 0xFF6B2D5C),
      (Size(1280, 800), Brightness.light, 0xFF1D6F42),
      (Size(390, 560), Brightness.dark, 0xFF6B2D5C),
      (Size(280, 400), Brightness.light, 0xFF1D6F42),
      (Size(740, 300), Brightness.dark, 0xFF6B2D5C),
    ]) {
      Future<void> next(GameState state) => show(
        tester,
        table(state),
        size: size,
        brightness: brightness,
        color: color,
      );
      await next(asked(.p2));
      await tester.pumpAndSettle();
      await next(used(.p2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1500));
      expect(
        tester.widget<Text>(caption).data,
        'Ben uses ${definition.nameWithId}',
      );
      for (final part in [caption, find.byType(BoardCardTile)]) {
        final rect = tester.getRect(part);
        expect((Offset.zero & size).contains(rect.topLeft), isTrue);
        expect((Offset.zero & size).contains(rect.bottomRight), isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(find.byType(BoardCardTile), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('it comes from Life and goes to the trash', (tester) async {
    await show(tester, table(asked(.p2)));
    await tester.pumpAndSettle();
    await show(tester, table(used(.p2)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // It is still face down there.
    final back = find.byType(CardBackTile);
    expect(tester.getCenter(back).dx, lessThan(200));
    await tester.pump(const Duration(milliseconds: 3160));
    expect(tester.getCenter(find.byType(BoardCardTile)).dx, greaterThan(1000));
    await tester.pumpAndSettle();
    expect(caption, findsNothing);
  });

  testWidgets('in a replay, those of both players are shown', (tester) async {
    GameState step(GameState state, int sequence) =>
        state.copyWith(sequence: sequence);
    await show(tester, table(step(asked(.p1), 4), mode: .replay));
    await tester.pumpAndSettle();
    await show(tester, table(step(used(.p1), 5), mode: .replay));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Text>(caption).data, startsWith('Ana uses '));
    await tester.pumpAndSettle();
  });

  testWidgets('what was missed without a connection covers nothing', (
    tester,
  ) async {
    await show(tester, table(asked(.p2), reconnecting: true));
    await tester.pumpAndSettle();
    await show(tester, table(used(.p2)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(caption, findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('without animations it stands still for just as long', (
    tester,
  ) async {
    await show(tester, table(asked(.p2)), still: true);
    await tester.pumpAndSettle();
    await show(tester, table(used(.p2)), still: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final place = tester.getRect(find.byType(BoardCardTile));
    await tester.pump(const Duration(milliseconds: 3000));
    expect(tester.getRect(find.byType(BoardCardTile)), place);
    await tester.pumpAndSettle();
    expect(caption, findsNothing);
  });

  group('while one is shown', () {
    final first = used(.p2);
    final other = catalog.manifest.cards.lastWhere(
      (card) => card.hasLifeTrigger && card.id != definition.id,
    );
    final second = first.copyWith(
      sequence: first.sequence + 1,
      log: [
        ...first.log,
        GameLogEntry(
          sequence: first.sequence + 1,
          turnNumber: 1,
          actor: .p2,
          type: 'lifeTriggerActivated',
          message: 'P2 used another.',
          revealedCardIds: [other.id],
        ),
      ],
    );

    Future<void> showFirst(WidgetTester tester) async {
      await show(tester, table(asked(.p2)));
      await tester.pumpAndSettle();
      await show(tester, table(first));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.widget<Text>(caption).data,
        contains(definition.nameWithId),
      );
    }

    testWidgets('the next one waits', (tester) async {
      await showFirst(tester);
      await show(tester, table(second));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.widget<Text>(caption).data,
        contains(definition.nameWithId),
      );
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<Text>(caption).data, contains(other.nameWithId));
      await tester.pumpAndSettle();
      expect(caption, findsNothing);
    });

    testWidgets('another step of the match does not end it', (tester) async {
      await showFirst(tester);
      await show(tester, table(first.copyWith(sequence: first.sequence + 1)));
      await tester.pump();
      expect(caption, findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('a new match or a turned table ends all', (tester) async {
      final next = GameEngine(catalog)
          .createMatch(
            matchId: 'next',
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.blue),
            seed: 2,
          )
          .valueOrNull!;
      final turned = TableActive(
        mode: .online,
        p1Handle: 'Ana',
        p2Handle: 'Ben',
        projectedState: projectGameState(second, .p2),
      );
      for (final active in [table(next), turned]) {
        await showFirst(tester);
        await show(tester, table(second));
        await tester.pump();
        await show(tester, active);
        await tester.pump();
        expect(caption, findsNothing);
        await tester.pumpAndSettle();
        expect(caption, findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('one that is used from the hand has the same look', (
    tester,
  ) async {
    await show(tester, table(start.copyWith(clearPrompt: true)));
    await tester.pumpAndSettle();
    await show(
      tester,
      table(
        start.copyWith(
          clearPrompt: true,
          sequence: start.sequence + 1,
          log: [
            ...start.log,
            GameLogEntry(
              sequence: start.sequence + 1,
              turnNumber: 1,
              actor: .p2,
              type: 'lifeTriggerActivated',
              message: 'P2 showed a card.',
              revealedCardIds: [definition.id],
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(caption, findsOneWidget);
    await tester.pumpAndSettle();
  });
}
