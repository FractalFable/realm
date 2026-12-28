import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/attack_arrow.dart';
import 'package:corsair_table/src/ui/custom_frame.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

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

  /// How much of the way is covered by the arrow, from 0 to 1. A point counts
  /// if something solid is right beside it.
  double covered(List<int> pixels, Rect to) {
    final line = attackLineBetween(_from, to).line.computeMetrics().single;
    bool isSolid(Offset place) =>
        pixels[(place.dy.round() * _size.width.toInt() + place.dx.round()) * 4 +
            3] >
        250;
    var hits = 0;
    const steps = 100;
    for (var i = 0; i < steps; i++) {
      final place = line
          .getTangentForOffset(line.length * (i + 0.5) / steps)!
          .position;
      if (isSolid(place)) hits++;
    }
    return hits / steps;
  }

  for (final style in ArrowStyle.values) {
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
            final part = covered(await pixels(tester), to);
            printOnFailure('$name, sure: $isSure, still: $isStill: $part');
            // There are gaps between dashes and chevrons.
            expect(
              part,
              greaterThan(style == .map || style == .chevrons ? 0.5 : 0.95),
              reason: '$name, sure: $isSure, still: $isStill',
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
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
