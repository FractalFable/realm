import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Tells [onWheel] when the wheel of a mouse turns over [child], or two fingers
/// move there on a touchpad, which counts as many small turns.
///
/// Browsers make a wheel out of a touchpad themselves. The apps for Windows and
/// macOS say what the fingers do, and only what scrolls or zooms understands it.
///
/// As with any wheel, [onWheel] has to register with the
/// [PointerSignalResolver] if it wants the event. What it leaves is for whatever
/// scrolls around it.
class const WheelListener({
  required final ValueChanged<PointerScrollEvent>? onWheel,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: (event) {
      if (event is PointerScrollEvent) onWheel?.call(event);
    },
    child: RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        _FingersAsWheel: GestureRecognizerFactoryWithHandlers<_FingersAsWheel>(
          _FingersAsWheel.new,
          (recognizer) => recognizer.onWheel = onWheel,
        ),
      },
      child: child,
    ),
  );
}

/// Two fingers on a touchpad, until something else takes them, such as a page
/// that scrolls. It takes them itself with the first turn that is of use.
class _FingersAsWheel extends OneSequenceGestureRecognizer {
  ValueChanged<PointerScrollEvent>? onWheel;

  @override
  bool isPointerAllowed(PointerDownEvent event) => false;

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) =>
      startTrackingPointer(event.pointer, event.transform);

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerPanZoomUpdateEvent) {
      var isUsed = true;
      final wheel = PointerScrollEvent(
        viewId: event.viewId,
        timeStamp: event.timeStamp,
        kind: .trackpad,
        device: event.device,
        position: event.position,
        scrollDelta: -event.panDelta,
        // Flutter asks only if nobody wants it.
        onRespond: ({required allowPlatformDefault}) => isUsed = false,
      );
      onWheel?.call(wheel);
      // Flutter does this by itself only for a real wheel.
      GestureBinding.instance.pointerSignalResolver.resolve(wheel);
      if (isUsed) resolve(.accepted);
    }
    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void rejectGesture(int pointer) => stopTrackingPointer(pointer);

  @override
  void didStopTrackingLastPointer(int pointer) => resolve(.rejected);

  @override
  String get debugDescription => 'fingers as wheel';
}
