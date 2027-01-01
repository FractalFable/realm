import 'dart:math' as math;

import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';

import 'table_effects.dart';

/// A small window on top of the table, which stays as it is. The player moves
/// it by its title and resizes it by its edges, and the device remembers both.
class const FloatingWindow({
  /// Under which name the device keeps the place.
  required final String name,
  required final AppStorage? storage,

  /// Where it is until the player has moved it, in a room of this size.
  required final Rect Function(Size room) initialPlace,

  /// What is in it. The player moves the window by what is in `handle`.
  required final Widget Function(
    BuildContext context,
    Widget Function(Widget title) handle,
  )
  builder,

  /// While something is dragged across the table: what is below can be seen, and
  /// the window takes no pointer.
  final bool isSeeThrough = false,
  super.key,
}) extends StatefulWidget {
  static const leastSize = Size(300, 300);

  @override
  State<FloatingWindow> createState() => _FloatingWindowState();
}

/// The size of a window, and how far from the left and the top it is, as a part
/// of what it leaves free. So it stays at an edge when the page changes.
@immutable
class const _Place(
  final double x,
  final double y,
  final double width,
  final double height,
) {
  factory _Place.of(Rect rect, Size room) {
    double part(double before, double free) =>
        free <= 0 ? 0 : (before / free).clamp(0, 1);
    return _Place(
      part(rect.left, room.width - rect.width),
      part(rect.top, room.height - rect.height),
      rect.width,
      rect.height,
    );
  }

  /// `null` for anything that is no place, because it comes from the device.
  static _Place? parse(String? text) {
    final numbers = [
      for (final part in (text ?? '').split(',')) ?double.tryParse(part),
    ];
    if (numbers case [final x, final y, final width, final height]
        when numbers.every((n) => n.isFinite && n >= 0) && x <= 1 && y <= 1) {
      return _Place(x, y, width, height);
    }
    return null;
  }

  String get text => '$x,$y,$width,$height';

  Rect inside(Size room) {
    const least = FloatingWindow.leastSize;
    double fit(double size, double least, double most) =>
        size.clamp(math.min(least, most), most);
    final size = Size(
      fit(width, least.width, room.width),
      fit(height, least.height, room.height),
    );
    return Offset(
          x * (room.width - size.width),
          y * (room.height - size.height),
        ) &
        size;
  }
}

class _FloatingWindowState extends State<FloatingWindow> {
  /// How wide the part of an edge is that resizes the window.
  static const _edge = 6.0;

  String get _key => 'window.${widget.name}';

  late _Place? _place = _Place.parse(widget.storage?.read(_key));
  Size _room = Size.zero;

  /// Where the window was when the player took hold of it, and how far the
  /// pointer has gone since then.
  Rect _start = Rect.zero;
  Offset _moved = Offset.zero;

  Rect get _rect =>
      (_place ?? _Place.of(widget.initialPlace(_room), _room)).inside(_room);

  void _begin(DragStartDetails _) {
    _start = _rect;
    _moved = Offset.zero;
  }

  void _keep([DragEndDetails? _]) {
    if (_place case final place?) widget.storage?.write(_key, place.text);
  }

  void _move(DragUpdateDetails details) {
    _moved += details.delta;
    final to = _start.topLeft + _moved;
    _set(
      Offset(
            to.dx.clamp(0, math.max(0, _room.width - _start.width)),
            to.dy.clamp(0, math.max(0, _room.height - _start.height)),
          ) &
          _start.size,
    );
  }

  /// Moves the edges at [side], and no other.
  void _resize(DragUpdateDetails details, Alignment side) {
    _moved += details.delta;
    final Rect(:left, :top, :right, :bottom) = _start;
    final width = math.min(FloatingWindow.leastSize.width, _start.width);
    final height = math.min(FloatingWindow.leastSize.height, _start.height);
    _set(
      Rect.fromLTRB(
        side.x < 0 ? (left + _moved.dx).clamp(0, right - width) : left,
        side.y < 0 ? (top + _moved.dy).clamp(0, bottom - height) : top,
        side.x > 0
            ? (right + _moved.dx).clamp(left + width, _room.width)
            : right,
        side.y > 0
            ? (bottom + _moved.dy).clamp(top + height, _room.height)
            : bottom,
      ),
    );
  }

  void _set(Rect rect) => setState(() => _place = _Place.of(rect, _room));

  Widget _handle(Widget title) => MouseRegion(
    cursor: SystemMouseCursors.move,
    child: GestureDetector(
      key: ValueKey('corsair_window_title_${widget.name}'),
      behavior: .opaque,
      onPanStart: _begin,
      onPanUpdate: _move,
      onPanEnd: _keep,
      onPanCancel: _keep,
      child: InkPlate(
        accent: InkColors.red,
        padding: const .only(left: 16),
        child: title,
      ),
    ),
  );

  Widget _grip(Alignment side) {
    final cursor = switch ((side.x, side.y)) {
      (0, _) => SystemMouseCursors.resizeUpDown,
      (_, 0) => SystemMouseCursors.resizeLeftRight,
      (final x, final y) when x == y =>
        SystemMouseCursors.resizeUpLeftDownRight,
      _ => SystemMouseCursors.resizeUpRightDownLeft,
    };
    // A corner is easier to get hold of, and lies on top of both edges.
    const corner = 2 * _edge;
    return Positioned(
      left: side.x > 0 ? null : (side.x == 0 ? corner : 0),
      right: side.x < 0 ? null : (side.x == 0 ? corner : 0),
      top: side.y > 0 ? null : (side.y == 0 ? corner : 0),
      bottom: side.y < 0 ? null : (side.y == 0 ? corner : 0),
      width: side.x == 0 ? null : (side.y == 0 ? _edge : corner),
      height: side.y == 0 ? null : (side.x == 0 ? _edge : corner),
      child: MouseRegion(
        cursor: cursor,
        child: GestureDetector(
          key: ValueKey('corsair_window_${widget.name}_${side.x}_${side.y}'),
          behavior: .opaque,
          excludeFromSemantics: true,
          onPanStart: _begin,
          onPanUpdate: (details) => _resize(details, side),
          onPanEnd: _keep,
          onPanCancel: _keep,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AboveTableEffects(
    child: LayoutBuilder(
      builder: (context, constraints) {
        _room = constraints.biggest;
        return Stack(
          children: [
            Positioned.fromRect(
              rect: _rect,
              child: IgnorePointer(
                ignoring: widget.isSeeThrough,
                child: Opacity(
                  opacity: widget.isSeeThrough ? 0.25 : 1,
                  child: DecoratedBox(
                    key: ValueKey('corsair_window_${widget.name}'),
                    // Like a panel of a manga, in which all is on ink.
                    decoration: BoxDecoration(
                      color: InkColors.ink,
                      border: Border.all(color: InkColors.white, width: 2),
                      boxShadow: const [
                        BoxShadow(color: InkColors.ink, spreadRadius: 3),
                        // No blur, because it moves.
                        BoxShadow(
                          color: Color(0x66000000),
                          offset: Offset(7, 7),
                          spreadRadius: 3,
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: InkTheme(
                            builder: (ink) => widget.builder(ink, _handle),
                          ),
                        ),
                        for (final side in const <Alignment>[
                          .topCenter,
                          .bottomCenter,
                          .centerLeft,
                          .centerRight,
                          .topLeft,
                          .topRight,
                          .bottomLeft,
                          .bottomRight,
                        ])
                          _grip(side),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
