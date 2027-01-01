import 'dart:typed_data';

import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  testWidgets('the ring pulses, rests, and stands still on demand', (
    tester,
  ) async {
    Future<void> show({bool isOn = true, bool still = false, Color? color}) =>
        tester.pumpWidget(
          RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF6B2D5C,
            ),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: still),
              child: WaitingRing(
                isOn: isOn,
                color: color,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
    bool moves() => tester.binding.hasScheduledFrame;

    await show();
    await tester.pump(const Duration(milliseconds: 300));
    expect(moves(), isTrue);
    await tester.pumpAndSettle();
    expect(moves(), isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(moves(), isTrue);

    // Another color starts at once, also during a rest.
    await tester.pumpAndSettle();
    await show(color: const Color(0xFF00FF00));
    await tester.pump(const Duration(milliseconds: 100));
    expect(moves(), isTrue);

    for (final (isOn, still) in [(false, false), (true, true)]) {
      await show(isOn: isOn, still: still);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect(moves(), isFalse);
    }
  });

  testWidgets('it shines around its child, the strongest at the edge', (
    tester,
  ) async {
    final picture = GlobalKey();
    const color = Color(0xFF00FF00);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Center(
          child: RepaintBoundary(
            key: picture,
            child: const Padding(
              padding: EdgeInsets.all(50),
              child: WaitingRing(
                color: color,
                corners: .all(.circular(10)),
                reach: 20,
                child: SizedBox(
                  width: 100,
                  height: 140,
                  child: ColoredBox(color: Color(0xFFFFFFFF)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final bytes = (await tester.runAsync(() async {
      final image =
          await (picture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
    int alphaAt(int x, int y) => bytes[(y * 200 + x) * 4 + 3];
    int redAt(int x, int y) => bytes[(y * 200 + x) * 4];
    // To all four sides, less and less, and then nothing.
    for (final at in <int Function(int)>[
      (out) => alphaAt(49 - out, 120),
      (out) => alphaAt(150 + out, 120),
      (out) => alphaAt(100, 49 - out),
      (out) => alphaAt(100, 190 + out),
    ]) {
      expect(at(0), greaterThan(180));
      expect(at(10), inInclusiveRange(80, 160));
      expect(at(18), inInclusiveRange(5, 60));
      expect(at(35), 0);
    }
    // White has the most red, so the light on the child has less.
    expect(redAt(60, 120), lessThan(redAt(65, 120)));
    expect(redAt(65, 120), lessThan(redAt(75, 120)));
    expect(redAt(100, 120), 255);
  });

  for (final (style, reach) in [
    for (final style in GlowStyle.values) ...[(style, 20.0), (style, 0.0)],
  ]) {
    testWidgets('it glows with ${style.name} and a reach of $reach', (
      tester,
    ) async {
      final picture = GlobalKey();
      final looks = PlayerLooks(MemoryAppStorage())
        ..look = PlayerLook(borders: {.waiting: BorderLook(style: style)});
      addTearDown(looks.dispose);
      await tester.pumpWidget(
        LookScope(
          looks: looks,
          child: Center(
            child: RepaintBoundary(
              key: picture,
              child: Padding(
                padding: const EdgeInsets.all(50),
                child: WaitingRing(
                  color: const Color(0xFF00FF00),
                  corners: const .all(.circular(10)),
                  reach: reach,
                  child: const SizedBox(width: 100, height: 140),
                ),
              ),
            ),
          ),
        ),
      );

      /// How strong the light is at each place, and how much is outside.
      Future<(int Function(int x, int y), int)> look() async {
        final bytes = (await tester.runAsync(() async {
          final image =
              await (picture.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage();
          final data = await image.toByteData();
          image.dispose();
          return data!.buffer.asUint8List();
        }))!;
        int alphaAt(int x, int y) => bytes[(y * 200 + x) * 4 + 3];
        // The border fades over a pixel, if there is room for it.
        final near = reach > 0 ? 2 : 0;
        var outside = 0;
        for (var y = 0; y < 240; y++) {
          for (var x = 0; x < 200; x++) {
            if (x < 50 - near ||
                x > 149 + near ||
                y < 50 - near ||
                y > 189 + near) {
              outside += alphaAt(x, y);
            }
          }
        }
        return (alphaAt, outside);
      }

      // A quarter of the beat, and then half of it: from the upper right to the
      // right, and across from there.
      await tester.pump(const Duration(milliseconds: 450));
      final (early, outsideEarly) = await look();
      await tester.pump(const Duration(milliseconds: 450));
      final (late, outsideLate) = await look();
      if (style == .lights) {
        final beside = reach > 0 ? 4 : -4;
        expect(late(149 + beside, 125), greaterThan(early(149 + beside, 125)));
        expect(late(50 - beside, 115), greaterThan(early(50 - beside, 115)));
        expect(early(110, 50 - beside), greaterThan(late(110, 50 - beside)));
      }
      // The middle stays free, but for a pale gleam over a card. What is cut off
      // stays empty.
      // Lines of a ball turn over it, and a cut is as bright as light can be.
      if (style == .room && reach > 0) {
        var covered = 0;
        for (var y = 60; y < 180; y++) {
          for (var x = 60; x < 140; x++) {
            if (late(x, y) > 40) covered++;
          }
        }
        expect(covered / (120 * 80), lessThan(0.15));
      } else {
        final gleam = style == .waves && reach > 0 ? 110 : 0;
        expect(late(100, 120), lessThanOrEqualTo(gleam));
      }
      if (reach > 0) {
        expect(outsideEarly, greaterThan(0));
        expect(outsideLate, greaterThan(0));
      } else {
        expect((outsideEarly, outsideLate), (0, 0));
      }

      // Between the beats, only a thin border is left.
      await tester.pumpAndSettle();
      final (rest, outsideRest) = await look();
      expect(rest(148, 120), greaterThan(80));
      expect(outsideRest, 0);
    });
  }

  for (final still in const [false, true]) {
    testWidgets('a shield is around the child, still: $still', (tester) async {
      final picture = GlobalKey();
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Center(
            child: RepaintBoundary(
              key: picture,
              child: const Padding(
                padding: EdgeInsets.all(50),
                child: WaitingRing(
                  color: Color(0xFF00FF00),
                  corners: .all(.circular(10)),
                  reach: 16,
                  shape: .shield,
                  child: SizedBox(width: 100, height: 140),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      final bytes = (await tester.runAsync(() async {
        final image =
            await (picture.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;

      /// The strongest light around a place.
      int lightAt(int x, int y) => [
        for (var dy = -2; dy <= 2; dy++)
          for (var dx = -2; dx <= 2; dx++)
            bytes[((y + dy) * 200 + x + dx) * 4 + 3],
      ].reduce((a, b) => a > b ? a : b);

      // Its sides, and its tip below the middle of the child.
      expect(lightAt(43, 110), greaterThan(80));
      expect(lightAt(156, 110), greaterThan(80));
      expect(lightAt(100, 202), greaterThan(80));
      // It is narrow at the bottom: there, it lies in front of the child.
      expect(lightAt(100, 140), 0);
      expect(lightAt(74, 184), greaterThan(80));
    });
  }

  testWidgets('rings that start one after the other beat together', (
    tester,
  ) async {
    Future<void> show({required bool both}) => tester.pumpWidget(
      Column(
        children: [
          const WaitingRing(
            color: Color(0xFF00FF00),
            child: SizedBox.square(dimension: 50),
          ),
          WaitingRing(
            isOn: both,
            color: const Color(0xFF00FF00),
            child: const SizedBox.square(dimension: 50),
          ),
        ],
      ),
    );
    await show(both: false);
    await tester.pump(const Duration(milliseconds: 1500));
    await show(both: true);
    // The new one joins the beat, and does not start it again.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 20));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);
    // One that comes during a rest waits for the next beat with it.
    await show(both: false);
    await tester.pumpAndSettle();
    await show(both: true);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);
    // With a time of its own, one would always move while the other rests.
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);
    // The other one goes on alone.
    await show(both: false);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('a ring that was never on goes away quietly', (tester) async {
    await tester.pumpWidget(
      const WaitingRing(isOn: false, child: SizedBox.expand()),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('one that is on already turns into a warning', (tester) async {
    /// The color right at the left edge, in the middle of a beat.
    Future<Color> edgeOf(int? warning) async {
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF00695C,
          ),
          home: Center(
            child: RepaintBoundary(
              key: const ValueKey('ring'),
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: WaitingRing(
                  color: Color(warning == null ? 0xFF00C020 : 0xFFFF1F1F),
                  reach: 18,
                  place: warning == null ? .waiting : .counter,
                  seed: warning ?? 0,
                  child: const SizedBox(width: 100, height: 140),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('ring')),
      );
      final bytes = await tester.runAsync<ByteData?>(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data;
      });
      final at = (100 * boundary.size.width.round() + 31) * 4;
      int part(int index) => bytes!.getUint8(at + index);
      return Color.fromARGB(part(3), part(0), part(1), part(2));
    }

    final before = await edgeOf(null);
    expect(before.g, greaterThan(before.r));
    for (final warning in [1, 2]) {
      final after = await edgeOf(warning);
      expect(after.r, greaterThan(after.g + 0.4));
    }
    final again = await edgeOf(null);
    expect(again.g, greaterThan(again.r));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the lightning of a warning moves with every frame', (
    tester,
  ) async {
    final picture = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: picture,
          child: const Padding(
            padding: EdgeInsets.all(30),
            child: WaitingRing(
              color: Color(0xFFFF1F1F),
              reach: 18,
              place: .counter,
              seed: 1,
              child: SizedBox(width: 100, height: 140),
            ),
          ),
        ),
      ),
    );
    Future<Uint8List> look() async => (await tester.runAsync(() async {
      final image =
          await (picture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;

    // In the middle of a beat, the glow stands still, so only the bolts move.
    await tester.pump(const Duration(milliseconds: 450));
    var before = await look();
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final after = await look();
      expect(after, isNot(orderedEquals(before)), reason: 'frame $frame');
      before = after;
    }
    await tester.pumpWidget(const SizedBox());
  });

  /// What is seen of a ring in the look of [looks] or as the app comes.
  Future<Uint8List> Function() showRing(
    WidgetTester tester, {
    required BorderPlace place,
    required BorderLook look,
    bool still = false,
    int seed = 0,
  }) {
    final picture = GlobalKey();
    final looks = PlayerLooks(MemoryAppStorage())
      ..look = const PlayerLook().withBorder(place, look);
    addTearDown(looks.dispose);
    var isShown = false;
    return () async {
      if (!isShown) {
        isShown = true;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: LookScope(
              looks: looks,
              child: Center(
                child: RepaintBoundary(
                  key: picture,
                  child: Padding(
                    padding: const EdgeInsets.all(40),
                    child: WaitingRing(
                      place: place,
                      color: place == .waiting ? null : const Color(0xFF00C020),
                      reach: 16,
                      seed: seed,
                      child: const SizedBox(width: 100, height: 140),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      return (await tester.runAsync(() async {
        final image =
            await (picture.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;
    };
  }

  for (final style in GlowStyle.values.where((style) => style.power != null)) {
    testWidgets('${style.name} moves with every frame and has no end', (
      tester,
    ) async {
      final look = showRing(
        tester,
        place: .usable,
        look: BorderLook(style: style, isSteady: true),
      );
      await look();
      // Longer than several beats with their rests.
      await tester.pump(const Duration(seconds: 7));
      var before = await look();
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final after = await look();
        expect(after, isNot(orderedEquals(before)), reason: 'frame $frame');
        before = after;
      }
      // The frame that was already asked for is the last one.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('cards beside each other do not do the same at once', (
    tester,
  ) async {
    final seen = <Uint8List>[];
    for (final seed in [1, 2]) {
      final look = showRing(
        tester,
        place: .usable,
        look: const BorderLook(style: .rubber),
        seed: seed,
      );
      await look();
      await tester.pump(const Duration(milliseconds: 700));
      seen.add(await look());
      await tester.pumpWidget(const SizedBox());
    }
    expect(seen.first, isNot(orderedEquals(seen.last)));
  });

  testWidgets('a border that moves all the time follows the wish for less', (
    tester,
  ) async {
    var isMoving = false;
    Future<void> show({required bool still}) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: SteadyClock(
          builder: (_, seconds) {
            isMoving = seconds != null;
            return const SizedBox();
          },
        ),
      ),
    );
    for (final still in [false, true, false, true]) {
      await show(still: still);
      // The new clock is there at once, and not with the next change.
      expect(isMoving, !still);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.binding.hasScheduledFrame, !still);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without motion, a border of a power stands still', (
    tester,
  ) async {
    for (final isSteady in [false, true]) {
      final look = showRing(
        tester,
        place: .usable,
        look: BorderLook(style: .fire, color: .blue, isSteady: isSteady),
        still: true,
      );
      final before = await look();
      expect(tester.binding.hasScheduledFrame, isFalse);
      // In the color that was chosen, and not in that of the place.
      const at = (110 * 180 + 42) * 4;
      expect(before[at + 2], greaterThan(before[at + 1]));
      await tester.pumpWidget(const SizedBox());
    }
  });
}
