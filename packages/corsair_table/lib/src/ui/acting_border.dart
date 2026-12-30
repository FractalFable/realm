import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'band_mesh.dart';

/// The lines above and below the board of whoever has to act now, over both
/// boards. A light runs along them again and again, and when the other player
/// has to act, they slide to the other board.
///
/// For people who want less motion, they stand still and jump.
class const ActingBorder({
  /// Whose board has them. Null for nobody, such as after the match.
  required final PlayerSeat? seat,

  /// Whose board is the lower one. When the table turns, the lines turn with it.
  required final PlayerSeat bottomSeat,

  /// Where the upper board starts.
  required final double top,

  /// How high each of the two boards is.
  required final double boardHeight,
  super.key,
}) extends StatefulWidget {
  /// How long the lines are on their way to the other board.
  static const slide = Duration(milliseconds: 480);

  /// How long the light runs, and how long it rests before the next time.
  ///
  /// The border is there for the whole match, and each frame of it draws all of
  /// the table again. That is little for a graphics card. Without one, three
  /// open tables that hardly rested took ten times longer to answer a click.
  static const run = Duration(milliseconds: 1600);
  static const rest = Duration(milliseconds: 2400);

  @override
  State<ActingBorder> createState() => _ActingBorderState();
}

class _ActingBorderState extends State<ActingBorder>
    with TickerProviderStateMixin {
  // From 0 for the upper board to 1 for the lower one.
  late final _place = AnimationController(
    vsync: this,
    value: _placeOf(widget.seat ?? widget.bottomSeat),
  );
  late double _from = _place.value;

  late final _light =
      AnimationController(vsync: this, duration: ActingBorder.run)
        ..addStatusListener((status) {
          if (status.isCompleted) _timer = Timer(ActingBorder.rest, _shine);
        });
  Timer? _timer;
  bool _isShining = false;

  /// Lets the light run, now and again and again.
  void _shine() {
    _timer?.cancel();
    _light.forward(from: 0);
  }

  void _sync({bool isNews = false}) {
    final shines =
        widget.seat != null && !MediaQuery.disableAnimationsOf(context);
    if (shines && (isNews || !_isShining)) _shine();
    if (!shines) {
      _timer?.cancel();
      _light.reset();
    }
    _isShining = shines;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  double _placeOf(PlayerSeat seat) => seat == widget.bottomSeat ? 1 : 0;

  @override
  void didUpdateWidget(ActingBorder oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The light starts again with the player who has to act now.
    _sync(isNews: widget.seat != oldWidget.seat);
    final hasTurned = widget.bottomSeat != oldWidget.bottomSeat;
    if (widget.seat == oldWidget.seat && !hasTurned) return;
    // After the match, they fade out where they were.
    final seat = widget.seat ?? oldWidget.seat;
    if (seat == null) return;
    final to = _placeOf(seat);
    // The boards jump when the table turns. If nobody had the lines, they come
    // up where they belong.
    if (hasTurned ||
        oldWidget.seat == null ||
        MediaQuery.disableAnimationsOf(context)) {
      _place.value = _from = to;
      return;
    }
    // Maybe they were still on their way to the other one.
    _from = _place.value;
    _place.animateTo(
      to,
      duration: ActingBorder.slide,
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _light.dispose();
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      opacity: widget.seat == null ? 0 : 1,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
      // The cards below are not painted again with each step.
      child: RepaintBoundary(
        child: CustomPaint(
          size: .infinite,
          painter: ActingBorderPainter(
            place: _place,
            from: _from,
            pulse: _isShining ? _light : null,
            top: widget.top,
            boardHeight: widget.boardHeight,
            color: context.colors.brand,
          ),
        ),
      ),
    ),
  );
}

/// Paints [ActingBorder].
@visibleForTesting
class ActingBorderPainter({
  /// From 0 for the upper board to 1 for the lower one.
  required final Animation<double> place,

  /// Where [place] was when the lines started to slide.
  required final double from,

  /// The way of the light, from 0 to 1. Null while it stands still.
  required final Animation<double>? pulse,
  required final double top,
  required final double boardHeight,
  required final Color color,
}) extends CustomPainter {
  this : super(repaint: Listenable.merge([place, pulse]));

  static const _width = 4.0;
  static const _columns = 96;

  /// How strong the shine is at each distance from the line into the board.
  static const _shine = [
    (-10.0, 0.0),
    (0.0, 0.55),
    (8.0, 0.32),
    (20.0, 0.11),
    (38.0, 0.0),
  ];

  /// The board that has the lines now, or what is between the two.
  @visibleForTesting
  Rect boxIn(Size size) => Rect.fromLTWH(
    0,
    top + boardHeight * place.value,
    size.width,
    boardHeight,
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = boxIn(size);
    // The fastest in the middle of the way, and nothing at both ends.
    final way = (place.value - from).abs();
    final to = place.isAnimating ? (from < place.value ? 1.0 : 0.0) : from;
    final whole = (to - from).abs();
    final speed = whole == 0
        ? 0.0
        : math.sin(math.min(1, way / whole) * math.pi);
    final isDown = place.value > from;

    final line = Paint()..color = color;
    for (final isUpper in const [true, false]) {
      final edge = isUpper ? box.top : box.bottom;
      final inward = Offset(0, isUpper ? 1 : -1);
      canvas.drawRect(
        Rect.fromLTWH(0, isUpper ? edge : edge - _width, size.width, _width),
        line,
      );
      if (speed > 0) {
        // What it leaves behind on its way.
        final tail = math.min(120, way * boardHeight).toDouble() * speed;
        final mesh = Mesh(color);
        final back = Offset(0, isDown ? -1 : 1);
        for (final (index, (out, alpha)) in [
          (0.0, 0.5 * speed),
          (tail, 0.0),
        ].indexed) {
          if (index > 0) mesh.join(2);
          mesh
            ..add(0, edge, back, out, alpha)
            ..add(size.width, edge, back, out, alpha);
        }
        mesh.drawOn(canvas);
      }
      _paintLight(canvas, size.width, edge, inward, speed, isRight: isUpper);
    }
  }

  /// The shine of one line, and the light that runs along it: to the right
  /// above the board, and back to the left below it.
  void _paintLight(
    Canvas canvas,
    double width,
    double edge,
    Offset inward,
    double speed, {
    required bool isRight,
  }) {
    // It comes from outside, and its tail is gone before it rests.
    final pulse = this.pulse?.value;
    final head = pulse == null ? null : -0.05 + 1.75 * pulse;
    final lights = [
      for (var i = 0; i <= _columns; i++)
        if (head == null)
          0.0
        else
          _lightAt(head - (isRight ? i : _columns - i) / _columns),
    ];
    final shine = Mesh(color);
    for (final (row, (out, strength)) in _shine.indexed) {
      if (row > 0) shine.join(_columns + 1);
      for (final (i, light) in lights.indexed) {
        shine.add(
          width * i / _columns,
          edge,
          inward,
          out,
          strength * (0.5 + 1.2 * light + 0.5 * speed),
        );
      }
    }
    shine.drawOn(canvas);
    if (head == null) return;
    final glint = Mesh(const Color(0xFFFFFFFF));
    for (final (row, out) in const [0.0, _width].indexed) {
      if (row > 0) glint.join(_columns + 1);
      for (final (i, light) in lights.indexed) {
        glint.add(width * i / _columns, edge, inward, out, 0.9 * light);
      }
    }
    if (head > 0 && head < 1) {
      glint.addStar(
        Offset(
          width * (isRight ? head : 1 - head),
          edge + inward.dy * _width / 2,
        ),
        22,
        alpha: math.sin(head * math.pi),
        color: color,
      );
    }
    glint.drawOn(canvas);
  }

  /// How bright it is at a place that the head of the light has passed by
  /// [behind], as a part of the line.
  static double _lightAt(double behind) => behind < 0
      ? math.exp(-math.pow(behind / 0.012, 2))
      : math.exp(-behind / 0.13);

  @override
  bool shouldRepaint(ActingBorderPainter old) =>
      old.place != place ||
      old.from != from ||
      old.pulse != pulse ||
      old.top != top ||
      old.boardHeight != boardHeight ||
      old.color != color;
}
