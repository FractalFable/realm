import 'dart:ui' show PictureRecorder;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/custom_frame.dart';
import 'package:corsair_table/src/ui/priority_mark.dart';
import 'package:corsair_table/src/ui/priority_paint.dart';
import 'package:corsair_table/src/ui/table_zones.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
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
    PlayerLooks? looks,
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
        home: LookScope(
          looks: looks ?? PlayerLooks(MemoryAppStorage()),
          child: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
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
    of: find.byType(PriorityMark),
    matching: find.byType(CustomPaint),
  );
  PriorityPainter painter(WidgetTester tester) =>
      tester.widget<CustomPaint>(border).painter! as PriorityPainter;

  /// Where the lines are on the page.
  Rect lines(WidgetTester tester) =>
      painter(tester)
          .boardIn(tester.getSize(border))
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
    testWidgets('the mark goes to whoever has to act on $name', (tester) async {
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

  testWidgets('it goes over, and turns back halfway', (tester) async {
    final show = await open(tester);
    await show(turnOf(.p1));
    await tester.pumpAndSettle();
    expect(painter(tester).shift.value, 1);

    await show(attack(.p1));
    expect(painter(tester).shift.value, 0);
    final way = PriorityPainter.timeOf(.spotlight);
    await tester.pump(way ~/ 4);
    expect(painter(tester).shift.value, closeTo(0.25, 0.01));
    // Nothing else moves on the way.
    expect(painter(tester).beat!.value, 0);

    // The answer came at once. It goes back from where it is.
    await show(turnOf(.p1));
    expectAround(tester, .p1);
    expect(painter(tester).shift.value, closeTo(0.75, 0.01));
    await tester.pump(way ~/ 4);
    await tester.pump(const Duration(milliseconds: 10));
    expect(painter(tester).shift.value, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('the mark turns with the table, also while it slides', (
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
    await tester.pump(PriorityPainter.timeOf(.spotlight) ~/ 2);
    await show(attack(.p1));
    expectAround(tester, .p2);
    await tester.pump(PriorityPainter.timeOf(.spotlight) ~/ 2);
    expectAround(tester, .p2);
    // Both at once, as when two people share one device.
    await show(turnOf(.p1), viewer: .p2);
    expectAround(tester, .p1);
    await tester.pumpAndSettle();
  });

  testWidgets('in the spotlight, nothing moves while a player thinks', (
    tester,
  ) async {
    final show = await open(tester);
    await show(turnOf(.p1));
    await show(attack(.p1));
    await tester.pump(PriorityPainter.timeOf(.spotlight));
    await tester.pump(const Duration(milliseconds: 100));
    expect(painter(tester).shift.value, 1);
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(painter(tester).beat!.value, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
  });

  testWidgets('another mark moves, and rests in between', (tester) async {
    final looks = PlayerLooks(MemoryAppStorage())
      ..look = const PlayerLook(priority: .lights);
    final show = await open(tester, looks: looks);
    await show(turnOf(.p1));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    // Most of the time, no frames are drawn.
    await tester.pump(PriorityMark.rest - const Duration(milliseconds: 200));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final before = painter(tester).beat!.value;
    expect(before, inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(painter(tester).beat!.value, greaterThan(before));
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
      expect(painter(tester).beat, isNull);
      expect(painter(tester).shift.value, 1);
      final colors = painter(tester).colors;
      double hue(Color color) => HSLColor.fromColor(color).hue;
      expect(
        hue(colors.bottom),
        closeTo(hue(tester.element(border).colors.brand), 2),
      );
      expect((hue(colors.bottom) - hue(colors.top)).abs(), greaterThan(90));
    }
  });

  testWidgets('nobody has the mark after the match', (tester) async {
    final show = await open(tester);
    await show(turnOf(.p1));
    await tester.pumpAndSettle();
    double opacity() => tester
        .widget<AnimatedOpacity>(
          find.descendant(
            of: find.byType(PriorityMark),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(opacity(), 1);
    await show(turnOf(.p1).copyWith(winner: .p1, phase: .gameOver));
    await tester.pump(const Duration(seconds: 1));
    expect(opacity(), 0);
    expect(painter(tester).beat, isNull);
    // A rematch starts with the other player, and the border is there at once.
    await show(turnOf(.p2));
    expect(opacity(), 1);
    expectAround(tester, .p2);
    await tester.pumpAndSettle();
  });

  testWidgets('in a replay, the mark leaves out the hands on the table', (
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

  testWidgets('no style colors the piles, only the ground around them', (
    tester,
  ) async {
    /// The colors of what is in [area].
    Future<List<int>> colorsIn(Rect area) async {
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      final bytes = await tester.runAsync(() async {
        final image = await layer.toImage(area);
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      });
      return bytes!;
    }

    final looks = PlayerLooks(MemoryAppStorage());
    final show = await open(tester, looks: looks, isStill: true);
    for (final style in PriorityStyle.values) {
      looks.look = PlayerLook(priority: style);
      final piles = <List<List<int>>>[];
      final grounds = <List<List<int>>>[];
      for (final (state, seat) in [
        (turnOf(.p1), PlayerSeat.p1),
        (attack(.p1), PlayerSeat.p2),
      ]) {
        await show(state);
        await tester.pumpAndSettle();
        expect(
          tester.widget<PriorityMark>(find.byType(PriorityMark)).seat,
          seat,
        );
        final found = find.byType(CardPile);
        expect(found, findsNWidgets(4));
        piles.add([
          for (var i = 0; i < 4; i++)
            // Its corners are round, and the ground shows there.
            await colorsIn(tester.getRect(found.at(i)).deflate(12)),
        ]);
        grounds.add([
          for (final seat in PlayerSeat.values)
            await colorsIn(
              tester.getRect(
                find.byKey(ValueKey('corsair_ground_${seat.name}')),
              ),
            ),
        ]);
      }
      expect(piles[1], piles[0], reason: style.name);
      for (final seat in PlayerSeat.values) {
        expect(
          grounds[1][seat.index],
          isNot(grounds[0][seat.index]),
          reason: '${style.name} on $seat',
        );
      }
    }
  });

  group('on the way', () {
    final looks = PlayerLooks(MemoryAppStorage());
    setUp(() => looks.look = const PlayerLook());

    Future<void> pump(
      WidgetTester tester,
      PlayerSeat seat, {
      bool isStill = false,
    }) => tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: LookScope(
          looks: looks,
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: isStill),
              child: PriorityMark(
                seat: seat,
                bottomSeat: .p1,
                boardHeight: 200,
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> goHalfway(WidgetTester tester) async {
      await pump(tester, .p1);
      await tester.pumpAndSettle();
      await pump(tester, .p2);
      await tester.pump(const Duration(milliseconds: 200));
      expect(painter(tester).shift.value, inExclusiveRange(0.2, 0.5));
    }

    testWidgets('another style arrives at once, and then moves', (
      tester,
    ) async {
      await goHalfway(tester);
      looks.look = const PlayerLook(priority: .page);
      await tester.pump();
      expect(painter(tester).style, PriorityStyle.page);
      expect(painter(tester).shift.value, 1);
      await tester.pump(const Duration(milliseconds: 400));
      expect(painter(tester).beat!.value, greaterThan(0));
      // The next change takes as long as the new style needs.
      await pump(tester, .p1);
      await tester.pump(PriorityPainter.timeOf(.page) ~/ 2);
      expect(painter(tester).shift.value, closeTo(0.5, 0.02));
      await tester.pumpAndSettle();
    });

    testWidgets('another style begins to move, and the spotlight ends it', (
      tester,
    ) async {
      await pump(tester, .p1);
      await tester.pumpAndSettle();
      looks.look = const PlayerLook(priority: .page);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(painter(tester).beat!.value, greaterThan(0));
      looks.look = const PlayerLook();
      await tester.pump();
      expect(painter(tester).beat!.value, 0);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('it goes back from where it is in another style', (
      tester,
    ) async {
      await goHalfway(tester);
      final part = painter(tester).shift.value;
      looks.look = const PlayerLook(priority: .page);
      await pump(tester, .p1);
      expect(painter(tester).style, PriorityStyle.page);
      expect(painter(tester).isBottom, isTrue);
      // The page has turned over after 74% of its time.
      expect(painter(tester).shift.value, closeTo((1 - part) * 0.74, 0.001));
      expect(painter(tester).shift.value, inExclusiveRange(0.3, 0.7));
      await tester.pumpAndSettle();
      expect(painter(tester).shift.value, 1);
    });

    testWidgets('it arrives at once when motion is turned off', (tester) async {
      await goHalfway(tester);
      await pump(tester, .p2, isStill: true);
      expect(painter(tester).shift.value, 1);
      expect(painter(tester).beat, isNull);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('it can be taken away', (tester) async {
      await goHalfway(tester);
      await tester.pumpWidget(const SizedBox());
      // A timer that is still there makes a test fail.
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('fire stops its clock when it is taken away', (tester) async {
      looks.look = const PlayerLook(priority: .fire);
      await pump(tester, .p1);
      expect(customFrameClock.isRunning, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(customFrameClock.isRunning, isFalse);
    });
  });

  group('every style', () {
    const size = Size(400, 200);

    /// How much color there is on the upper and on the lower board.
    Future<(int, int)> paint(PriorityPainter painter) async {
      final recorder = PictureRecorder();
      painter.paint(Canvas(recorder), size);
      final picture = recorder.endRecording();
      final image = await picture.toImage(400, 200);
      final bytes = (await image.toByteData())!.buffer.asUint8List();
      picture.dispose();
      image.dispose();
      int sum(int from, int to) {
        var sum = 0;
        for (var i = from * 400 * 4; i < to * 400 * 4; i += 4) {
          sum += bytes[i] + bytes[i + 1] + bytes[i + 2];
        }
        return sum;
      }

      return (sum(0, 100), sum(100, 200));
    }

    for (final style in PriorityStyle.values) {
      test('${style.name} leaves one board and lights the other one', () async {
        for (final isBottom in const [true, false]) {
          Future<(int, int)> at(double shift, {double beat = 0}) => paint(
            PriorityPainter(
              style: style,
              isBottom: isBottom,
              shift: AlwaysStoppedAnimation(shift),
              beat: AlwaysStoppedAnimation(beat),
              top: 0,
              boardHeight: 100,
              colors: (
                bottom: const Color(0xFFFF7A5C),
                top: const Color(0xFF4AB0FF),
              ),
            ),
          );
          final ((up, down), (up2, down2)) = (await at(0), await at(1));
          final (from, notYet) = isBottom ? (up, down) : (down, up);
          final (left, to) = isBottom ? (up2, down2) : (down2, up2);
          expect(from, greaterThan(notYet * 2));
          expect(to, greaterThan(left * 2));
          for (final shift in const [0.2, 0.5, 0.8]) {
            final (up, down) = await at(shift);
            expect(up + down, greaterThan(0));
          }
          // Between two beats, it stands still where the last one ended.
          expect(await at(1, beat: 1), await at(1));
          // Spotlight stands still, and Fire has a clock instead.
          expect(
            await at(1, beat: 0.5),
            style == .spotlight || style == .fire
                ? await at(1)
                : isNot(await at(1)),
          );
        }
      });

      test('${style.name} turns back from where it is', () {
        expect(PriorityPainter.turnedBack(style, 1), 0);
        expect(PriorityPainter.turnedBack(style, 0), greaterThan(0.6));
      });
    }
  });
}
