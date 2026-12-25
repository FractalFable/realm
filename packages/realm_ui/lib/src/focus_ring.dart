import 'package:flutter/services.dart';
import 'package:flutter/widget_previews.dart';
import 'package:material_ui/material_ui.dart';

/// Draws a clear ring around the control that has the keyboard focus, because
/// Material only tints it, which is hard to see. The ring is only there for
/// people who use the keyboard, and not around text fields, which show it well.
///
/// Goes around everything, such as in the builder of a [MaterialApp].
class FocusRing extends StatefulWidget {
  /// Creates the ring for the controls in [child].
  const FocusRing({required this.child, super.key});

  /// The whole app.
  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  final _spot = ValueNotifier<_Spot?>(null);
  bool _usesKeyboard = false;
  bool _isWatching = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_look);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_look);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _spot.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!_usesKeyboard && event is KeyDownEvent) {
      _usesKeyboard = true;
      _look();
    }
    return false;
  }

  void _look() {
    if (_usesKeyboard) {
      _watch();
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _onPointer(PointerDownEvent _) {
    _usesKeyboard = false;
    _spot.value = null;
  }

  /// Looks again after every frame while there is a ring, because what has the
  /// focus also moves when the page scrolls or changes. Asks for no frames, or
  /// the app would never rest.
  void _watch() {
    if (_isWatching || !_usesKeyboard) {
      return;
    }
    _isWatching = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isWatching = false;
      if (mounted) {
        _spot.value = _usesKeyboard ? _find() : null;
        _watch();
      }
    });
  }

  _Spot? _find() {
    final node = FocusManager.instance.primaryFocus;
    final context = node?.context;
    final own = this.context.findRenderObject();
    if (node == null ||
        context == null ||
        !context.mounted ||
        node is FocusScopeNode ||
        node.skipTraversal ||
        own is! RenderBox ||
        context.findAncestorStateOfType<EditableTextState>() != null) {
      return null;
    }
    final rect = _rectOf(context, own);
    // A list keeps what has the focus far out of sight, but nowhere.
    if (rect == null || !rect.isFinite || rect.isEmpty) {
      return null;
    }
    var visible = Offset.zero & own.size;
    for (
      var list = Scrollable.maybeOf(context);
      list != null;
      list = Scrollable.maybeOf(list.context)
    ) {
      visible = visible.intersect(_rectOf(list.context, own) ?? visible);
    }
    return visible.overlaps(rect) ? (rect: rect, visible: visible) : null;
  }

  static Rect? _rectOf(BuildContext context, RenderBox own) =>
      switch (context.findRenderObject()) {
        final RenderBox box when box.attached && box.hasSize =>
          MatrixUtils.transformRect(
            box.getTransformTo(own),
            Offset.zero & box.size,
          ),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Listener(
      behavior: .translucent,
      onPointerDown: _onPointer,
      child: Stack(
        fit: .passthrough,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('realm_focus_ring'),
                  painter: _RingPainter(
                    _spot,
                    color: colors.onSurface,
                    halo: colors.surface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the focus is, and which part of the screen shows what is there.
typedef _Spot = ({Rect rect, Rect visible});

class _RingPainter extends CustomPainter {
  _RingPainter(this.spot, {required this.color, required this.halo})
    : super(repaint: spot);

  final ValueNotifier<_Spot?> spot;
  final Color color;

  /// Around the ring, so that it stands out from any color.
  final Color halo;

  @override
  void paint(Canvas canvas, Size size) {
    final spot = this.spot.value;
    if (spot == null) {
      return;
    }
    final ring = RRect.fromRectAndRadius(
      spot.rect.inflate(2),
      const Radius.circular(10),
    );
    final paint = Paint()..style = .stroke;
    canvas
      ..clipRect(spot.visible.inflate(5))
      ..drawRRect(
        ring,
        paint
          ..color = halo
          ..strokeWidth = 6,
      )
      ..drawRRect(
        ring,
        paint
          ..color = color
          ..strokeWidth = 3,
      );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.halo != halo || old.spot != spot;
}

/// Shows the ring in the widget previewer, once a key is pressed there.
@Preview(name: 'Focus ring', size: Size(240, 120))
Widget previewFocusRing() => FocusRing(
  child: Center(
    child: FilledButton(
      autofocus: true,
      onPressed: () {},
      child: const Text('Example Venue'),
    ),
  ),
);
