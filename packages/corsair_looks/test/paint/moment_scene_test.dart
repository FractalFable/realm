import 'dart:ui';

import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart' hide Image;
import 'package:flutter_test/flutter_test.dart';

/// How a moment of a card is painted.
void main() {
  var drawn = 0;
  void card(Canvas canvas, double width) => drawn++;

  MomentScene scene(
    CardMoment moment,
    MomentStyle style, {
    bool isOut = true,
    Power power = .fire,
  }) {
    MomentTarget target(double x) => MomentTarget(
      MomentCard(before: card, at: Offset(x, 80)),
      goesTo: isOut ? (at: const Offset(560, 80), width: 60) : null,
      isKnockedOut: isOut,
      label: isOut ? null : '−3000',
    );
    return MomentScene(
      moment: moment,
      style: style,
      power: power,
      boards: const Rect.fromLTWH(0, 0, 600, 340),
      card: MomentCard(before: card, at: const Offset(200, 240)),
      from: (at: const Offset(300, 420), width: 80),
      to: (at: const Offset(560, 240), width: 60),
      targets: [target(200), target(300)],
      word: 'MAIN!',
      energy: [card, card],
    );
  }

  test('every moment is painted in every style until it is over', () {
    for (final moment in CardMoment.values) {
      for (final style in MomentStyle.values.skip(1)) {
        for (final isOut in [true, if (moment != .knockOut) false]) {
          final shown = scene(moment, style, isOut: isOut);
          final end = shown.duration.inMilliseconds;
          // Nobody has to wait for long.
          expect(end, inInclusiveRange(200, 2400), reason: '$moment $style');
          expect(shown.leads, lessThanOrEqualTo(shown.duration));
          expect(shown.hit, lessThanOrEqualTo(end));
          expect(shown.shakeAt(end + 1), Offset.zero);
          if (style != .slam) expect(shown.shakeAt(250), Offset.zero);
          drawn = 0;
          for (var time = 0; time <= end + 40; time += 20) {
            final recorder = PictureRecorder();
            MomentPainter(
              scene: shown,
              time: time.toDouble(),
              scale: 1.2,
            ).paint(Canvas(recorder), const Size(720, 410));
            recorder.endRecording().dispose();
          }
          expect(drawn, greaterThan(0), reason: '$moment $style $isOut');
        }
      }
    }
  });

  test('until it begins, every card in play lies there as it was', () {
    final at = <Offset>[];
    void note(Canvas canvas, double width) {
      final now = canvas.getTransform();
      // It is not turned.
      expect(now[1], 0);
      at.add(Offset(now[12], now[13]));
    }

    void changed(Canvas canvas, double width) => fail('It is too early.');
    const own = Offset(200, 240);
    const first = Offset(90, 80);
    const second = Offset(300, 80);
    for (final moment in CardMoment.values) {
      for (final style in MomentStyle.values) {
        at.clear();
        MomentPainter(
          scene: MomentScene(
            moment: moment,
            style: style,
            boards: const Rect.fromLTWH(0, 0, 600, 340),
            card: MomentCard(before: note, changed: changed, at: own),
            from: (at: const Offset(300, 420), width: 80),
            to: (at: const Offset(560, 240), width: 60),
            targets: [
              for (final place in [first, second])
                MomentTarget(
                  MomentCard(before: note, changed: changed, at: place),
                ),
            ],
          ),
          time: -1,
          scale: 1,
        ).paint(Canvas(PictureRecorder()), const Size(600, 340));
        final isThere = switch (moment) {
          .effect || .block || .energy => true,
          _ => false,
        };
        expect(at, [if (isThere) own, first, second], reason: '$moment $style');
      }
    }
  });

  test('splats lie below every card, and words above', () {
    // Each thing that is drawn: a splat, a card, or words.
    for (final moment in CardMoment.values) {
      // The panel of an Event is on top on purpose.
      for (final (style, isOut) in [
        (MomentStyle.slam, false),
        (MomentStyle.slam, true),
        (MomentStyle.comic, false),
        if (moment == .knockOut) (MomentStyle.comic, true),
        (MomentStyle.quiet, false),
        (MomentStyle.power, false),
      ]) {
        if (moment == .event && style == .comic) continue;
        // Whoever is knocked out always goes somewhere.
        if (moment == .knockOut && !isOut) continue;
        var (splats, words) = (0, 0);
        final end = scene(moment, style).duration.inMilliseconds;
        for (var time = 0; time <= end; time += 10) {
          final canvas = TestRecordingCanvas();
          final order = <String>[];
          void note(Canvas canvas, double width) =>
              canvas.drawColor(const Color(0xFF00695C), .src);
          const at = (at: Offset(560, 240), width: 60.0);
          MomentPainter(
            scene: MomentScene(
              moment: moment,
              style: style,
              boards: const Rect.fromLTWH(0, 0, 600, 340),
              card: moment == .effect
                  ? null
                  : MomentCard(before: note, at: const Offset(200, 240)),
              gone: note,
              from: at,
              to: at,
              targets: [
                for (final x in [200.0, 300.0])
                  MomentTarget(
                    MomentCard(before: note, at: Offset(x, 80)),
                    goesTo: isOut ? at : null,
                    isKnockedOut: isOut,
                    label: 'Stronger',
                  ),
              ],
              word: 'ON K.O.!',
              energy: [note],
            ),
            time: time.toDouble(),
            scale: 1,
          ).paint(canvas, const Size(600, 340));
          // The path whose line of ink was drawn last.
          Object? outlined;
          for (final RecordedInvocation(:invocation) in canvas.invocations) {
            final values = invocation.positionalArguments;
            switch (invocation.memberName) {
              case #drawColor:
                order.add('card');
              case #drawParagraph:
                order.add('words');
              // The sheet over the boards, below its lines.
              case #drawRect:
                order.add('splat');
              // The light of a power is large, that of what flies is small.
              case #drawCircle
                  when (values[1] as double) > 60 &&
                      (values[2] as Paint).shader != null:
                order.add('splat');
              case #drawPath when (values[1] as Paint).style == .stroke:
                outlined = values[0];
              // Each splat is a shape with a line of ink around it. So is what
              // flies in the style of a power, which may be above a card.
              case #drawPath
                  when style != .power && identical(values[0], outlined):
                order.add('splat');
            }
          }
          final reason = '$moment $style $isOut at $time ms: $order';
          final firstCard = order.indexOf('card');
          if (order.contains('splat') && firstCard >= 0) {
            splats++;
            expect(
              order.lastIndexOf('splat'),
              lessThan(firstCard),
              reason: reason,
            );
          }
          if (order.contains('words') && firstCard >= 0) {
            words++;
            expect(
              order.indexOf('words'),
              greaterThan(order.lastIndexOf('card')),
              reason: reason,
            );
          }
        }
        if (style == .power && moment != .knockOut) {
          expect(splats, isPositive, reason: '$moment');
        }
        if (style == .comic) {
          expect(splats, isPositive, reason: '$moment');
          expect(words, isPositive, reason: '$moment');
        }
      }
    }
  });

  test('a card that is gone is seen while its effect is named', () {
    // Plain is no show at all.
    for (final style in MomentStyle.values.skip(1)) {
      final at = <Offset>[];
      for (final time in [0.0, 200.0, 1500.0]) {
        MomentPainter(
          scene: MomentScene(
            moment: .effect,
            style: style,
            boards: const Rect.fromLTWH(0, 0, 600, 340),
            gone: (canvas, width) {
              final now = canvas.getTransform();
              at.add(Offset(now[12], now[13]));
              // Larger than where it lies.
              expect(width, greaterThan(80), reason: '$style');
            },
            from: (at: const Offset(560, 240), width: 60),
            word: 'ON K.O.!',
          ),
          time: time,
          scale: 1,
        ).paint(Canvas(PictureRecorder()), const Size(600, 340));
      }
      expect(at, [const Offset(560, 240)], reason: '$style');
    }
  });

  test('those knocked out together go one after the other', () {
    // How far each is on its way after [time].
    List<double> places(double time) {
      final at = <double>[];
      void note(Canvas canvas, double width) =>
          at.add(canvas.getTransform()[12]);
      MomentPainter(
        scene: MomentScene(
          moment: .knockOut,
          style: .slam,
          boards: const Rect.fromLTWH(0, 0, 600, 340),
          targets: [
            for (var i = 0; i < 2; i++)
              MomentTarget(
                MomentCard(before: note, at: const Offset(100, 100)),
                goesTo: (at: const Offset(500, 100), width: 60),
                isKnockedOut: true,
              ),
          ],
        ),
        time: time,
        scale: 1,
      ).paint(Canvas(PictureRecorder()), const Size(600, 340));
      return at;
    }

    expect(places(0), [100, 100]);
    final [first, second] = places(200);
    expect(first, greaterThan(second));
    expect(second, greaterThan(100));
    expect(places(700), [500, 500]);
  });

  test('a card that gets Energy is always there', () async {
    void square(Canvas canvas, double width) => canvas.drawRect(
      .fromCenter(center: .zero, width: width, height: width),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    for (final style in MomentStyle.values.skip(1)) {
      for (final time in [0.0, 100.0, 200.0, 300.0]) {
        final recorder = PictureRecorder();
        MomentPainter(
          scene: MomentScene(
            moment: .energy,
            style: style,
            boards: const Rect.fromLTWH(0, 0, 200, 200),
            card: MomentCard(before: square, at: const Offset(100, 100)),
          ),
          time: time,
          scale: 1,
        ).paint(Canvas(recorder), const Size(200, 200));
        final picture = recorder.endRecording();
        final image = picture.toImageSync(200, 200);
        final pixels = (await image.toByteData())!;
        expect(
          pixels.getUint8((100 * 200 + 100) * 4 + 3),
          255,
          reason: '$style at $time ms',
        );
        image.dispose();
        picture.dispose();
      }
    }
  });

  test('every power takes a card away and brings one', () {
    for (final power in Power.values) {
      for (final moment in [CardMoment.play, CardMoment.knockOut]) {
        final shown = scene(moment, .power, power: power);
        for (var time = 0; time <= 1500; time += 50) {
          final recorder = PictureRecorder();
          MomentPainter(
            scene: shown,
            time: time.toDouble(),
            scale: 1,
          ).paint(Canvas(recorder), const Size(600, 340));
          recorder.endRecording().dispose();
        }
      }
    }
  });

  testWidgets('a show that is taken away lets go of all it had', (
    tester,
  ) async {
    var (made, gone) = (0, 0);
    final (onCreate, onDispose) = (Image.onCreate, Image.onDispose);
    Image.onCreate = (_) => made++;
    Image.onDispose = (_) => gone++;
    addTearDown(() {
      Image.onCreate = onCreate;
      Image.onDispose = onDispose;
    });
    for (final isOwnerGone in [true, false]) {
      final shake = TableShake();
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: MomentShow(
            key: UniqueKey(),
            shots: const [
              MomentShot(
                tile: ColoredBox(color: Color(0xFF00695C)),
                at: Rect.fromLTWH(200, 200, 92, 128),
              ),
              // Nothing to see of it.
              MomentShot(tile: SizedBox(), at: Rect.zero),
            ],
            scene: (pictures) => MomentScene(
              moment: .life,
              style: .slam,
              boards: const Rect.fromLTWH(0, 0, 600, 340),
              targets: [
                MomentTarget(
                  MomentCard(
                    before: pictures.first,
                    at: const Offset(246, 264),
                  ),
                ),
              ],
            ),
            scale: 1,
            delay: .zero,
            holds: const {},
            arrivals: const {},
            shake: shake,
            onReady: () {},
            onDone: (_) => fail('It was not over.'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(shake.value, isNot(Offset.zero));
      await tester.pumpWidget(const SizedBox());
      if (isOwnerGone) {
        shake.dispose();
      } else {
        await tester.pump();
        expect(shake.value, Offset.zero);
        shake.dispose();
      }
      expect(tester.takeException(), isNull);
    }
    expect(made, greaterThanOrEqualTo(2));
    expect(gone, made);
  });

  testWidgets('a show takes the pictures, ends, and moves the table back', (
    tester,
  ) async {
    final shake = TableShake();
    addTearDown(shake.dispose);
    var (isReady, isDone, hasShaken) = (false, false, false);
    shake.addListener(() => hasShaken |= shake.value != .zero);
    final show = MomentShow(
      shots: const [
        MomentShot(
          tile: ColoredBox(color: Color(0xFF00695C)),
          at: Rect.fromLTWH(200, 200, 92, 128),
        ),
      ],
      scene: (pictures) => MomentScene(
        moment: .play,
        style: .slam,
        boards: const Rect.fromLTWH(0, 0, 600, 340),
        card: MomentCard(before: pictures.single, at: const Offset(246, 264)),
      ),
      scale: 1,
      delay: const Duration(milliseconds: 200),
      holds: const {},
      arrivals: const {},
      shake: shake,
      onReady: () => isReady = true,
      onDone: (_) => isDone = true,
    );
    await tester.pumpWidget(Directionality(textDirection: .ltr, child: show));
    await tester.pump();
    expect(isReady, isTrue);
    for (var i = 0; i < 12; i++) {
      expect(isDone, isFalse);
      await tester.pump(const Duration(milliseconds: 75));
    }
    await tester.pumpAndSettle();
    expect((isDone, hasShaken, shake.value), (true, true, Offset.zero));
    await tester.pumpWidget(const SizedBox());
  });
}
