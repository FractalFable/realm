import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../sound/table_sound.dart';
import 'table_effects.dart';
import 'wheel_listener.dart';

/// What is heard when Energy is taken from a pool of this look.
TableSound takeSoundOf(EnergyGiving look) => switch (look) {
  .boom || .button => .poolBoom,
  .chest => .poolCoin,
  .fruit => .poolBerry,
};

/// How high the sound is of the Energy that is the [count]th in the hand.
double takePitchOf(int count) =>
    math.pow(2, (count.clamp(1, 10) - 1) / 9).toDouble();

/// The active Energy of the player, to take it into the hand: a press takes one,
/// and holding on takes more and more.
class const EnergyPool({
  required final EnergyGiving look,

  /// How much is in it, and how much there could be.
  required final int count,
  required final int total,

  /// What the operator calls Energy.
  required final String label,

  /// How large the picture is, and what to find it by.
  required final Size size,
  required final GlobalKey artKey,
  required final TablePlace artPlace,

  /// Takes one, and says whether another one may follow. `null` while Energy
  /// cannot be given.
  required final bool Function()? onTake,

  /// The player held on, left the pool, and let go at this place on the page.
  required final ValueChanged<Offset> onLetGo,

  /// The wheel of the mouse was turned over it.
  final ValueChanged<PointerScrollEvent>? onWheel,

  /// Whether the number is below the picture, with how much there could be.
  final bool isUpright = false,

  /// All of it as cards on a playmat, instead of the picture and the number.
  final Widget? cards,
  super.key,
}) extends StatefulWidget {
  @override
  State<EnergyPool> createState() => _EnergyPoolState();
}

class _EnergyPoolState extends State<EnergyPool> {
  /// A press that is longer than this takes more.
  static const _patience = Duration(milliseconds: 380);
  static const _pace = Duration(milliseconds: 220);

  Timer? _more;
  int? _pointer;
  bool _isFocused = false;

  @override
  void didUpdateWidget(EnergyPool oldWidget) {
    super.didUpdateWidget(oldWidget);
    // It also ends when Energy was put back during the press.
    if (widget.onTake == null || widget.count > oldWidget.count) {
      _more?.cancel();
    }
  }

  @override
  void dispose() {
    _more?.cancel();
    super.dispose();
  }

  void _take([Duration? next]) {
    final more = widget.onTake?.call() ?? false;
    if (more && next != null) _more = Timer(next, () => _take(_pace));
  }

  void _press(PointerDownEvent event) {
    if (_pointer != null || event.buttons != kPrimaryButton) return;
    setState(() => _pointer = event.pointer);
    _more?.cancel();
    _take(_patience);
  }

  bool _isInside(PointerEvent event) =>
      (context.findRenderObject()! as RenderBox).paintBounds.contains(
        event.localPosition,
      );

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    // Another button of the mouse puts everything back.
    if (event.buttons != kPrimaryButton || !_isInside(event)) _more?.cancel();
  }

  void _release(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _more?.cancel();
    setState(() => _pointer = null);
    if (event is PointerUpEvent && !_isInside(event)) {
      widget.onLetGo(event.position);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEnabled = widget.onTake != null;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 90);
    final number = context.texts.title.copyWith(
      fontFamily: context.texts.name.fontFamily,
      color: context.colors.ink,
      fontWeight: .w800,
      height: 1.1,
    );
    final ofTotal = widget.isUpright ? '/${widget.total}' : '';
    // As wide as the longest number, so that nothing moves.
    final amount = Stack(
      alignment: widget.isUpright ? .center : .centerLeft,
      children: [
        Visibility.maintain(
          visible: false,
          child: Text('${widget.total}$ofTotal', style: number),
        ),
        Text(
          '${widget.count}$ofTotal',
          key: const ValueKey('corsair_energy_pool_count'),
          style: number,
        ),
      ],
    );
    void take(Intent _) => _take();
    return Semantics(
      identifier: 'corsair_energy_pool',
      container: true,
      button: true,
      enabled: isEnabled,
      label: 'Take ${widget.label}',
      value: '${widget.count} of ${widget.total}',
      onTap: isEnabled ? _take : null,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: isEnabled,
        mouseCursor: isEnabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (value) => setState(() => _isFocused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: take),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: take,
          ),
        },
        child: WheelListener(
          onWheel: widget.onWheel,
          child: Listener(
            onPointerDown: _press,
            onPointerMove: _move,
            onPointerUp: _release,
            onPointerCancel: _release,
            // Nothing below or around it takes the press for itself.
            child: GestureDetector(
              behavior: .opaque,
              excludeFromSemantics: true,
              onTap: () {},
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    width: 2,
                    color: context.colors.ink.withValues(
                      alpha: _isFocused ? 1 : 0,
                    ),
                  ),
                ),
                child: widget.cards != null
                    ? SizedBox.fromSize(
                        key: widget.artKey,
                        size: widget.size,
                        child: widget.cards,
                      )
                    : Flex(
                        direction: widget.isUpright ? .vertical : .horizontal,
                        mainAxisSize: .min,
                        spacing: widget.isUpright ? 2 : 8,
                        children: [
                          AnimatedOpacity(
                            opacity: isEnabled ? 1 : 0.7,
                            duration: duration,
                            child: AnimatedScale(
                              scale: _pointer != null && isEnabled ? 0.92 : 1,
                              alignment: .bottomCenter,
                              duration: duration,
                              child: SizedBox.fromSize(
                                key: widget.artKey,
                                size: widget.size,
                                child: EffectAnchor(
                                  place: widget.artPlace,
                                  child: EnergyPoolArt(
                                    look: widget.look,
                                    count: widget.count,
                                    total: widget.total,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (widget.isUpright)
                            InkPlate.tag(child: amount)
                          else
                            amount,
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Counts the notches of the wheel of a mouse. How far one of them scrolls
/// depends on the device, and a touchpad or a smooth wheel has none, but sends
/// many small steps.
class WheelNotches {
  /// What a notch scrolls at least. It is 100 as Windows comes, and less if the
  /// player has chosen fewer lines or a larger screen.
  static const double _least = 30;

  /// How far small steps go until they count as another notch.
  static const double _far = 100;

  /// After this, the next step is a new turn of the wheel.
  static const _pause = Duration(milliseconds: 200);

  double _sum = 0;
  Duration? _last;

  /// 1 for a notch up, -1 for one down, and 0 for a step that is none yet.
  int count(PointerScrollEvent event) {
    final up = -event.scrollDelta.dy;
    final last = _last;
    final isNew =
        last == null ||
        event.timeStamp - last > _pause ||
        up.sign == -_sum.sign;
    _last = event.timeStamp;
    if (up == 0) return 0;
    if (isNew || (event.kind != .trackpad && up.abs() >= _least)) {
      // Not 0, to know the direction.
      _sum = up.sign;
      return up.sign.toInt();
    }
    _sum += up;
    if (_sum.abs() < _far) return 0;
    _sum = up.sign;
    return up.sign.toInt();
  }
}

/// Where the player points on the page, and whether with a finger, which hides
/// what is below it.
typedef HoldingPointer = ({Offset at, bool isTouch});

/// The Energy in the hand of the player: around the mouse, or above a finger.
class const HeldEnergyLayer({
  required final EnergyGiving look,
  required final int count,

  /// Where the pointer is.
  required final ValueNotifier<HoldingPointer> pointer,

  /// Where the pool is, from which each piece comes.
  required final Rect? pool,

  /// How much was in the pool before.
  required final int before,

  /// How much of the page on the right has buttons, which what waits at the pool
  /// must not cover.
  required final double besides,

  /// Whether it is a pile of cards also without a border of its own, because
  /// the pool has cards, too.
  final bool isCards = false,
  super.key,
}) extends StatelessWidget {
  /// More of them would hide the table, and the number says how many.
  static const _most = 10;

  static const _numberHeight = 36.0;

  /// Of the border, if it has no color of its own.
  static const glowColor = Color(0xFFFFD65A);

  /// Of a pile, more cards would only be more edges.
  static const _mostCards = 3;
  static const _cardStep = 5.0;

  /// From one piece to the next, so that they just overlap.
  static const _step = 29.0;

  /// How far the pieces lie from the middle, for a mouse.
  static double reachOf(int count) => count > 6
      ? _step * math.sqrt(3)
      : count > 1
      ? _step / (2 * math.sin(math.pi / count))
      : 0;

  /// The first six are a ring, and each other one lies in a gap outside of it.
  static Offset _around(int index, int shown) {
    if (index >= 6) {
      const gaps = [0, 3, 1, 4];
      return Offset.fromDirection(
        (gaps[index - 6] - 1) * math.pi / 3,
        reachOf(shown),
      );
    }
    final inRing = math.min(shown, 6);
    return Offset.fromDirection(
      index * 2 * math.pi / inRing - math.pi / 2,
      reachOf(inRing),
    );
  }

  @override
  Widget build(BuildContext context) => ClickThrough(
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (_, page) => ValueListenableBuilder(
          valueListenable: pointer,
          builder: (context, pointer, _) =>
              _pieces(context, page.biggest, pointer),
        ),
      ),
    ),
  );

  Widget _pieces(BuildContext context, Size page, HoldingPointer pointer) {
    final shown = math.min(count, _most);
    final isStill = MediaQuery.disableAnimationsOf(context);
    final pool = this.pool;
    final (:at, :isTouch) = pointer;
    // Smaller on a phone, whose cards are, too.
    final scale = isTouch ? 0.7 : 1.0;
    final size = 40 * scale;
    final reach = reachOf(shown) * scale;
    final around = reach + size / 2;
    final middle = isTouch
        ? Offset(
            at.dx.clamp(
              around,
              math.max(around, page.width - besides - around),
            ),
            math.max(at.dy - 28 - around, around + _numberHeight),
          )
        : at;
    final glow = LookScope.of(context).borderOf(.energy);
    final number = Container(
      key: const ValueKey('corsair_held_energy_count'),
      constraints: const BoxConstraints(minWidth: 36),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      height: _numberHeight,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.ink, width: 2),
      ),
      // Only as wide as the number.
      child: Center(
        widthFactor: 1,
        child: Text(
          '$count',
          textScaler: .noScaling,
          style: context.texts.name.copyWith(
            color: context.colors.ink,
            fontSize: 20,
            height: 1,
            fontWeight: .w800,
          ),
        ),
      ),
    );
    if (glow.style != null || isCards) {
      return _cards(context, page, pointer, number);
    }
    return Stack(
      clipBehavior: .none,
      children: [
        for (var i = 0; i < shown; i++)
          TweenAnimationBuilder<double>(
            key: ValueKey('corsair_held_energy_$i'),
            tween: Tween(begin: isStill || pool == null ? 1 : 0, end: 1),
            duration: const Duration(milliseconds: 130),
            curve: Curves.easeOut,
            builder: (_, part, child) {
              final goal = middle + _around(i, shown) * scale;
              final from = pool == null
                  ? goal
                  : pool.topLeft +
                        energyPieceIn(look, pool.size, before - 1 - i);
              final here = Offset.lerp(from, goal, part)!;
              return Positioned(
                left: here.dx - size / 2,
                top: here.dy - size / 2,
                width: size,
                height: size,
                child: child!,
              );
            },
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: .circle,
                boxShadow: [
                  BoxShadow(color: Color(0x99FFD65A), blurRadius: 12),
                ],
              ),
              child: EnergyPieceArt(look: look, index: i),
            ),
          ),
        if (isTouch)
          Positioned(
            left: middle.dx - 40,
            top: middle.dy - around - _numberHeight,
            width: 80,
            child: Center(child: number),
          )
        else
          Positioned(left: at.dx + 48, top: at.dy - 56, child: number),
      ],
    );
  }

  /// What is held as a pile of cards. It lies beside the mouse, so that what is
  /// below it can be seen, or above the finger.
  Widget _cards(
    BuildContext context,
    Size page,
    HoldingPointer pointer,
    Widget number,
  ) {
    final (:at, :isTouch) = pointer;
    final isStill = MediaQuery.disableAnimationsOf(context);
    final pool = this.pool;
    final width = isTouch ? 58.0 : 84.0;
    final height = EnergyCard.heightFor(width);
    final reach = width * 0.16;
    final shown = math.min(count, _mostCards);
    // The last card, which is on top, is the one with the border.
    final pile = _cardStep * (shown - 1);
    // The number is on the upper right corner, and goes over it.
    final above = reach + _numberHeight / 2;
    final right = page.width - width - pile - 22;
    final rightOfTouch = right - besides;
    final place = isTouch
        ? Offset(
            (at.dx - width / 2).clamp(reach, math.max(reach, rightOfTouch)),
            math.max(at.dy - 36 - height, above),
          )
        : Offset(
            // On the other side of the mouse where there is no more room.
            at.dx + 22 > right
                ? math.max(reach, at.dx - 22 - width - pile)
                : at.dx + 22,
            (at.dy + 14).clamp(
              above,
              math.max(above, page.height - height - pile - reach),
            ),
          );
    return Stack(
      clipBehavior: .none,
      children: [
        for (var i = 0; i < shown; i++)
          TweenAnimationBuilder<double>(
            key: ValueKey('corsair_held_energy_card_$i'),
            tween: Tween(begin: isStill || pool == null ? 1 : 0, end: 1),
            duration: const Duration(milliseconds: 130),
            curve: Curves.easeOut,
            builder: (_, part, child) {
              final goal = place + const Offset(1, 1) * (_cardStep * i);
              final from = pool == null
                  ? goal
                  : pool.center - Offset(width / 2, height / 2);
              final here = Offset.lerp(from, goal, part)!;
              return Positioned(left: here.dx, top: here.dy, child: child!);
            },
            child: WaitingRing(
              isOn: i == shown - 1,
              place: .energy,
              color: glowColor,
              reach: reach,
              corners: EnergyCard.cornersFor(width),
              child: EnergyCard(look: look, width: width),
            ),
          ),
        Positioned(
          left: place.dx + width + pile - 60,
          top: place.dy - _numberHeight / 2,
          width: 80,
          child: Center(child: number),
        ),
      ],
    );
  }
}

/// A bang where Energy has landed on the card at [place], louder the more it
/// was.
class const EnergyBurst({
  required final Rect place,
  required final int amount,
  required final VoidCallback onEnd,
  super.key,
}) extends StatelessWidget {
  static final Animatable<double> _scale = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0.3, end: 1.18), weight: 18),
    TweenSequenceItem(tween: Tween(begin: 1.18, end: 1), weight: 14),
    TweenSequenceItem(tween: Tween(begin: 1, end: 1.03), weight: 43),
    TweenSequenceItem(tween: Tween(begin: 1.03, end: 1.15), weight: 25),
  ]);
  static final Animatable<double> _opacity = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 12),
    TweenSequenceItem(tween: ConstantTween(1), weight: 63),
    TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 25),
  ]);

  @override
  Widget build(BuildContext context) {
    final width = place.width * (1.2 + 0.05 * math.min(amount, 10));
    final height = width / EnergyBurstArt.aspectRatio;
    return ClickThrough(
      child: ExcludeSemantics(
        child: Stack(
          clipBehavior: .none,
          children: [
            Positioned.fromRect(
              rect: Rect.fromCenter(
                center: place.center + Offset(0, place.height * 0.06),
                width: width,
                height: height,
              ),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 700),
                onEnd: onEnd,
                builder: (_, time, child) => Opacity(
                  opacity: _opacity.transform(time),
                  child: Transform.rotate(
                    angle: -0.05,
                    child: Transform.scale(
                      scale: _scale.transform(time),
                      child: child,
                    ),
                  ),
                ),
                child: const EnergyBurstArt(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
