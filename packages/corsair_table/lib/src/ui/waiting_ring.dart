import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/border_look.dart';
import '../look/player_look.dart';
import '../look/player_looks.dart';
import '../look/power.dart';
import 'band_mesh.dart';
import 'glow_paint.dart';

/// A border around the [child] that the match waits for, or that can be used. It
/// glows as the player chose for its [place], again and again, so that it is
/// noticed from the other end of the table. For people who want less motion, it
/// shines evenly and stands still.
class const WaitingRing({
  required final Widget child,

  /// Whether the match waits. Without it, only the [child] is there.
  final bool isOn = true,

  /// What the border is for.
  final BorderPlace place = .waiting,

  /// The color of the border, if it is not that of a question. For what is not
  /// [BorderPlace.waiting], the player can have chosen another one.
  final Color? color,

  /// The corners of the [child].
  final BorderRadius corners = .zero,

  /// How far it also shines around the [child], which finds one card among many.
  /// Leave it at 0 where something cuts off what is outside of the [child].
  final double reach = 0,

  /// The shape of the light: the [child] itself, or a shield in front of it.
  final BlockShape shape = .card,

  /// Shows this, and not what the player chose.
  final BorderLook? sample,

  /// Each number has its sparks at other places.
  final int seed = 0,

  /// Whether it only shows one moment, because many are beside each other.
  final bool isSample = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final look = sample ?? LookScope.of(context).borderOf(place);
    final chosen = look.color;
    final power = look.style?.power;
    // A color that says something, such as whose turn it is, stays also if the
    // player chose another one: that is for cards.
    final own = color;
    final says = own != null && place == .waiting;
    final line = says
        ? own
        : chosen?.body ?? power?.color ?? own ?? context.colors.ember;
    final tones = says
        ? power?.tonesOf(own, Color.lerp(own, const Color(0xFFFFFFFF), 0.7)!)
        : chosen == null
        ? null
        : power?.tonesOf(line, chosen.light);
    Widget build(BuildContext context, ValueListenable<double>? seconds) {
      // Without a clock, only the line of it is there.
      CustomPaint glow(ValueListenable<double> seconds) => CustomPaint(
        foregroundPainter: _GlowPainter(
          style: look.style,
          shape: shape,
          seconds: seconds,
          isSteady: look.isSteady,
          color: line,
          tones: tones,
          corners: corners,
          reach: reach,
          seed: seed,
        ),
        child: child,
      );
      if (isOn && seconds != null) return glow(seconds);
      _RingPainter? painter({required bool isBehind}) => isOn
          ? _RingPainter(
              color: line,
              corners: corners,
              reach: reach,
              isBehind: isBehind,
            )
          : null;
      return CustomPaint(
        painter: reach > 0 ? painter(isBehind: true) : null,
        foregroundPainter: painter(isBehind: false),
        child: isOn && shape == .shield
            ? glow(kAlwaysDismissedAnimation)
            : child,
      );
    }

    if (isSample) {
      const moment = AlwaysStoppedAnimation(GlowPaint.beat / 2);
      return build(context, moment);
    }
    if (look.isSteady) return SteadyClock(isOn: isOn, builder: build);
    return WaitingPulse(
      isOn: isOn,
      // A new color is news, so it does not wait for the next pulse.
      news: color,
      builder: (context, pulse) =>
          build(context, pulse?.drive(Tween(begin: 0, end: GlowPaint.beat))),
    );
  }
}

/// The seconds since something came that moves without a rest.
class const SteadyClock({
  /// Gets `null` when nothing should move, as that of [WaitingPulse].
  required final Widget Function(
    BuildContext context,
    ValueListenable<double>? seconds,
  )
  builder,
  final bool isOn = true,
  super.key,
}) extends StatefulWidget {
  @override
  State<SteadyClock> createState() => _SteadyClockState();
}

class _SteadyClockState extends State<SteadyClock>
    with SingleTickerProviderStateMixin {
  final _seconds = ValueNotifier<double>(0);
  late final _ticker = createTicker(
    (time) => _seconds.value = time.inMicroseconds / 1e6,
  );

  void _sync() {
    final runs = widget.isOn && !MediaQuery.disableAnimationsOf(context);
    if (runs == _ticker.isActive) return;
    if (runs) {
      _seconds.value = 0;
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SteadyClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _ticker.isActive ? _seconds : null);
}

/// The beat of all that waits for the player: it runs from 0 to 1, and rests
/// before the next time. That is calmer than one without end, and no frames are
/// drawn while a player thinks and nothing changes.
class const WaitingPulse({
  /// Gets `null` when nothing should move: it is not on, or people want less
  /// motion.
  required final Widget Function(BuildContext context, Animation<double>? pulse)
  builder,
  final bool isOn = true,

  /// What starts the next beat at once when it changes.
  final Object? news,
  super.key,
}) extends StatefulWidget {
  @override
  State<WaitingPulse> createState() => _WaitingPulseState();
}

class _WaitingPulseState extends State<WaitingPulse>
    with SingleTickerProviderStateMixin {
  static const _rest = Duration(milliseconds: 500);

  late final AnimationController _pulse =
      AnimationController(
        vsync: this,
        duration: Duration(milliseconds: (GlowPaint.beat * 1000).round()),
      )..addStatusListener((status) {
        if (!status.isCompleted) return;
        _timer?.cancel();
        _timer = Timer(_rest, _beat);
      });
  bool _isBeating = false;

  // All of them beat together: two on one card would look restless, and the
  // rests of several could fill each other.
  static final _beating = <_WaitingPulseState>{};
  static Timer? _timer;

  static void _beat() {
    _timer?.cancel();
    for (final one in _beating) {
      one._pulse.forward(from: 0);
    }
  }

  void _stop() {
    _beating.remove(this);
    if (_beating.isEmpty) _timer?.cancel();
  }

  void _sync() {
    final beats = widget.isOn && !MediaQuery.disableAnimationsOf(context);
    if (beats == _isBeating) return;
    _isBeating = beats;
    if (beats) {
      final other = _beating.firstOrNull;
      _beating.add(this);
      if (other == null) return _beat();
      // It joins the others where they are. While they rest, so does it.
      if (other._pulse.isAnimating) _pulse.forward(from: other._pulse.value);
      return;
    }
    _stop();
    _pulse.reset();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(WaitingPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
    if (_isBeating && oldWidget.news != widget.news) _beat();
  }

  @override
  void dispose() {
    _stop();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _isBeating ? _pulse : null);
}

class _GlowPainter({
  /// `null` for the bolts of a warning.
  required final GlowStyle? style,
  required final BlockShape shape,

  /// Since the start of the beat, or since it came if it [isSteady].
  required final ValueListenable<double> seconds,
  required final bool isSteady,
  required final Color color,
  required final PowerTones? tones,
  required final BorderRadius corners,
  required final double reach,
  required final int seed,
}) extends CustomPainter {
  this : super(repaint: seconds);

  // The places around the edge stay the same from frame to frame.
  GlowPaint? _glow;
  Size? _size;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (_size != size) {
      _size = size;
      final edge = corners.toRRect(Offset.zero & size);
      _glow = switch (style) {
        null => GlowPaint.warning(
          edge: edge,
          color: color,
          reach: reach,
          seed: seed,
        ),
        final style => GlowPaint(
          style,
          shape: shape,
          edge: edge,
          color: color,
          reach: reach,
          tones: tones,
          seed: seed,
        ),
      };
    }
    _glow!.paintAfter(canvas, seconds.value, isSteady: isSteady);
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.style != style ||
      old.shape != shape ||
      old.seconds != seconds ||
      old.isSteady != isSteady ||
      old.color != color ||
      old.tones != tones ||
      old.corners != corners ||
      old.reach != reach ||
      old.seed != seed;
}

/// The border while it stands still.
class _RingPainter({
  required final Color color,
  required final BorderRadius corners,
  required final double reach,

  /// Whether this is the shine around the child, and not the border on it.
  required final bool isBehind,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final edge = corners.toRRect(Offset.zero & size);
    if (isBehind) {
      final (middle, blur) = (reach / 2, reach / 3);
      canvas.drawShine(
        edge,
        color,
        from: -1, // The child covers the rest.
        to: middle + blur * 2.2,
        alphaAt: (out) => 0.9 * bellBelow((middle - out) / blur),
      );
      return;
    }
    final width = reach > 0 ? 7.0 : 5.0;
    final line = Paint()
      ..style = .stroke
      ..strokeWidth = width
      ..color = color;
    canvas
      ..save()
      // All of it is inside: what is around it may be cut off.
      ..clipRRect(edge)
      // A line that is 20 wide and has a blur of 7.
      ..drawShine(
        edge,
        color,
        from: 0,
        to: -25,
        alphaAt: (out) =>
            0.55 * (bellBelow((10 + out) / 7) - bellBelow((out - 10) / 7)),
      )
      ..drawRRect(edge.deflate(width / 2), line)
      ..restore();
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.corners != corners || old.reach != reach;
}
