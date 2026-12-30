import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/acting_border.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final catalog = buildStarterCatalog();
  final start = GameEngine(catalog)
      .createMatch(
        matchId: 'border',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 1,
      )
      .valueOrNull!;

  CardInstance leaderOf(PlayerSeat seat) =>
      (seat == .p1 ? start.p1 : start.p2).leader;

  GameState turnOf(PlayerSeat seat) =>
      start.copyWith(activePlayer: seat, phase: .main, clearPrompt: true);

  /// The leader of [by] attacks that of the other player.
  GameState attack(PlayerSeat by) => turnOf(by).copyWith(
    battle: ActiveBattle(
      attackerSeat: by,
      attackerInstanceId: leaderOf(by).instanceId,
      defenderSeat: by.opponent,
      targetInstanceId: leaderOf(by.opponent).instanceId,
      step: .counter,
    ),
  );

  Future<Future<void> Function(GameState state, {ViewerRole viewer})> open(
    WidgetTester tester, {
    bool isStill = false,
    Brightness brightness = .dark,
    int color = 0xFF6B2D5C,
    Size size = const Size(1920, 1080),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: isStill);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    await cubit.joinOnlineMatch(matchId: 'border');
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        brightness: brightness,
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    Future<void> show(GameState state, {ViewerRole viewer = .p1}) async {
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(state, viewer),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    return show;
  }

  final border = find.descendant(
    of: find.byType(ActingBorder),
    matching: find.byType(CustomPaint),
  );
  ActingBorderPainter painter(WidgetTester tester) =>
      tester.widget<CustomPaint>(border).painter! as ActingBorderPainter;

  /// Where the lines are on the page.
  Rect lines(WidgetTester tester) =>
      painter(tester)
          .boxIn(tester.getSize(border))
          .shift(tester.getTopLeft(border));

  Rect leader(WidgetTester tester, PlayerSeat seat) => tester.getRect(
    find.byKey(ValueKey('corsair_card_${leaderOf(seat).instanceId}')),
  );

  /// Expects the lines around the board of [seat], and not of the other one.
  void expectAround(WidgetTester tester, PlayerSeat seat) {
    final box = lines(tester);
    for (final one in PlayerSeat.values) {
      final center = leader(tester, one).center;
      expect(box.contains(center), one == seat, reason: '$one in $box');
    }
  }

  for (final (name, size) in const [
    ('a desktop', Size(1920, 1080)),
    ('a phone', Size(390, 844)),
  ]) {
    testWidgets('the border goes to whoever has to act on $name', (
      tester,
    ) async {
      final show = await open(tester, size: size);
      for (final (state, seat) in [
        (turnOf(.p1), PlayerSeat.p1),
        (attack(.p1), PlayerSeat.p2),
        (turnOf(.p1), PlayerSeat.p1),
        (turnOf(.p2), PlayerSeat.p2),
        (attack(.p2), PlayerSeat.p1),
        // A question comes before the battle, also one that only the other
        // player sees.
        (
          attack(.p2)
              .copyWith(pendingPrompt: const MulliganPrompt(player: .p2)),
          PlayerSeat.p2,
        ),
        (
          turnOf(.p2)
              .copyWith(pendingPrompt: const MulliganPrompt(player: .p1)),
          PlayerSeat.p1,
        ),
      ]) {
        await show(state);
        await tester.pumpAndSettle();
        expectAround(tester, seat);
      }
      // The other player sees the same from the other side.
      await show(attack(.p1), viewer: .p2);
      await tester.pumpAndSettle();
      expectAround(tester, .p2);
    });
  }

  testWidgets('the border slides, and turns back halfway', (tester) async {
    final show = await open(tester);
    await show(turnOf(.p1));
    await tester.pumpAndSettle();
    final mine = lines(tester).top;

    await show(attack(.p1));
    expect(lines(tester).top, mine);
    await tester.pump(ActingBorder.slide ~/ 2);
    final halfway = lines(tester).top;
    expect(halfway, lessThan(mine - 50));

    // The answer came at once. It goes on from where it is, without a jump.
    await show(turnOf(.p1));
    expect(lines(tester).top, closeTo(halfway, 1));
    await tester.pump(ActingBorder.slide);
    await tester.pump(const Duration(milliseconds: 1));
    expect(lines(tester).top, mine);
    await tester.pumpAndSettle();
  });

  testWidgets('the border turns with the table, also while it slides', (
    tester,
  ) async {
    final show = await open(tester);
    await show(turnOf(.p1));
    await tester.pumpAndSettle();
    // The same player acts, now on the other side.
    await show(turnOf(.p1), viewer: .p2);
    expectAround(tester, .p1);
    await tester.pumpAndSettle();
    expectAround(tester, .p1);

    await show(attack(.p1), viewer: .p2);
    await tester.pump(ActingBorder.slide ~/ 2);
    await show(attack(.p1));
    expectAround(tester, .p2);
    await tester.pump(ActingBorder.slide ~/ 2);
    expectAround(tester, .p2);
    // Both at once, as when two people share one device.
    await show(turnOf(.p1), viewer: .p2);
    expectAround(tester, .p1);
    await tester.pumpAndSettle();
  });

  testWidgets('a light runs along the border, and rests in between', (
    tester,
  ) async {
    final show = await open(tester);
    await show(turnOf(.p1));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    // Most of the time, no frames are drawn.
    await tester.pump(ActingBorder.rest - const Duration(milliseconds: 200));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final before = painter(tester).pulse!.value;
    expect(before, inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(painter(tester).pulse!.value, greaterThan(before));
    await tester.pumpAndSettle();
  });

  testWidgets('without motion, the border jumps and stands still', (
    tester,
  ) async {
    for (final (brightness, color) in const [
      (Brightness.light, 0xFF6B2D5C),
      (Brightness.dark, 0xFF1F6F50),
    ]) {
      final show = await open(
        tester,
        isStill: true,
        brightness: brightness,
        color: color,
      );
      await show(turnOf(.p1));
      await tester.pumpAndSettle();
      await show(attack(.p1));
      expectAround(tester, .p2);
      expect(painter(tester).pulse, isNull);
      expect(painter(tester).color, tester.element(border).colors.brand);
    }
  });

  testWidgets('nobody has the border after the match', (tester) async {
    final show = await open(tester);
    await show(turnOf(.p1));
    await tester.pumpAndSettle();
    double opacity() => tester
        .widget<AnimatedOpacity>(
          find.descendant(
            of: find.byType(ActingBorder),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(opacity(), 1);
    await show(turnOf(.p1).copyWith(winner: .p1, phase: .gameOver));
    await tester.pump(const Duration(seconds: 1));
    expect(opacity(), 0);
    expect(painter(tester).pulse, isNull);
    // A rematch starts with the other player, and the border is there at once.
    await show(turnOf(.p2));
    expect(opacity(), 1);
    expectAround(tester, .p2);
    await tester.pumpAndSettle();
  });

  testWidgets('in a replay, the border leaves out the hands on the table', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await tester.runAsync(
      () => cubit.watchBots(
        p1: BotPlayer(deck: buildStarterDeck(.red)),
        p2: BotPlayer(deck: buildStarterDeck(.blue)),
        p1Handle: 'Red',
        p2Handle: 'Blue',
        seed: 7,
      ),
    );
    cubit.pauseReplay();
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final active = cubit.state as TableActive;
    final box = lines(tester);
    final hand = tester.getRect(
      find.byKey(ValueKey('corsair_open_hand_${active.topSeat.name}')),
    );
    final isTop = active.actingSeat == active.topSeat;
    expect(box.top, closeTo(hand.bottom + (isTop ? 0 : box.height), 0.5));
    final lower = tester.getRect(
      find.byKey(ValueKey('corsair_open_hand_${active.bottomSeat.name}')),
    );
    expect(box.bottom, closeTo(lower.top - (isTop ? box.height : 0), 0.5));
  });
}
