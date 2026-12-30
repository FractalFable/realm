import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';

class _Counting extends CustomPainter {
  _Counting(this.color, this.painted);

  final Color color;
  final List<Color> painted;

  @override
  void paint(Canvas canvas, Size size) {
    painted.add(color);
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Counting old) => old.color != color;
}

void main() {
  const red = Color(0xFFFF0000);
  const blue = Color(0xFF0000FF);

  testWidgets('is painted again only for a new look, size, or sharpness', (
    tester,
  ) async {
    final painted = <Color>[];
    Future<void> show(
      Color color, {
      double top = 0,
      double width = 100,
      double sharp = 2,
    }) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(devicePixelRatio: sharp),
        child: Align(
          alignment: .topLeft,
          child: Padding(
            padding: .only(top: top),
            child: SizedBox(
              width: width,
              height: 50,
              child: StillPicture(
                look: color,
                isOn: true,
                child: CustomPaint(painter: _Counting(color, painted)),
              ),
            ),
          ),
        ),
      ),
    );

    await show(red);
    await show(red, top: 20);
    await show(red, top: 40);
    expect(painted, [red]);

    await show(blue, top: 40);
    expect(painted, [red, blue]);

    await show(blue, width: 200);
    expect(painted, [red, blue, blue]);

    // Such as after zooming in.
    await show(blue, width: 200, sharp: 3);
    expect(painted, [red, blue, blue, blue]);
  });

  testWidgets('two of them on a page stay apart', (tester) async {
    final painted = <Color>[];
    Future<void> show(Color second) => tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: Column(
          children: [
            for (final (index, color) in [red, second].indexed)
              SizedBox(
                key: ValueKey(index),
                width: 100,
                height: 50,
                child: StillPicture(
                  look: color,
                  isOn: true,
                  child: CustomPaint(painter: _Counting(color, painted)),
                ),
              ),
          ],
        ),
      ),
    );

    await show(blue);
    expect(painted, [red, blue]);

    await show(red);
    expect(painted, [red, blue, red]);
  });
}
