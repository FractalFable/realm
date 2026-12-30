import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  // Not a widget test: there can be only one binding.
  test('moves of a finger wait for the frame, and a mouse does not', () {
    SmoothTouchBinding.ensureInitialized(isNeeded: true);
    final binding = WidgetsBinding.instance;
    expect(binding, isA<SmoothTouchBinding>());
    SmoothTouchBinding.ensureInitialized(isNeeded: true);
    expect(WidgetsBinding.instance, same(binding));

    final sent = <PointerEvent>[];
    binding.pointerRouter.addGlobalRoute(sent.add);
    const start = Duration(milliseconds: 100);

    binding
      ..handlePointerEvent(const PointerDownEvent(timeStamp: start))
      ..handlePointerEvent(
        const PointerMoveEvent(position: Offset(0, 10), timeStamp: start),
      );
    expect(sent.single, isA<PointerDownEvent>());

    binding
      ..handleBeginFrame(start)
      ..handleDrawFrame();
    expect(sent.last, isA<PointerMoveEvent>());
    expect(sent.last.delta, const Offset(0, 10));

    binding
      ..handlePointerEvent(
        const PointerUpEvent(position: Offset(0, 10), timeStamp: start),
      )
      ..handlePointerEvent(
        const PointerDownEvent(pointer: 2, kind: .mouse, timeStamp: start),
      )
      ..handlePointerEvent(
        const PointerMoveEvent(
          pointer: 2,
          kind: .mouse,
          position: Offset(0, 5),
          timeStamp: start,
        ),
      );
    expect(sent.last.kind, PointerDeviceKind.mouse);
    expect(sent.last, isA<PointerMoveEvent>());
  });
}
