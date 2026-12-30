import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/attack_arrow.dart';
import 'package:corsair_table/src/ui/custom_frame.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

const _size = Size(300, 400);
const _from = Rect.fromLTWH(100, 290, 72, 100);

/// On the same height, straight above, and to all sides of it.
const _targets = {
  'straight up': Rect.fromLTWH(100, 10, 72, 100),
  'up to the left': Rect.fromLTWH(10, 10, 72, 100),
  'up to the right': Rect.fromLTWH(220, 10, 72, 100),
  'to the side': Rect.fromLTWH(225, 290, 72, 100),
};

void main() {
  final picture = GlobalKey();

  Future<void> show(
    WidgetTester tester, {
    Rect to = _from,
    bool isMine = true,
    bool isSure = true,
    bool isStill = true,
    ArrowStyle? sample,
    PlayerLooks? looks,
  }) async {
    final arrow = MediaQuery(
      data: MediaQueryData(disableAnimations: isStill),
      child: Center(
        child: RepaintBoundary(
          key: picture,
          child: SizedBox.fromSize(
            size: _size,
            child: AttackArrow(
              from: () => _from,
              to: () => to,
              progress: kAlwaysCompleteAnimation,
              moves: kAlwaysCompleteAnimation,
              isMine: isMine,
              isSure: isSure,
              sample: sample,
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      looks == null ? arrow : LookScope(looks: looks, child: arrow),
    );
  }

  Future<List<int>> pixels(WidgetTester tester) async =>
      (await tester.runAsync(() async {
        final image =
            await (picture.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;

  /// How much of the way is covered by the arrow after the part [start] of it,
  /// from 0 to 1.
  double covered(List<int> pixels, Rect to, {double start = 0}) {
    final line = attackLineBetween(_from, to).line.computeMetrics().single;
    bool isSolid(Offset place) =>
        pixels[(place.dy.round() * _size.width.toInt() + place.dx.round()) * 4 +
            3] >
        250;
    var hits = 0;
    const steps = 100;
    for (var i = 0; i < steps; i++) {
      final place = line
          .getTangentForOffset(line.length * (start + (1 - start) * i / steps))!
          .position;
      if (isSolid(place)) hits++;
    }
    return hits / steps;
  }

  /// How much of the way has the arrow beside it, from 0 to 1. One that looks
  /// like a power goes its own way.
  double followed(List<int> pixels, Rect to, {double start = 0}) {
    final way = to.center - _from.center;
    final side = Offset(-way.dy, way.dx) / way.distance;
    bool isSolid(Offset place) =>
        (Offset.zero & _size).contains(place) &&
        pixels[(place.dy.floor() * _size.width.toInt() + place.dx.floor()) * 4 +
                3] >
            60;
    var hits = 0;
    const steps = 40;
    for (var i = 0; i < steps; i++) {
      final place = _from.center + way * (start + (1 - start) * i / steps);
      if ([for (var out = -120; out <= 120; out++) out]
          .any((out) => isSolid(place + side * out.toDouble()))) {
        hits++;
      }
    }
    return hits / steps;
  }

  final powers = [
    for (final style in ArrowStyle.values)
      if (style.power != null) style,
  ];

  test('each power has one arrow', () {
    expect([for (final style in powers) style.power], Power.values);
    expect({
      for (final style in ArrowStyle.values) style.label,
    }, hasLength(ArrowStyle.values.length));
  });

  for (final style in powers) {
    testWidgets('goes to its target: ${style.name}', (tester) async {
      final looks = PlayerLooks(MemoryAppStorage())
        ..look = PlayerLook(arrow: style, arrowColor: .own);
      addTearDown(looks.dispose);
      for (final MapEntry(key: name, value: to) in _targets.entries) {
        for (final isStill in const [true, false]) {
          await show(tester, to: to, isStill: isStill, looks: looks);
          final image = await pixels(tester);
          final reason = '$name, still: $isStill';
          expect(
            followed(image, to, start: 0.1),
            greaterThan(0.85),
            reason: reason,
          );
          expect(followed(image, to, start: 0.95), 1, reason: reason);
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final style in ArrowStyle.values) {
    if (style.power != null) continue;
    testWidgets('all of the arrow is there: ${style.name}', (tester) async {
      for (final MapEntry(key: name, value: to) in _targets.entries) {
        for (final isSure in const [true, false]) {
          for (final isStill in const [true, false]) {
            await show(
              tester,
              to: to,
              isSure: isSure,
              isStill: isStill,
              sample: isStill ? style : null,
              looks: isStill
                  ? null
                  : (PlayerLooks(MemoryAppStorage())
                      ..look = PlayerLook(arrow: style)),
            );
            final image = await pixels(tester);
            // There are gaps between dashes and chevrons.
            expect(
              covered(image, to),
              greaterThan(style == .map || style == .chevrons ? 0.5 : 0.95),
              reason: '$name, sure: $isSure, still: $isStill',
            );
            // The cross or the tip.
            expect(
              covered(image, to, start: 0.98),
              greaterThan(0.9),
              reason: 'end, $name, sure: $isSure, still: $isStill',
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  // A browser works out a path as a picture as large as the box around it, and a
  // blur as several. With the 11 that an arrow once had, phones could not keep up.
  for (final style in ArrowStyle.values) {
    test('has no long path and no blur: ${style.name}', () {
      final to = _targets['up to the left']!;
      final way = attackLineBetween(_from, to).line.getBounds().longestSide;
      final clock = ValueNotifier<double>(1.3);
      addTearDown(clock.dispose);
      for (final isSure in const [true, false]) {
        final canvas = TestRecordingCanvas();
        AttackArrowPainter(
          from: () => _from,
          to: () => to,
          progress: kAlwaysCompleteAnimation,
          moves: kAlwaysCompleteAnimation,
          clock: clock,
          isSure: isSure,
          style: style,
          color: .red,
          pixelRatio: 3,
        ).paint(canvas, _size);
        // The light, and the line with its edge.
        if (style.power == null) {
          expect(
            canvas.invocations
                .where((call) => call.invocation.memberName == #drawVertices)
                .length,
            style == .chevrons ? 1 : greaterThan(3),
          );
        } else {
          // Many small shapes. Where they are is in 'goes to its target'.
          expect(canvas.invocations.length, greaterThan(10));
        }
        for (final RecordedInvocation(:invocation) in canvas.invocations) {
          for (final argument in invocation.positionalArguments) {
            if (argument is Path) {
              expect(argument.getBounds().longestSide, lessThan(way / 3));
            }
            if (argument is Paint) {
              expect(argument.maskFilter, isNull);
              expect(argument.imageFilter, isNull);
            }
          }
        }
      }
    });
  }

  testWidgets('it is the way on a treasure map until another is chosen', (
    tester,
  ) async {
    final to = _targets['up to the right']!;
    final looks = PlayerLooks(MemoryAppStorage());
    addTearDown(looks.dispose);
    await show(tester, to: to, sample: .map);
    final map = await pixels(tester);
    await show(tester, to: to);
    expect(await pixels(tester), map, reason: 'without looks');
    await show(tester, to: to, looks: looks);
    expect(await pixels(tester), map);
    looks.look = const PlayerLook(arrow: .fire);
    await tester.pump();
    expect(await pixels(tester), isNot(map));
  });

  for (final style in ArrowStyle.values) {
    testWidgets('has the chosen colors: ${style.name}', (tester) async {
      final to = _targets['up to the right']!;
      final looks = PlayerLooks(MemoryAppStorage());
      addTearDown(looks.dispose);
      final seen = <String>{};
      for (final color in [
        ...ArrowColor.forAll,
        if (style.power != null) ArrowColor.own,
      ]) {
        looks.look = PlayerLook(
          arrow: style,
          arrowColor: color,
          aimColor: .green,
        );
        await show(tester, to: to, looks: looks);
        final onTarget = await pixels(tester);
        expect(seen.add('$onTarget'), isTrue, reason: color.name);

        if (color == .own) continue; // Only on a target.
        looks.look = PlayerLook(arrow: style, aimColor: color);
        await show(tester, to: to, looks: looks, isSure: false);
        final aimed = await pixels(tester);
        if (style == .map) {
          // It has a tip in place of the cross.
          expect(aimed, isNot(onTarget));
          expect(seen.add('$aimed'), isTrue, reason: color.name);
        } else {
          expect(aimed, onTarget, reason: color.name);
        }
      }
    });
  }

  testWidgets('a battle has the arrow of the side that attacks', (
    tester,
  ) async {
    final catalog = buildStarterCatalog();
    final start = GameEngine(catalog)
        .createMatch(
          matchId: 'arrow',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 1,
        )
        .valueOrNull!;
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    final looks = PlayerLooks(MemoryAppStorage())
      ..look = const PlayerLook(
        arrow: .brush,
        arrowColor: .blue,
        // Only for the bot.
        theirArrow: .ray,
        theirArrowColor: .pink,
      );
    addTearDown(looks.dispose);
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await cubit.joinOnlineMatch(matchId: 'arrow');
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      ),
    );
    Future<void> attack(PlayerSeat attacker, {required PlayerSeat seenBy}) {
      String leader(PlayerSeat seat) =>
          (seat == .p1 ? start.p1 : start.p2).leader.instanceId;
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(
            start.copyWith(
              activePlayer: attacker,
              phase: .main,
              clearPrompt: true,
              battle: ActiveBattle(
                attackerSeat: attacker,
                attackerInstanceId: leader(attacker),
                defenderSeat: attacker.opponent,
                targetInstanceId: leader(attacker.opponent),
                step: .counter,
              ),
            ),
            seenBy == .p1 ? .p1 : .p2,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      return tester.pump().then((_) => tester.pump());
    }

    (ArrowStyle, ArrowColor) seen() {
      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<AttackArrowPainter>()
          .single;
      return (painter.style, painter.color);
    }

    // It is about who sits at the bottom, not about the seat.
    for (final seenBy in PlayerSeat.values) {
      repo.emit(
        MatchLooksMessage(
          looks: {
            seenBy.opponent: const MatchLook(
              arrow: 'fire',
              arrowColor: 'green',
            ),
          },
        ),
      );
      await attack(seenBy, seenBy: seenBy);
      expect(seen(), (ArrowStyle.brush, ArrowColor.blue), reason: '$seenBy');
      await attack(seenBy.opponent, seenBy: seenBy);
      expect(seen(), (ArrowStyle.fire, ArrowColor.green), reason: '$seenBy');
    }
    repo.emit(const MatchLooksMessage(looks: {}));
    await tester.pump();
    await tester.pump();
    expect(seen(), (ArrowStyle.map, ArrowColor.red));
  });

  testWidgets('a sample stands still', (tester) async {
    final to = _targets['straight up']!;
    await show(tester, to: to, isStill: false);
    expect(customFrameClock.isRunning, isTrue);
    await show(tester, to: to, isStill: false, sample: .map);
    expect(customFrameClock.isRunning, isFalse);
  });

  testWidgets('cards at the same place or gone have no arrow', (tester) async {
    for (final style in ArrowStyle.values) {
      await show(tester, sample: style);
      expect(tester.takeException(), isNull);
      expect((await pixels(tester)).every((value) => value == 0), isTrue);
    }
  });
}
