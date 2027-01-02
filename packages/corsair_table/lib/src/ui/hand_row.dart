import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'table_effects.dart';

/// Where the cards of a hand lie, so that all of them fit: side by side while
/// there is room, and then on top of each other. The one that is open is seen
/// whole, and the others move closer together for it.
@immutable
class const HandLayout({
  required final double room,
  required final double cardWidth,
  required final int count,

  /// The card that is seen whole, or `null`.
  final int? open,
}) {
  static const _gap = 8.0;

  /// The room beside the open card, so that its glow is seen, too.
  static const _openGap = 4.0;

  /// How much of a card stays in sight for the pointer, also if the open one
  /// then lies over the edge of the next.
  static const _least = 4.0;

  /// Whether there is not enough room for the cards side by side.
  bool get isSqueezed => _step < cardWidth;

  double get _step => count < 2
      ? cardWidth
      : math.min(math.max(0, room - cardWidth) / (count - 1), cardWidth + _gap);

  /// The left edge of each card.
  List<double> get lefts {
    final step = _step;
    final open = this.open;
    // Nothing covers the last card.
    if (!isSqueezed || open == null || open >= count - 1 || count < 3) {
      final start = (room - cardWidth - step * (count - 1)) / 2;
      return [for (var i = 0; i < count; i++) start + i * step];
    }
    final others = count - 2;
    final closer = math.max(
      math.min(step, _least),
      (room - 2 * cardWidth - _openGap) / others,
    );
    final whole = room - cardWidth - others * closer;
    return [
      for (var i = 0; i < count; i++)
        if (i <= open) i * closer else whole + (i - 1) * closer,
    ];
  }

  /// The card for a finger at [x] that slides along the hand. Which one is open
  /// does not count, so that each has a place of its own. The card that opens
  /// always lies below the finger.
  int cardAt(double x) {
    final step = _step;
    if (step <= 0) return 0;
    final start = (room - cardWidth - step * (count - 1)) / 2;
    return ((x - start) / step).floor().clamp(0, count - 1);
  }
}

/// The cards of a hand in one row that never leaves the screen. The card below
/// the mouse pointer opens, and so does the one below a finger that slides along
/// the row. One that still flies to the hand gets room only when it lands.
class const HandRow({
  /// The cards from left to right.
  required final List<String> ids,
  required final double cardWidth,

  /// The card that is open while nobody points at another one.
  required final String? open,

  /// Whether a card is lifted out of the hand, also when it is not open.
  required final bool Function(String id) isUp,

  /// The card that no other one covers.
  required final String? front,

  /// Whether the player carries a card, so that the others lie still.
  required final bool isCarrying,

  /// Whether the card to which a finger slid stays open, to be tapped.
  required final bool staysOpen,

  /// A finger slides to another card.
  required final ValueChanged<String> onSlide,
  required final Widget Function(String id) cardBuilder,

  /// Whether the cards are held like a fan, and do not lie in a line.
  final bool isFan = false,
  super.key,
}) extends StatefulWidget {
  @override
  State<HandRow> createState() => _HandRowState();
}

class _HandRowState extends State<HandRow> {
  /// The card below the mouse pointer.
  String? _pointedAt;

  /// The card to which a finger slid.
  String? _slidTo;
  bool _isSliding = false;

  @override
  void didUpdateWidget(HandRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isSliding && !widget.staysOpen) _slidTo = null;
    if (!widget.ids.contains(_slidTo)) _slidTo = null;
    // A card that is played does not say that the pointer has left it.
    if (!widget.ids.contains(_pointedAt)) _pointedAt = null;
  }

  String? get _open =>
      widget.isCarrying ? widget.open : _slidTo ?? _pointedAt ?? widget.open;

  void _slide(HandLayout layout, List<String> ids, double x) {
    final id = ids[layout.cardAt(x)];
    if (id == _slidTo) return;
    setState(() => _slidTo = id);
    widget.onSlide(id);
  }

  void _endSlide() {
    _isSliding = false;
    if (!widget.staysOpen) setState(() => _slidTo = null);
  }

  @override
  Widget build(BuildContext context) {
    final coming = comingToHand(context, widget.ids);
    return LayoutBuilder(builder: (context, box) => _row(context, box, coming));
  }

  Widget _row(BuildContext context, BoxConstraints box, Set<String> coming) {
    final ids = [
      for (final id in widget.ids)
        if (!coming.contains(id)) id,
    ];
    final open = _open;
    final at = open == null ? -1 : ids.indexOf(open);
    final layout = HandLayout(
      room: box.maxWidth,
      cardWidth: widget.cardWidth,
      count: ids.length,
      open: at < 0 ? null : at,
    );
    final lefts = layout.lefts;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);

    /// Where the card [id] would lie if it were the next to land.
    double landsAt(String id) {
      final then = [
        for (final other in widget.ids)
          if (other == id || !coming.contains(other)) other,
      ];
      return HandLayout(
        room: box.maxWidth,
        cardWidth: widget.cardWidth,
        count: then.length,
        open: at < 0 ? null : then.indexOf(open!),
      ).lefts[then.indexOf(id)];
    }

    /// From -1 for the first card to 1 for the last one.
    double sideOf(String id) {
      final i = ids.indexOf(id);
      return i < 0 || ids.length < 2 ? 0 : 2 * i / (ids.length - 1) - 1;
    }

    // A few cards are hardly turned, and many no more than they can be read.
    final most = math.min(0.1, (ids.length - 1) * 0.02);

    Widget place(String id, double left) {
      final isUp = id == open || widget.isUp(id);
      final side = widget.isFan && !isUp ? sideOf(id) : 0.0;
      final isComing = coming.contains(id);
      return AnimatedPositioned(
        key: ValueKey('hand_place_$id'),
        duration: duration,
        curve: Curves.easeOutCubic,
        left: left,
        width: widget.cardWidth,
        top: 0,
        bottom: 0,
        // As high as the row, or a card that rises would leave the pointer
        // at its lower edge, and fall, and rise again.
        child: IgnorePointer(
          ignoring: isComing,
          child: MouseRegion(
            onEnter: (event) {
              if (event.kind == .mouse) setState(() => _pointedAt = id);
            },
            onExit: (_) {
              if (_pointedAt == id) setState(() => _pointedAt = null);
            },
            child: Stack(
              clipBehavior: .none,
              children: [
                AnimatedPositioned(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  left: 0,
                  // Up to the line around the table, and not over a card there.
                  top: isUp ? -4 : 6 + 14 * side * side,
                  child: widget.isFan
                      ? AnimatedRotation(
                          turns: side * most / (2 * math.pi),
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          child: widget.cardBuilder(id),
                        )
                      : widget.cardBuilder(id),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        // A mouse needs no slide, and drags a card in all directions.
        if (layout.isSqueezed)
          HorizontalDragGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<
                HorizontalDragGestureRecognizer
              >(
                () => HorizontalDragGestureRecognizer(
                  supportedDevices: const {.touch, .stylus, .invertedStylus},
                ),
                (recognizer) => recognizer
                  ..onStart = (details) {
                    _isSliding = true;
                    _slide(layout, ids, details.localPosition.dx);
                  }
                  ..onUpdate = (details) {
                    _slide(layout, ids, details.localPosition.dx);
                  }
                  ..onEnd = ((_) => _endSlide())
                  ..onCancel = _endSlide,
              ),
      },
      child: Stack(
        clipBehavior: .none,
        children: [
          for (final id in widget.ids)
            if (coming.contains(id)) place(id, landsAt(id)),
          for (final (i, id) in ids.indexed)
            if (i != at && id != widget.front) place(id, lefts[i]),
          if (at >= 0 && open != widget.front) place(open!, lefts[at]),
          if (widget.front case final front? when ids.contains(front))
            place(front, lefts[ids.indexOf(front)]),
        ],
      ),
    );
  }
}
