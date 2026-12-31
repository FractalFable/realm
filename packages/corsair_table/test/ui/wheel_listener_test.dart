import 'package:corsair_table/src/ui/wheel_listener.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const at = Offset(400, 100);
  late ScrollController page;
  late List<double> wheels;
  late bool isWanted;

  setUp(() {
    page = ScrollController();
    addTearDown(page.dispose);
    wheels = [];
    isWanted = true;
  });

  void onWheel(PointerScrollEvent event) {
    if (!isWanted) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      expect(event.kind, PointerDeviceKind.trackpad);
      wheels.add(event.scrollDelta.dy);
    });
  }

  Future<void> show(WidgetTester tester, {bool isThere = true}) =>
      tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: SingleChildScrollView(
            controller: page,
            child: SizedBox(
              height: 5000,
              child: Align(
                alignment: .topCenter,
                child: isThere
                    ? WheelListener(
                        onWheel: onWheel,
                        child: const ColoredBox(
                          color: Color(0xFF000000),
                          child: SizedBox(width: 200, height: 200),
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ),
      );

  /// Two fingers that go from one of [places] to the next, and stay there.
  Future<TestGesture> move(WidgetTester tester, List<double> places) async {
    final fingers = await tester.createGesture(kind: .trackpad);
    await fingers.panZoomStart(at);
    for (final place in places) {
      await fingers.panZoomUpdate(at, pan: Offset(0, place));
      await tester.pump();
    }
    return fingers;
  }

  Future<void> end(WidgetTester tester, TestGesture fingers, double to) async {
    await fingers.panZoomUpdate(at, pan: Offset(0, to));
    await fingers.panZoomEnd();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('what it uses does not scroll the page', (tester) async {
    await show(tester);
    await end(tester, await move(tester, [-10, -60]), -200);
    expect(wheels, [10, 50, 140]);
    expect(page.offset, 0);
  });

  testWidgets('what it does not use scrolls the page', (tester) async {
    isWanted = false;
    await show(tester);
    final fingers = await move(tester, [-10, -60, -200]);
    // The page has them now.
    isWanted = true;
    await end(tester, fingers, -250);
    expect(wheels, isEmpty);
    expect(page.offset, greaterThan(100));
  });

  testWidgets('hears nothing more once it is gone', (tester) async {
    await show(tester);
    final fingers = await move(tester, [-10]);
    await show(tester, isThere: false);
    await end(tester, fingers, -90);
    expect(wheels, [10]);
  });
}
