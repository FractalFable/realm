import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

final _light = find.byKey(const ValueKey('corsair_custom_light'));
final _frame = find.byKey(const ValueKey('corsair_custom_border'));
const _art = ValueKey('art');

CustomLightPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(_light).painter! as CustomLightPainter;

/// Notes where sparks are painted.
class _Sparks extends Fake implements Canvas {
  final places = <Rect>[];

  @override
  void drawCircle(Offset c, double radius, Paint paint) =>
      places.add(Rect.fromCircle(center: c, radius: radius));

  @override
  void drawPath(Path path, Paint paint) => places.add(path.getBounds());
}

void main() {
  final scout = CardDefinition(
    id: 'TEST-001',
    name: 'Example Scout',
    type: .character,
    colors: const {.blue},
    cost: 4,
    power: 5000,
  );
  final own = CardDefinition(
    id: 'VOY-001',
    name: 'Example Giant',
    type: .character,
    colors: const {.red},
    cost: 7,
    power: 11000,
  ).asCustom(pictured: scout);

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Brightness brightness = .dark,
    int seed = 0xFF6B2D5C,
    bool isStill = false,
    bool isTicking = true,
  }) => tester.pumpWidget(
    RealmApp(
      title: 'Example Realm',
      branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
      brightness: brightness,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: isStill),
          child: TickerMode(
            enabled: isTicking,
            child: RealmPage(child: Center(child: child)),
          ),
        ),
      ),
    ),
  );

  BoardCardTile tile(
    CardDefinition card, {
    double width = 114,
    CardCue? cue,
    bool faded = false,
    bool dimmed = false,
    bool rested = false,
    bool cannotAttack = false,
  }) => BoardCardTile(
    definition: card,
    words: const GameWords(),
    width: width,
    cue: cue,
    highlighted: cue != null,
    faded: faded,
    dimmed: dimmed,
    cannotAttack: cannotAttack,
    instance: rested
        ? CardInstance(instanceId: 'rested', cardId: card.id, rested: true)
        : null,
    artBuilder: (_, _, _) =>
        const ColoredBox(key: _art, color: Color(0xFFFFFFFF)),
  );

  testWidgets('the light moves only while a card with a frame is shown', (
    tester,
  ) async {
    await pump(tester, tile(scout));
    expect(_light, findsNothing);
    expect(customFrameClock.isRunning, isFalse);

    await pump(tester, tile(own));
    expect(customFrameClock.isRunning, isTrue);
    final before = customFrameClock.value;
    await tester.pump(const Duration(seconds: 1));
    expect(customFrameClock.value, greaterThan(before));

    // A card that steps back keeps its frame.
    for (final isDimmed in [false, true]) {
      await pump(tester, tile(own, faded: !isDimmed, dimmed: isDimmed));
      expect(_light, findsNothing);
      expect(tester.widget<CustomFrameBase>(_frame).isDimmed, isDimmed);
    }
    expect(customFrameClock.isRunning, isFalse);

    // Two share one clock, which runs until both are gone.
    await pump(tester, Row(children: [tile(own), tile(own)]));
    await pump(tester, Row(children: [tile(own)]));
    expect(customFrameClock.isRunning, isTrue);
    await pump(tester, const SizedBox());
    expect(customFrameClock.isRunning, isFalse);
  });

  testWidgets('a card that can do nothing now is dark, and its frame, too', (
    tester,
  ) async {
    for (final (name, card) in [
      ('rested', tile(own, rested: true)),
      ('cannot_attack', tile(own, cannotAttack: true)),
      ('dimmed', tile(own, dimmed: true)),
    ]) {
      await pump(tester, card);
      final shade = tester.widget<ColoredBox>(
        find.byKey(ValueKey('corsair_tile_$name')),
      );
      expect(shade.color, const Color(0x73000000), reason: name);
      expect(
        tester.widget<CustomFrameBase>(_frame).isDimmed,
        isTrue,
        reason: name,
      );
    }
  });

  testWidgets('it stands still with less motion, and on a covered page', (
    tester,
  ) async {
    for (final (isStill, isTicking) in [(true, true), (false, false)]) {
      await pump(tester, tile(own), isStill: isStill, isTicking: isTicking);
      expect(_light, findsOneWidget);
      expect(_painter(tester).clock, isNull);
      expect(customFrameClock.isRunning, isFalse);
    }
  });

  testWidgets('the frame begins at the very edge, and the picture inside it', (
    tester,
  ) async {
    for (final width in [68.0, 114.0, 243.0]) {
      for (final cue in [null, CardCue.play]) {
        await pump(tester, tile(own, width: width, cue: cue));
        final card = tester.getRect(find.byType(BoardCardTile));
        expect(tester.getRect(_frame), card);
        final shape = _painter(tester).shape;
        final (outer, inner) = shape.ring(card.size);
        expect(outer.outerRect, Offset.zero & card.size);
        // The corners of the card itself.
        expect(outer.tlRadius, const Radius.circular(10));
        final art = tester.getRect(find.byKey(_art)).shift(-card.topLeft);
        expect(art.left, greaterThan(0));
        expect(art.left, lessThan(inner.left));
        expect(art.bottom, greaterThan(inner.bottom));
        // The number touches the frame or is a little below it, so that nothing is seen above it.
        final cost = tester
            .getRect(find.byKey(const ValueKey('corsair_tile_cost_pill')))
            .shift(-card.topLeft);
        expect(cost.top, moreOrLessEquals(inner.top, epsilon: 0.5));
        expect(cost.left, moreOrLessEquals(inner.left, epsilon: 0.5));
      }
    }
  });

  testWidgets('nothing covers the borders that say what can be done', (
    tester,
  ) async {
    await pump(tester, tile(own));
    expect(_painter(tester).glows, isTrue);
    expect(_painter(tester).shape.inset, 0);
    await pump(tester, tile(own, cue: .play));
    expect(_painter(tester).glows, isFalse);
    expect(_painter(tester).shape.inset, 3);
  });

  testWidgets('sparks fly off the card, and never onto it', (tester) async {
    await pump(tester, tile(own, cue: .play));
    final painter = _painter(tester);
    final size = tester.getSize(_light);
    // Without the frame and its glints, as below the mouse pointer.
    final time = ValueNotifier<double>(0);
    addTearDown(time.dispose);
    final sparks = CustomLightPainter(
      clock: time,
      shape: painter.shape,
      color: painter.color,
      seed: painter.seed,
      isFrameFree: false,
      glows: false,
    );
    for (; time.value < 60; time.value += 0.1) {
      final canvas = _Sparks();
      sparks.paint(canvas, size);
      expect(canvas.places, isNotEmpty);
      for (final place in canvas.places) {
        expect((Offset.zero & size).overlaps(place), isFalse);
      }
    }
  });

  for (final brightness in Brightness.values) {
    for (final seed in [0xFF6B2D5C, 0xFF1E88E5]) {
      testWidgets('paints for minutes (${brightness.name}, $seed)', (
        tester,
      ) async {
        await pump(
          tester,
          Column(
            children: [
              tile(own, width: 60),
              tile(own, cue: .play),
              LargeCard(definition: own, words: const GameWords(), width: 200),
            ],
          ),
          brightness: brightness,
          seed: seed,
        );
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 3700));
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
