import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/player_look.dart';
import '../look/player_looks.dart';
import 'custom_frame.dart' show customFrameClock;
import 'priority_paint.dart';

/// Shows over both boards who has to act now, in the [PriorityStyle] of the
/// player. When the other player has to act, it goes over to that board.
///
/// For people who want less motion, it stands still and jumps.
class const PriorityMark({
  /// Whose board has it. Null for nobody, such as after the match.
  required final PlayerSeat? seat,

  /// Whose board is the lower one. When the table turns, this turns with it.
  required final PlayerSeat bottomSeat,

  /// How high each of the two boards is.
  required final double boardHeight,

  /// Where the upper board starts.
  final double top = 0,

  /// How much room the cards leave on each side.
  final double edge = 0,

  /// Whether the player who acts chooses cards of the other board. That one is
  /// not so dark then.
  final bool isChoosing = false,
  super.key,
}) extends StatefulWidget {
  /// How long it moves while a player thinks, and how long it rests before the
  /// next time.
  ///
  /// It is there for the whole match, and each frame of it draws all of the
  /// table again. That is little for a graphics card. Without one, three open
  /// tables that hardly rested took ten times longer to answer a click.
  static const run = Duration(milliseconds: 1600);
  static const rest = Duration(milliseconds: 2400);

  @override
  State<PriorityMark> createState() => _PriorityMarkState();
}

class _PriorityMarkState extends State<PriorityMark>
    with TickerProviderStateMixin {
  // It has arrived.
  late final _shift = AnimationController(vsync: this, value: 1);
  late final _beat =
      AnimationController(vsync: this, duration: PriorityMark.run)
        ..addStatusListener((status) {
          if (status.isCompleted) _timer = Timer(PriorityMark.rest, _breathe);
        });
  Timer? _timer;
  bool _isMoving = false;
  PriorityStyle _style = .spotlight;

  late bool _isBottom = widget.seat == null || widget.seat == widget.bottomSeat;

  void _breathe() {
    _timer?.cancel();
    if (_style == .spotlight) return _beat.reset(); // It stands still.
    _beat.forward(from: 0);
  }

  /// Reads the style. On the way, another one would jump to another place, so
  /// it arrives at once. A new style also moves at once and does not rest first,
  /// so that the player sees what they chose.
  void _readStyle() {
    final style = LookScope.of(context).priority;
    if (style == _style) return;
    _style = style;
    if (_shift.isAnimating) _shift.value = 1;
    if (_isMoving) _breathe();
  }

  /// Starts the beat, or stops it.
  void _sync({bool isNews = false}) {
    final moves =
        widget.seat != null && !MediaQuery.disableAnimationsOf(context);
    if (!moves) {
      _timer?.cancel();
      _beat.reset();
      _shift.value = 1;
    } else if (isNews || !_isMoving) {
      _breathe();
    }
    _isMoving = moves;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _readStyle();
    _sync();
  }

  @override
  void didUpdateWidget(PriorityMark old) {
    super.didUpdateWidget(old);
    // Maybe it is still on its way to the other one.
    final start = _shift.isAnimating
        ? PriorityPainter.turnedBack(
            _style,
            _shift.value,
            to: LookScope.of(context).priority,
          )
        : 0.0;
    _readStyle();
    final hasTurned = widget.bottomSeat != old.bottomSeat;
    final isNews = widget.seat != old.seat;
    if (!isNews && !hasTurned) return;
    final wasBottom = _isBottom;
    // After the match, it fades out where it was.
    if (widget.seat ?? old.seat case final seat?) {
      _isBottom = seat == widget.bottomSeat;
    }
    if (widget.seat == null) return _sync();
    // The boards jump when the table turns. If nobody had it, it comes up where
    // it belongs.
    if (hasTurned ||
        old.seat == null ||
        wasBottom == _isBottom ||
        MediaQuery.disableAnimationsOf(context)) {
      _shift.value = 1;
      return _sync(isNews: isNews);
    }
    // Nothing else moves until it is there.
    _timer?.cancel();
    _beat.reset();
    _shift.duration = PriorityPainter.timeOf(_style);
    unawaited(
      _shift.forward(from: start).then((_) {
        if (mounted && _isMoving) _breathe();
      }),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _beat.dispose();
    _shift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isStill = MediaQuery.disableAnimationsOf(context);
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: widget.seat == null ? 0 : 1,
        duration: isStill ? Duration.zero : const Duration(milliseconds: 250),
        // The cards below are not painted again with each step.
        child: RepaintBoundary(
          child: TweenAnimationBuilder(
            tween: Tween<double>(end: widget.isChoosing ? 0.15 : 0.4),
            duration: isStill
                ? Duration.zero
                : const Duration(milliseconds: 200),
            builder: (context, darkness, _) => CustomPaint(
              size: .infinite,
              painter: PriorityPainter(
                style: _style,
                isBottom: _isBottom,
                shift: _shift,
                beat: _isMoving ? _beat : null,
                clock: _isMoving && _style == .fire ? customFrameClock : null,
                top: widget.top,
                boardHeight: widget.boardHeight,
                edge: widget.edge,
                colors: priorityColorsOf(context, _style),
                darkness: darkness,
                pixel: pixel,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The lower board has the color of the app, and the upper one another color
/// that cannot be mistaken for it. The [PriorityStyle.lines] have one color.
PriorityColors priorityColorsOf(BuildContext context, PriorityStyle style) {
  final brand = context.colors.brand;
  if (style == .lines) return (bottom: brand, top: brand);
  // A dark color would look like dirt, not like light.
  final hsl = HSLColor.fromColor(brand);
  final bright = hsl
      .withSaturation(math.min(1, hsl.saturation * 2))
      .withLightness(hsl.lightness.clamp(0.58, 0.68));
  final other = bright
      .withSaturation(math.max(0.8, bright.saturation))
      .withHue((hsl.hue + 190) % 360);
  return (bottom: bright.toColor(), top: other.toColor());
}
