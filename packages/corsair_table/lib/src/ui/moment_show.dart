import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../look/moment_look.dart';
import 'moment_pen.dart';
import 'moment_scene.dart';
import 'table_effects.dart' show TablePlace;
import 'table_shake.dart';

/// A card that a [MomentShow] draws. Its picture is taken from [tile].
class const MomentShot({
  required final Widget tile,

  /// Where the card lies when it begins.
  required final Rect at,

  /// Whether it can be seen there until then, because the table has it no more.
  final bool isGone = false,
});

/// Shows a [CardMoment] once, on top of the table. It takes pictures of the
/// cards, because a card that is cut or lifted is not a widget any more.
///
/// Until [delay] is over, it shows them as they were before, because the table
/// already has them as they are after it. What it shows never changes: another
/// show needs another key.
class const MomentShow({
  required final List<MomentShot> shots,

  /// Gets the pictures of [shots], in their order.
  required final MomentScene Function(List<CardDrawing> pictures) scene,

  /// How large one unit of the scene is.
  required final double scale,
  required final Duration delay,

  /// The cards that the owner must not show on the table from [onReady] until this
  /// is over or taken away.
  required final Set<TablePlace> holds,

  /// Where a card arrives with this. The owner shows it there only after that.
  required final Set<TablePlace> arrivals,

  /// The table moves by this.
  required final TableShake shake,

  /// Called when this shows the cards of [holds].
  required final VoidCallback onReady,

  /// The owner takes this away then, which lets go of the pictures. Not called for
  /// one that was taken away before its end.
  required final ValueChanged<Widget> onDone,

  /// Whether its cards stay as they are until [delay] is over, because another
  /// show has them until then.
  final bool waits = false,
  super.key,
}) extends StatefulWidget {
  @override
  State<MomentShow> createState() => _MomentShowState();
}

class _MomentShowState extends State<MomentShow>
    with SingleTickerProviderStateMixin {
  late final List<GlobalKey> _keys = [
    for (final _ in widget.shots) GlobalKey(),
  ];
  late final List<ui.Image?> _pictures = List.filled(_keys.length, null);
  late final List<int> _taken = List.filled(_keys.length, -1);
  late final MomentScene _scene = widget.scene([
    for (var i = 0; i < _keys.length; i++)
      (canvas, width) => _draw(i, canvas, width),
  ]);
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.delay + _scene.duration,
  );
  bool _isReady = false;

  /// What leans or shines is a little larger than the card.
  static const _margin = 0.12;

  @override
  void initState() {
    super.initState();
    _controller
      ..addListener(_tick)
      ..addStatusListener((status) {
        if (status.isCompleted) widget.onDone(widget);
      });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.waits) _begin();
      _controller.forward();
    });
  }

  @override
  void dispose() {
    if (_shakes) widget.shake.stopSoon(this);
    _controller.dispose();
    for (final picture in _pictures) {
      picture?.dispose();
    }
    super.dispose();
  }

  bool _shakes = false;

  double get _time =>
      _controller.value * _controller.duration!.inMicroseconds / 1000 -
      widget.delay.inMicroseconds / 1000;

  void _begin() {
    _takePictures();
    setState(() => _isReady = true);
    widget.onReady();
  }

  void _tick() {
    if (!_isReady) {
      if (_time < 0) return;
      _begin();
    } else {
      _takePictures();
    }
    final shake = _scene.shakeAt(_time) * widget.scale;
    if (shake != .zero || _shakes) {
      _shakes = shake != .zero;
      widget.shake.move(this, shake);
    }
  }

  /// Takes a picture of each card that has changed since the last one, such as
  /// because its artwork has come.
  void _takePictures() {
    final ratio = MediaQuery.devicePixelRatioOf(context) * 1.4;
    for (final (i, key) in _keys.indexed) {
      final card = key.currentContext?.findRenderObject();
      if (card is! _RenderShot || _taken[i] == card.paints) continue;
      if (card.paints == 0 || card.size.isEmpty) continue;
      final box = Offset.zero & card.size;
      _pictures[i]?.dispose();
      _pictures[i] = card.take(
        box.inflate(card.size.width * _margin),
        math.min(ratio, 700 / card.size.width),
      );
      _taken[i] = card.paints;
    }
  }

  void _draw(int index, Canvas canvas, double width) {
    final picture = _pictures[index];
    if (picture == null) return;
    final size = widget.shots[index].at.size;
    final whole = width * (1 + 2 * _margin);
    final high = width * (size.height / size.width + 2 * _margin);
    canvas.drawImageRect(
      picture,
      Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
      Rect.fromCenter(center: .zero, width: whole, height: high),
      Paint()..filterQuality = .medium,
    );
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: .expand,
      children: [
        for (final (i, shot) in widget.shots.indexed)
          Positioned.fromRect(
            rect: shot.at,
            child: Opacity(
              // At 0 it would not be painted at all, and there is no picture.
              opacity: shot.isGone && !_isReady ? 1 : 0.004,
              child: _Shot(key: _keys[i], child: shot.tile),
            ),
          ),
        if (_isReady)
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => CustomPaint(
              painter: MomentPainter(
                scene: _scene,
                time: _time,
                scale: widget.scale,
              ),
            ),
          ),
      ],
    ),
  );
}

class const _Shot({required super.child, super.key})
    extends SingleChildRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderShot();
}

/// Knows how often it was painted, and gives a picture of itself.
class _RenderShot extends RenderRepaintBoundary {
  int paints = 0;

  @override
  void paint(PaintingContext context, Offset offset) {
    paints++;
    super.paint(context, offset);
  }

  ui.Image take(Rect part, double ratio) =>
      (layer! as OffsetLayer).toImageSync(part, pixelRatio: ratio);
}
